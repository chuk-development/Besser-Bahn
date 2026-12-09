import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/lift_outage_transfer.dart';
import '../../l10n/l10n.dart';
import '../../models/library_models.dart';
import '../../providers/journey_search_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/arrival_buffer.dart';
import '../../vendor/chuk_ui/chuk_squircle.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/measured_height.dart';
import '../../widgets/update_banner.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/station_search_field.dart';
import '../../widgets/app_menu_button.dart';
import '../home/home_screen.dart' show HomeScreen;
import 'best_price_screen.dart' show BestPriceArgs;
import 'bike_filter_text.dart';
import 'widgets/journey_card.dart';
import 'widgets/reisende_sheet.dart';
import 'widgets/search_options_sheet.dart';

class ConnectionSearchScreen extends ConsumerStatefulWidget {
  const ConnectionSearchScreen({super.key});

  @override
  ConsumerState<ConnectionSearchScreen> createState() =>
      _ConnectionSearchScreenState();
}

class _ConnectionSearchScreenState
    extends ConsumerState<ConnectionSearchScreen> {
  final _fromController = TextEditingController();
  final _toController = TextEditingController();

  /// Folded to the one-line summary, handing the freed ~150 px to the results.
  /// Only ever set by [_setCollapsed] — see [_watchResults] for the rules.
  bool _collapsed = false;

  /// What the floating header (form + saved routes + filter) covers, measured
  /// by [MeasuredHeight]. The results pad themselves by it so the first
  /// connection starts below the glass instead of under it.
  double _headerHeight = 0;

  void _setHeaderHeight(double value) {
    if (!mounted || _headerHeight == value) return;
    setState(() => _headerHeight = value);
  }

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  void _setCollapsed(bool value) {
    if (_collapsed == value) return;
    // Folding must not leave a keyboard — or the station dropdown that floats
    // above everything — hanging over results whose form is gone.
    if (value) FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _collapsed = value);
  }

  /// Decides when the form gets out of the way. Fires on provider changes
  /// only, never during build.
  void _watchResults(JourneySearchState? prev, JourneySearchState next) {
    // `resultSerial` is bumped by a fresh search alone. Watching `result`
    // instead would also fold the form away the moment the rider pages with
    // "Früher"/"Später" — right after they reopened it on purpose.
    if (prev != null && next.resultSerial != prev.resultSerial) {
      // An empty result is not something to make room for: it means "widen
      // the search", and the form is what does the widening.
      _setCollapsed(next.result?.journeys.isNotEmpty ?? false);
    }
    // Same reasoning for a failed search — the fix lives in the form.
    if (next.error != null) _setCollapsed(false);
  }

  void _search() {
    final notifier = ref.read(journeySearchProvider.notifier);
    notifier.search(fromText: _fromController.text, toText: _toController.text);
  }

  Future<void> _editParty() async {
    final party = ref.read(settingsProvider).searchParty;
    final updated = await showReisendeSheet(context, party);
    if (updated == null || !mounted) return;
    ref.read(settingsProvider.notifier).setSearchParty(updated);
    // Re-run the search so prices reflect the new party immediately.
    if (ref.read(journeySearchProvider).result != null) _search();
  }

  Future<void> _editOptions() async {
    final state = ref.read(journeySearchProvider);
    final updated = await showSearchOptionsSheet(
      context,
      state.options,
      profile: ref.read(settingsProvider).transferProfile,
    );
    if (updated == null || !mounted) return;
    // setOptions re-runs the search itself when results are already showing;
    // before the first search it just records the wish.
    ref.read(journeySearchProvider.notifier).setOptions(updated);
  }

  void _applyRoute(SavedRoute route) {
    final notifier = ref.read(journeySearchProvider.notifier);
    notifier.setFrom(route.from);
    notifier.setTo(route.to);
    _fromController.text = route.from.name;
    _toController.text = route.to.name;
    _search();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(journeySearchProvider);
    final notifier = ref.read(journeySearchProvider.notifier);
    final theme = Theme.of(context);

    ref.listen<JourneySearchState>(journeySearchProvider, _watchResults);

    return Scaffold(
      // Keyboard shouldn't squeeze the form — the station dropdown is an
      // overlay floating above everything, so resizing just makes the layout
      // jump. Form stays anchored under the AppBar.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text(tr('Verbindungen')),
        actions: [
          const AppMenuButton(),
          if (state.from != null && state.to != null)
            Builder(
              builder: (context) {
                final saved = ref
                    .watch(libraryProvider)
                    .isRouteSaved(state.from!.id, state.to!.id);
                return IconButton(
                  icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
                  tooltip: saved
                      ? tr('Route entfernen')
                      : tr('Route speichern'),
                  onPressed: () {
                    ref
                        .read(libraryProvider.notifier)
                        .toggleRoute(state.from!, state.to!);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 2),
                        content: Text(
                          saved
                              ? tr('Route entfernt')
                              : tr('Route gespeichert'),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          // Bestpreis over the whole day (#21) — needs only the route, so it's
          // offered as soon as both stations are set, before any search.
          if (state.from != null && state.to != null)
            IconButton(
              icon: const Icon(Icons.savings_outlined),
              tooltip: tr('Bestpreis über den Tag'),
              onPressed: () => context.push(
                '/best-price',
                extra: BestPriceArgs(
                  from: state.from!,
                  to: state.to!,
                  date: state.dateTime ?? DateTime.now(),
                ),
              ),
            ),
          if (state.result != null && state.sortedJourneys.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.price_check),
              tooltip: tr('Preise vergleichen (Split-Ticket für alle)'),
              onPressed: () =>
                  context.push('/split-compare', extra: state.sortedJourneys),
            ),
          // D-Ticket-Optimierer: same comparison, ordered by what each
          // connection costs ON TOP of the Deutschlandticket (#28). Pointless
          // without one, so it follows the setting — like "Nur D-Ticket".
          if (state.result != null &&
              state.sortedJourneys.isNotEmpty &&
              ref.watch(settingsProvider).hasDeutschlandTicket)
            IconButton(
              icon: const Icon(Icons.confirmation_number_outlined),
              tooltip: tr('D-Ticket-Optimierer (nach Zuzahlung)'),
              onPressed: () => context.push(
                '/split-compare?dticket=1',
                extra: state.sortedJourneys,
              ),
            ),
          if (state.result != null)
            PopupMenuButton<JourneySortMode>(
              icon: const Icon(Icons.sort),
              tooltip: tr('Sortierung'),
              onSelected: notifier.setSortMode,
              itemBuilder: (_) => [
                _sortItem(
                  JourneySortMode.departure,
                  tr('Abfahrt'),
                  state.sortMode,
                ),
                _sortItem(
                  JourneySortMode.arrival,
                  tr('Ankunft'),
                  state.sortMode,
                ),
                _sortItem(
                  JourneySortMode.duration,
                  tr('Dauer'),
                  state.sortMode,
                ),
                _sortItem(
                  JourneySortMode.transfers,
                  tr('Umstiege'),
                  state.sortMode,
                ),
                _sortItem(
                  JourneySortMode.reliability,
                  tr('Zuverlässigkeit'),
                  state.sortMode,
                ),
                // Ranking by slack needs something to have slack before — only
                // an arrival search has that.
                if (state.deadline != null)
                  _sortItem(
                    JourneySortMode.buffer,
                    tr('Puffer vor Termin'),
                    state.sortMode,
                  ),
              ],
            ),
        ],
      ),
      // The header floats *over* the results rather than sitting above them in
      // a Column: the connections run the full height of the body and scroll
      // behind the glass, the same way a tab's content scrolls behind the
      // bottom nav bar's pill (`AppNavBar`).
      body: Stack(
        children: [
          Positioned.fill(child: _buildResults(context, state, notifier)),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: MeasuredHeight(
              onHeight: _setHeaderHeight,
              child: _header(context, state, notifier, theme),
            ),
          ),
        ],
      ),
    );
  }

  /// Everything that floats above the connections: the search form (or its
  /// folded summary), the saved-route chips, the transport filter and the
  /// notices about the search.
  ///
  /// Laid out top-anchored and free of the results' layout, so the fold
  /// animation moves only this column — the list underneath keeps its own
  /// height and simply re-pads (see [MeasuredHeight]).
  Widget _header(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
    ThemeData theme,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A new version, said once and quietly, on the tab every rider opens.
        // Tapping downloads, the x hides it for that version.
        const UpdateBanner(compact: true),

        // Search form — folds to a one-line summary once results are in, so
        // the connections get the space instead of a form nobody is filling
        // in any more.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: GlassPanel(
            child: AnimatedCrossFade(
              // Same 260 ms / easeOutCubic as the tab slide: one app, one
              // movement.
              duration: HomeScreen.slideDuration,
              firstCurve: HomeScreen.slideCurve,
              secondCurve: HomeScreen.slideCurve,
              sizeCurve: HomeScreen.slideCurve,
              crossFadeState: _collapsed
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              // Both children stay mounted, so folding cannot disturb the text
              // fields, their controllers or the focus — and the widget's own
              // ClipRect means the shrinking box can never overflow while the
              // height animates.
              firstChild: _searchForm(context, state, notifier, theme),
              secondChild: _collapsedSummary(context, state, theme),
            ),
          ),
        ),

        // "Muss um 09:48 da sein" — the appointment bar. Tied to the deadline,
        // not to a result: it belongs to the question being asked, so it is
        // there to set *before* the first search too.
        if (state.deadline != null) _bufferBar(context, state, notifier),

        // The filter and the notices belong to a result, so they arrive with
        // one. Kept in the header rather than in the list: they are chrome for
        // the connections below, and scrolling them away would hide why the
        // list looks the way it does.
        if (state.result != null) ...[
          _productFilterBar(context, state, notifier),
          if (state.hiddenByBikeCount > 0 && state.sortedJourneys.isNotEmpty)
            _bikeHiddenNotice(context, state, notifier),
          if (state.avoidTransferAt != null)
            _avoidNotice(context, state, notifier),
          if (state.transferProfileRelaxed) _relaxedNotice(context),
          if (state.sortMode == JourneySortMode.reliability)
            _reliabilityNotice(context),
        ],
      ],
    );
  }

  /// The full form: Von/Nach, Reisende & Klasse, date/time, Ab/An, search.
  Widget _searchForm(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
    ThemeData theme,
  ) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          // From/To stacked tight together (fields share a divider gap
          // of just 4px) with the swap button vertically centred right.
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    StationSearchField(
                      hint: tr('Von — Bahnhof, Adresse oder Ort'),
                      prefixIcon: Icons.trip_origin,
                      initialStation: state.from,
                      controller: _fromController,
                      onSelected: notifier.setFrom,
                      dense: true,
                      // Saved routes live in the From field's menu now: one tap
                      // fills both ends. Surfaces the feature where you start
                      // typing, instead of as a separate chip strip (#38).
                      savedRoutes: ref.watch(libraryProvider).routes,
                      onRouteSelected: _applyRoute,
                    ),
                    const SizedBox(height: 4),
                    StationSearchField(
                      hint: tr('Nach — Bahnhof, Adresse oder Ort'),
                      prefixIcon: Icons.location_on,
                      initialStation: state.to,
                      controller: _toController,
                      onSelected: notifier.setTo,
                      dense: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // A bit bigger than before — and since the fields are
              // Expanded, growing it nudges Von/Nach slightly narrower
              // (left-anchored), which is the look we want.
              IconButton.filledTonal(
                icon: const Icon(Icons.swap_vert, size: 24),
                iconSize: 24,
                tooltip: tr('Tauschen'),
                onPressed: () {
                  notifier.swapStations();
                  final tmp = _fromController.text;
                  _fromController.text = _toController.text;
                  _toController.text = tmp;
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              // Reisende & Klasse — opens the party sheet (passengers,
              // ages, bike/dog, class, BahnCards,
              // Schwerbehindertenausweis).
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    alignment: Alignment.centerLeft,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.people_outline, size: 20),
                  label: Row(
                    children: [
                      Expanded(
                        child: Text(
                          ref
                              .watch(
                                settingsProvider.select((s) => s.searchParty),
                              )
                              .summary,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      const Icon(Icons.expand_more, size: 18),
                    ],
                  ),
                  onPressed: _editParty,
                ),
              ),
              const SizedBox(width: 6),
              _optionsButton(context, state),
            ],
          ),
          const SizedBox(height: 6),
          // IntrinsicHeight + stretch: time field, Ab/An toggle and
          // search button all render at one shared height (the buttons'
          // tap-target height) instead of each picking its own — mobile
          // showed them mismatched before.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: state.dateTime != null
                        ? _whenSemantics(state.isArrival, state.dateTime!)
                        : tr('Abfahrt jetzt'),
                    hint: tr('Zeit wählen'),
                    customSemanticsActions: {
                      if (state.dateTime != null)
                        CustomSemanticsAction(
                          label: tr('Auf Jetzt zurücksetzen'),
                        ): notifier.resetToNow,
                    },
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => _pickDateTime(context, ref),
                      borderRadius: BorderRadius.circular(12),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.access_time, size: 18),
                          prefixIconConstraints: BoxConstraints(
                            minWidth: 34,
                            minHeight: 34,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                state.dateTime != null
                                    ? (L10n.isEnglish
                                              ? DateFormat(
                                                  'd MMM HH:mm',
                                                  L10n.intlLocale,
                                                )
                                              : DateFormat('dd.MM. HH:mm'))
                                          .format(state.dateTime!)
                                    : tr('Jetzt'),
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            // Once a time is picked, offer a quick way
                            // back to "Jetzt" (which also drops An→Ab).
                            // The 22 dp "x" is too small to be its own
                            // screen-reader target in this tight row; for
                            // TalkBack it is an action of the time field
                            // instead ("Auf Jetzt zurücksetzen", #74).
                            if (state.dateTime != null)
                              ExcludeSemantics(
                                child: InkWell(
                                  onTap: notifier.resetToNow,
                                  borderRadius: BorderRadius.circular(12),
                                  child: const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(Icons.close, size: 18),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // Custom Ab/An toggle instead of SegmentedButton: the
                // latter paints the selected segment's fill as a
                // top-anchored rectangle shorter than the outline,
                // leaving an unfilled strip at the bottom in this row.
                // Here the selected segment is a Container that stretches
                // to the full pill height, so the fill can never gap.
                _AbAnToggle(
                  useArrival: state.useArrival,
                  arrivalEnabled: state.dateTime != null,
                  onChanged: notifier.setIsArrival,
                ),
                const SizedBox(width: 4),
                FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    // Give it real width so it reads as a proper button,
                    // not a squeezed icon chip.
                    // 48 high: the row stretches every control to the
                    // tallest one, so this sets the whole row's touch
                    // height (#74).
                    minimumSize: const Size(64, kMinInteractiveDimension),
                    // Match the time field's rounding instead of the
                    // default stadium pill, which looked oddly clipped
                    // squeezed into this stretched row.
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: state.isLoading ? null : _search,
                  child: state.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          Icons.search,
                          size: 24,
                          semanticLabel: tr('Verbindungen suchen'),
                        ),
                ),
              ],
            ),
          ),
          _savedRouteStrip(context, theme),
        ],
      ),
    );
  }

  /// Saved routes as a flat strip right under the search box: one tap fills
  /// both ends and searches.
  ///
  /// Visible without tapping anything — a saved route is meant to be the
  /// *fastest* way into a search, and living only in the Von field's menu put
  /// it one tap away and made it hard to find. Deliberately borderless: the
  /// version before that wrapped an already-outlined route button in a second
  /// rounded container, the "box inside a box" the report called out (#38).
  Widget _savedRouteStrip(BuildContext context, ThemeData theme) {
    final routes = ref.watch(libraryProvider).routes;
    if (routes.isEmpty) return const SizedBox.shrink();
    final scheme = theme.colorScheme;
    // 48 high, the touch-target minimum (#74); the buttons stay visually
    // compact inside it.
    return SizedBox(
      height: kMinInteractiveDimension,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: routes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 2),
        itemBuilder: (context, i) {
          final route = routes[i];
          return TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(kMinInteractiveDimension, 40),
              tapTargetSize: MaterialTapTargetSize.padded,
              foregroundColor: scheme.onSurfaceVariant,
            ),
            icon: Icon(Icons.bookmark, size: 16, color: scheme.primary),
            label: Text(
              '${route.from.name} → ${route.to.name}',
              // "→" is read as a symbol name.
              semanticsLabel: tr('Gespeicherte Strecke {from} nach {to}', {
                'from': route.from.name,
                'to': route.to.name,
              }),
              style: theme.textTheme.labelLarge,
            ),
            onPressed: () => _applyRoute(route),
          );
        },
      ),
    );
  }

  /// The folded form: everything needed to recognise the search you are
  /// looking at — route, when, party/class, plus a marker when search options
  /// are narrowing the result (they live in the form and would otherwise
  /// vanish without a trace). Tapping anywhere unfolds it again.
  ///
  /// Two tight lines rather than one long string: on a 320 px screen
  /// "Kiel Hbf → München Hbf · Heute 20:37 · 1 Reisende·r · 2. Kl." cannot fit
  /// on one line, and ellipsising it would eat exactly the time and party the
  /// summary exists to show. Every line clips instead of wrapping, so long
  /// station names shorten and never overflow.
  Widget _collapsedSummary(
    BuildContext context,
    JourneySearchState state,
    ThemeData theme,
  ) {
    final party = ref.watch(settingsProvider.select((s) => s.searchParty));
    final activeOptions = state.options.activeCount;
    final scheme = theme.colorScheme;

    return Tooltip(
      message: tr('Suche ändern'),
      child: InkWell(
        onTap: () => _setCollapsed(false),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Icon(Icons.search, size: 18, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${state.from?.name ?? '—'} → ${state.to?.name ?? '—'}',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${_whenLabel(state)} · ${party.summary}',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (activeOptions > 0) ...[
                const SizedBox(width: 8),
                Icon(Icons.tune, size: 16, color: scheme.primary),
                const SizedBox(width: 2),
                Text(
                  '$activeOptions',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.primary,
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(Icons.expand_more, size: 20, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  /// When the search is for, as the folded line says it: "Jetzt", or
  /// "Ab/An Heute 14:05". The Ab/An prefix carries the arrival toggle, which
  /// is otherwise invisible while folded.
  /// "Abfahrt 5.1., 14:05 Uhr" for TalkBack.
  String _whenSemantics(bool arrival, DateTime dt) {
    final when =
        (L10n.isEnglish
                ? DateFormat('d MMMM, HH:mm', L10n.intlLocale)
                : DateFormat("d.M., HH:mm 'Uhr'"))
            .format(dt);
    return arrival
        ? tr('Ankunft {when}', {'when': when})
        : tr('Abfahrt {when}', {'when': when});
  }

  String _whenLabel(JourneySearchState state) {
    final dt = state.dateTime;
    if (dt == null) return tr('Jetzt');
    final now = DateTime.now();
    final days = DateTime(
      dt.year,
      dt.month,
      dt.day,
    ).difference(DateTime(now.year, now.month, now.day)).inDays;
    final day = switch (days) {
      0 => tr('Heute'),
      1 => tr('Morgen'),
      -1 => tr('Gestern'),
      _ =>
        (L10n.isEnglish
                ? DateFormat('d MMM', L10n.intlLocale)
                : DateFormat('dd.MM.'))
            .format(dt),
    };
    final prefix = state.useArrival ? tr('An') : tr('Ab');
    return '$prefix $day ${DateFormat('HH:mm').format(dt)}';
  }

  /// Opens the search-options sheet (#19). Sits next to the party button
  /// rather than in the result filter bar: max. changes / transfer time / via
  /// shape the *query*, so they have to be reachable before the first search,
  /// and the filter bar only exists once there are results.
  Widget _optionsButton(BuildContext context, JourneySearchState state) {
    final count = state.options.activeCount;
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        // An active constraint must be visible without opening the sheet —
        // otherwise a search silently missing connections looks like DB's
        // fault.
        foregroundColor: count > 0 ? scheme.onPrimaryContainer : null,
        backgroundColor: count > 0 ? scheme.primaryContainer : null,
      ),
      onPressed: _editOptions,
      // The tune glyph and a tinted fill said nothing to TalkBack; the count
      // of active options is spoken, not only coloured (#74).
      child: Semantics(
        label: count > 0
            ? tr('Suchoptionen, {n} aktiv', {'n': count})
            : tr('Suchoptionen'),
        excludeSemantics: true,
        child: Badge(
          isLabelVisible: count > 0,
          label: Text('$count'),
          child: const Icon(Icons.tune, size: 20),
        ),
      ),
    );
  }

  Widget _buildResults(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
  ) {
    // Anything that does not scroll has to *start* below the floating header,
    // so it gets the header's footprint as plain padding around it.
    Widget below(Widget child) => Padding(
      padding: EdgeInsets.only(top: _headerHeight),
      child: Center(child: child),
    );

    if (state.error != null) {
      return below(
        Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 40,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                state.error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ),
        ),
      );
    }

    if (state.result == null) {
      return below(
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            tr('Start und Ziel eingeben, um Verbindungen zu suchen.'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    // Same list as state.sortedJourneys, except in reliability mode where the
    // prediction model re-orders it as scores arrive.
    final journeys = ref.watch(reliabilitySortedJourneysProvider);
    if (journeys.isEmpty &&
        state.avoidTransferAt != null &&
        state.hiddenByAvoidCount > 0) {
      // Every connection in the window changes at the station the rider wants
      // to avoid (#73). Say so, and offer the two ways on.
      return below(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                LiftOutageText.allAvoided(state.avoidTransferAt!.name),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (state.result?.laterRef != null)
                    OutlinedButton.icon(
                      onPressed: state.isLoading ? null : notifier.loadLater,
                      icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                      label: Text(tr('Später suchen')),
                    ),
                  OutlinedButton(
                    onPressed: notifier.clearAvoidTransferAt,
                    child: const Text(LiftOutageText.avoidClear),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    if (journeys.isEmpty && state.hiddenByBikeCount > 0) {
      // The bike filter took every connection (#68) — say so and offer the
      // way back; "Keine Verbindungen" would hide trains that exist.
      return below(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                BikeFilterText.allHidden(state.hiddenByBikeCount),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => notifier.setHideBikeRefused(false),
                child: Text(BikeFilterText.showAnyway),
              ),
            ],
          ),
        ),
      );
    }
    if (journeys.isEmpty) {
      // The buffer filter emptied a list that has connections in it — say that,
      // and say which tap widens it. "Keine Verbindungen" would be a lie, and
      // the chip that caused it sits right above this text.
      if (state.minBufferMinutes != null && state.hiddenByBufferCount > 0) {
        return below(
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr(
                    'Keine Verbindung mit mindestens {min} min Puffer vor {time} — {n} knappere gibt es. Kleineren Puffer wählen, oder weiter zurück suchen.',
                    {
                      'min': state.minBufferMinutes,
                      'time': DateFormat('HH:mm').format(state.deadline!),
                      'n': state.hiddenByBufferCount,
                    },
                  ),
                  textAlign: TextAlign.center,
                ),
                // The list is gone, and with it the "Früher" button at its top —
                // so the way to keep looking has to be offered right here.
                if (state.result?.earlierRef != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: state.isLoading ? null : notifier.loadEarlier,
                    icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                    label: Text(tr('Früher suchen')),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return below(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            state.options.isDefault
                ? tr(
                    'Keine Verbindungen — ggf. einen Verkehrsmittel-Filter lockern.',
                  )
                : tr(
                    'Keine Verbindung passt zu deinen Suchoptionen — tippe oben auf Optionen und lockere sie.',
                  ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.builder(
      // Clear both pieces of floating glass: the header above and the nav bar
      // below. Inside the scroll view, not around it — padding *inside* is what
      // lets the cards run on under the glass and keeps the viewport the full
      // height of the body, so scrolling reveals them behind it rather than
      // stopping at its edge.
      padding: EdgeInsets.only(
        top: _headerHeight,
        bottom: 32 + AppNavBar.insetOf(context),
      ),
      itemCount: journeys.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _paginationButton(
            context,
            tr('Früher'),
            Icons.keyboard_arrow_up,
            state.result?.earlierRef != null ? notifier.loadEarlier : null,
          );
        }
        if (index == journeys.length + 1) {
          return _paginationButton(
            context,
            tr('Später'),
            Icons.keyboard_arrow_down,
            state.result?.laterRef != null ? notifier.loadLater : null,
          );
        }
        return JourneyCard(journey: journeys[index - 1], fromResults: true);
      },
    );
  }

  /// Explains what "Zuverlässigkeit" ranks by. Without it the order looks
  /// arbitrary — it's neither departure nor duration, and the number driving
  /// it lives in the per-connection badges further down.
  Widget _reliabilityNotice(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _noticeCard(
      color: scheme.surfaceContainerHighest,
      children: [
        Icon(Icons.shield_outlined, size: 14, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr(
              'Sortiert nach Prognose: Anschluss erreicht & pünktlich an. Ohne Prognose stehen unten.',
            ),
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  /// "N Verbindungen ohne Radmitnahme ausgeblendet · Anzeigen" (#68). The
  /// filter is on by default, so the rider must see that it hides something
  /// and get it back in one tap.
  Widget _bikeHiddenNotice(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return _noticeCard(
      color: scheme.surfaceContainerHighest,
      children: [
        Icon(Icons.pedal_bike, size: 14, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            BikeFilterText.hidden(state.hiddenByBikeCount),
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: () => notifier.setHideBikeRefused(false),
          child: Text(BikeFilterText.show),
        ),
      ],
    );
  }

  /// "Ohne Umstieg in Hamburg Hbf · 3 ausgeblendet · Aufheben" (#73): the
  /// list is filtered because a lift there is out, and must say so.
  Widget _avoidNotice(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return _noticeCard(
      color: scheme.tertiaryContainer,
      children: [
        Icon(Icons.alt_route, size: 14, color: scheme.onTertiaryContainer),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            LiftOutageText.avoidNotice(
              state.avoidTransferAt!.name,
              state.hiddenByAvoidCount,
            ),
            style: TextStyle(fontSize: 11, color: scheme.onTertiaryContainer),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: notifier.clearAvoidTransferAt,
          child: const Text(LiftOutageText.avoidClear),
        ),
      ],
    );
  }

  /// A notice riding along in the floating header: inset and squircled like the
  /// glass around it, but *opaque*. These two carry a warning each — that the
  /// list is not what was asked for — and a colour is how they say so. Blurring
  /// the connections through them would trade the one thing they are for a
  /// texture.
  Widget _noticeCard({required Color color, required List<Widget> children}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        decoration: ShapeDecoration(
          color: color,
          shape: const SquircleBorder(radius: 14),
        ),
        child: Row(children: children),
      ),
    );
  }

  /// The transfer profile asked DB for connections with enough slack and got
  /// none, so the list below is the unconstrained one (#19). Saying so beats
  /// both alternatives: an empty list hides connections that exist, and
  /// silently showing 5-minute changes to someone who set "Barrierearm" is the
  /// bug the profile was supposed to fix.
  Widget _relaxedNotice(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final profile = ref.watch(settingsProvider).transferProfile;
    return _noticeCard(
      color: scheme.tertiaryContainer,
      children: [
        Icon(Icons.info_outline, size: 14, color: scheme.onTertiaryContainer),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr(
              'Keine Verbindung mit {min} min Umstiegszeit ({profile}) — hier sind die knapperen.',
              {'min': profile.minTransferMinutes, 'profile': profile.label},
            ),
            style: TextStyle(fontSize: 11, color: scheme.onTertiaryContainer),
          ),
        ),
      ],
    );
  }

  /// The appointment bar, shown whenever the search has a deadline ("An
  /// 09:48"): what time the rider has to be there, and how much air they want in
  /// front of it.
  ///
  /// DB answers an arrival search with the tightest connection that still makes
  /// it — 09:39 for 09:48. That is a correct answer and a poor plan: nine
  /// minutes is no margin, and waiting longer costs this rider nothing. So the
  /// minimum lives here as one tap, and the cards below say what each connection
  /// leaves.
  Widget _bufferBar(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(
                children: [
                  Icon(Icons.event_available, size: 15, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    tr('Da sein um {time}', {
                      'time': DateFormat('HH:mm').format(state.deadline!),
                    }),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: ChoiceChip(
                label: Text(tr('Puffer egal')),
                selected: state.minBufferMinutes == null,
                onSelected: (_) => notifier.setMinBufferMinutes(null),
              ),
            ),
            for (final m in kBufferChoices)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ChoiceChip(
                  label: Text(m >= 60 ? '≥ ${m ~/ 60} h' : '≥ $m min'),
                  selected: state.minBufferMinutes == m,
                  // Tapping the active one again means "egal" — otherwise the
                  // only way back is hunting for the first chip.
                  onSelected: (sel) =>
                      notifier.setMinBufferMinutes(sel ? m : null),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Horizontal multimodal filter: one chip per transport category. The search
  /// already returns all modes; tapping a chip hides/shows that mode locally.
  Widget _productFilterBar(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
  ) {
    // No band at all — the chips float free over the results (each chip carries
    // its own fill, so it stays legible). The earlier glass strip read as a
    // hovering line; this lets the connections show straight through (#38).
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Row(children: _productFilterChips(context, state, notifier)),
      ),
    );
  }

  List<Widget> _productFilterChips(
    BuildContext context,
    JourneySearchState state,
    JourneySearchNotifier notifier,
  ) {
    return [
      // "Nur mit Rad" (#68): only while the search carried a bike. Client-side
      // over the result DB sent, so toggling costs no request.
      if (state.bikeInParty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: FilterChip(
            avatar: const Icon(Icons.pedal_bike, size: 15),
            label: Text(BikeFilterText.chip),
            selected: state.hideBikeRefused,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: notifier.setHideBikeRefused,
          ),
        ),
      // Only meaningful for someone who holds the ticket, so it follows
      // the Deutschlandticket setting rather than sitting there dead.
      if (ref.watch(settingsProvider).hasDeutschlandTicket)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: FilterChip(
            label: Text(tr('Nur D-Ticket')),
            selected: state.onlyDeutschlandTicket,
            onSelected: (_) => notifier.toggleOnlyDeutschlandTicket(),
          ),
        ),
      // "Nur D-Ticket" is its own search mode — Fernverkehr/Regional/… make no
      // sense alongside it, so hide them while it's on rather than showing two
      // contradictory filter sets at once (#47).
      // The way back to the full search, visible only while something is
      // filtered — a rider who tapped "Fernverkehr" should not have to work out
      // that tapping it again undoes it.
      if (!state.onlyDeutschlandTicket &&
          state.products.length != ProductCategory.values.length)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ActionChip(
            avatar: const Icon(Icons.clear, size: 15),
            label: Text(tr('Alle')),
            onPressed: notifier.setAllProducts,
          ),
        ),
      if (!state.onlyDeutschlandTicket)
        for (final cat in ProductCategory.values)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FilterChip(
              label: Text(cat.label),
              selected: state.products.contains(cat),
              onSelected: (_) => notifier.toggleProduct(cat),
            ),
          ),
    ];
  }

  Widget _paginationButton(
    BuildContext context,
    String label,
    IconData icon,
    VoidCallback? onPressed,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1),
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          minimumSize: const Size(0, 32),
          // The look stays slim; the touch target does not (48 dp, #74).
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
    );
  }

  PopupMenuEntry<JourneySortMode> _sortItem(
    JourneySortMode mode,
    String label,
    JourneySortMode current,
  ) {
    return PopupMenuItem(
      value: mode,
      child: Row(
        children: [
          if (mode == current)
            const Icon(Icons.check, size: 18)
          else
            const SizedBox(width: 18),
          const SizedBox(width: 8),
          // Flexible, not bare: "Puffer vor Termin" plus the check mark is wider
          // than the menu on a 400 px screen, and a popup item cannot scroll.
          Flexible(
            child: Text(label, softWrap: false, overflow: TextOverflow.fade),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDateTime(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 90)),
    );
    if (date == null || !context.mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now),
    );
    if (time == null) return;

    final dt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    ref.read(journeySearchProvider.notifier).setDateTime(dt);
  }
}

/// Compact "Ab"/"An" (departure/arrival) toggle. Rolled by hand instead of
/// [SegmentedButton], whose selected fill renders a hair shorter than the
/// outline here and leaves an unfilled strip at the bottom. The selected
/// segment is a Container that fills the full pill height, so no gap is
/// possible. Sits in an IntrinsicHeight + stretch row, so it matches the
/// height of the time field and search button next to it.
class _AbAnToggle extends StatelessWidget {
  const _AbAnToggle({
    required this.useArrival,
    required this.arrivalEnabled,
    required this.onChanged,
  });

  final bool useArrival;
  final bool arrivalEnabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    Widget segment(String label, bool value, bool enabled) {
      final selected = useArrival == value;
      return InkWell(
        onTap: enabled && !selected ? () => onChanged(value) : null,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? cs.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: !enabled
                  ? cs.onSurface.withValues(alpha: 0.38)
                  : selected
                  ? cs.onSecondaryContainer
                  : cs.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    // For a screen reader the pill is ONE switch that says which way the
    // time counts (#74). The two segments alone were "Ab" and "An" with the
    // choice shown only by fill colour, each a 42 dp sliver of a target.
    final canSwitch = useArrival || arrivalEnabled;
    return Semantics(
      button: true,
      label: useArrival
          ? tr('Zeit gilt für Ankunft')
          : tr('Zeit gilt für Abfahrt'),
      hint: canSwitch
          ? (useArrival
                ? tr('Auf Abfahrt umstellen')
                : tr('Auf Ankunft umstellen'))
          : tr('Für Ankunft erst eine Zeit wählen'),
      onTap: canSwitch ? () => onChanged(!useArrival) : null,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          border: Border.all(color: cs.outline),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            segment(tr('Ab'), false, true),
            const SizedBox(width: 2),
            segment(tr('An'), true, arrivalEnabled),
          ],
        ),
      ),
    );
  }
}
