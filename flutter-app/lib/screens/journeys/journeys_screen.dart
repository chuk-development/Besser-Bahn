import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/extensions.dart';
import '../../models/journey.dart';
import '../../models/library_models.dart';
import '../../models/db_ticket.dart';
import '../../models/travel_stats.dart';
import '../../providers/account_provider.dart';
import '../../providers/construction_radar_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/recurring_trips_provider.dart';
import '../../providers/live_trip_provider.dart';
import '../../providers/offline_package_provider.dart';
import '../../providers/service_providers.dart';
import '../../providers/travel_stats_provider.dart';
import '../../utils/data_export.dart';
import '../../widgets/add_ticket_dialog.dart';
import '../../widgets/app_menu_button.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/offline_package_bar.dart';
import '../../widgets/recurring_trip_sheet.dart';
import '../../widgets/trip_progress_card.dart';
import '../connection_search/widgets/journey_card.dart';
import '../../l10n/l10n.dart';

/// The rkUuids of "Gemerkte Reisen" the user has since bought a ticket for.
///
/// A trip tracked on the DB account (`reiseIndizes`) stays there after booking,
/// and the booking shows up a second time as an order (`auftragsIndizes`) — so
/// the Reisen tab listed the same journey twice, once as a ticket on top and
/// once under "Gemerkte Reisen" (#80). The two sides carry different ids, so
/// they're matched on the trip identity both derive from their Verbindung
/// (origin, destination, planned departure — [SavedJourney.key]) using the
/// persisted key→rkUuid map the app keeps for its own DB bookmarks.
Set<String> boughtSavedReiseIds({
  required Map<String, String> savedReiseIds,
  required Set<String> ticketKeys,
}) => {
  for (final e in savedReiseIds.entries)
    if (ticketKeys.contains(e.key)) e.value,
};

/// Every trip of the Reisen tab as export rows (#72), with the same dedupe the
/// tab itself applies: a bought ticket wins over its gemerkte Reise (#80) and
/// over a local bookmark of the same trip (#23), a DB trip wins over its local
/// twin (#15). [savedJourneys] maps a gemerkte Reise's rkUuid to its resolved
/// Verbindung (null when it would not load).
List<TripExportRow> tripExportRows({
  required List<DbTicketTrip> tickets,
  required List<DbSavedReiseIndex> savedReisen,
  required Map<String, Journey?> savedJourneys,
  required List<SavedJourney> local,
  required Map<String, String> savedReiseIds,
}) {
  final ticketKeys = {
    for (final t in tickets)
      if (t.journeyKey != null) t.journeyKey!,
  };
  final bought = boughtSavedReiseIds(
    savedReiseIds: savedReiseIds,
    ticketKeys: ticketKeys,
  );
  final savedKeys = {
    for (final e in savedJourneys.entries)
      if (e.value != null) SavedJourney(journey: e.value!, savedAtMs: 0).key,
    ...savedReiseIds.keys,
  };
  return [
    for (final t in tickets)
      TripExportRow(
        kind: (t.ticket?.isReservationOnly ?? false)
            ? TripExportKind.reservation
            : TripExportKind.ticket,
        journey: t.journey,
        fallbackStart: t.ticket?.gueltigAb,
        fallbackFrom: t.ticket?.vonName,
        fallbackTo: t.ticket?.nachName,
        price: t.ticket?.paidPrice,
        priceSource: 'Ticket',
        offerName: t.ticket?.angebotsname,
        travelClass: t.ticket?.klasse,
        discounts: t.ticket?.ermaessigungen ?? const [],
        travellers: t.ticket?.reisendeText,
        bookedAt: t.ticket?.buchungsdatum,
        orderNumber: t.index.auftragsnummer,
      ),
    for (final s in savedReisen)
      if (!bought.contains(s.rkUuid))
        TripExportRow(
          kind: TripExportKind.dbSaved,
          journey: savedJourneys[s.rkUuid],
          fallbackStart: s.startDatum,
        ),
    for (final j in local)
      if (!ticketKeys.contains(j.key) && !savedKeys.contains(j.key))
        TripExportRow(
          kind: TripExportKind.local,
          journey: j.journey,
          price: j.journey.price?.amount,
          priceSource: 'Suche',
        ),
  ];
}

/// "Reisen" — the user's saved connections, like the DB Navigator. Upcoming
/// trips on top, completed ones under "Vergangene Reisen". Trips bookmark from
/// the connection detail; they auto-purge a week after arrival.
class JourneysScreen extends ConsumerWidget {
  const JourneysScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lib = ref.watch(libraryProvider);
    // Live runs of the tracked trip: progress is drawn from these, not from
    // the times the trip was saved with (a late train showed as arrived).
    final liveTrips = ref.watch(liveTripTrackerProvider.select((s) => s.trips));
    // A trip bookmarked while signed in exists locally AND in the DB account,
    // and this screen renders both lists — so it appeared twice (#15). The DB
    // section wins (it can delete both sides); drop the local twin. The keys
    // fill in as the "Gemerkte Reisen" tiles resolve their journeys, so a
    // duplicate can flash on first paint and then collapse.
    final savedReiseIds = ref.watch(dbSavedReiseIdsProvider);
    final dbKeys = savedReiseIds.keys.toSet();
    // When signed into a DB account, the user's REAL booked tickets lead the
    // list. Logged out, only the local/offline saved trips show — that fallback
    // stays exactly as before.
    final loggedIn = ref.watch(dbAuthProvider).isLoggedIn;
    // Tickets added by order number + surname need no login, so the ticket
    // list is watched either way (logged out it only holds those).
    final hasManual =
        (ref.watch(manualOrdersProvider).asData?.value ?? const []).isNotEmpty;
    final tickets = (loggedIn || hasManual)
        ? ref.watch(ticketTripsProvider)
        : null;
    final ticketTrips = tickets?.asData?.value ?? const <DbTicketTrip>[];
    // A trip that's ALSO a bought ticket renders as that ticket — bookmarking
    // it locally used to list it twice, once per section (#23). Same rule the
    // "Gemerkte Reisen" twins already follow (#15).
    final ticketKeys = {
      for (final t in ticketTrips)
        if (t.journeyKey != null) t.journeyKey!,
    };
    bool shownAsDbTrip(SavedJourney j) =>
        dbKeys.contains(j.key) || ticketKeys.contains(j.key);
    final upcoming = lib.upcomingJourneys
        .where((j) => !shownAsDbTrip(j))
        .toList();
    final past = lib.pastJourneys.where((j) => !shownAsDbTrip(j)).toList();
    final stats = ref.watch(travelStatsProvider);
    // A ticket for a trip that's over belongs under "Vergangene Reisen", not on
    // top as if it were today's (#23).
    final upcomingTickets = ticketTrips.where((t) => !t.isPast).toList();
    final pastTickets = ticketTrips.where((t) => t.isPast).toList();
    final savedReisen = loggedIn ? ref.watch(savedReisenProvider) : null;
    // A gemerkte Reise the user has since BOUGHT comes back from the account as
    // BOTH an order and a tracked trip, so the same journey was listed twice:
    // once as a ticket on top, once under "Gemerkte Reisen" (#80).
    final boughtIds = boughtSavedReiseIds(
      savedReiseIds: savedReiseIds,
      ticketKeys: ticketKeys,
    );
    // A gemerkte Reise whose start day is already behind us belongs under
    // "Vergangene Reisen", not on top as if it still lay ahead (#46).
    final savedList =
        (savedReisen?.asData?.value ?? const <DbSavedReiseIndex>[])
            .where((s) => !boughtIds.contains(s.rkUuid))
            .toList();
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    bool reiseIsPast(DbSavedReiseIndex s) =>
        s.startDatum != null && s.startDatum!.isBefore(todayStart);
    final savedUpcoming = savedList.where((s) => !reiseIsPast(s)).toList();
    final savedPast = savedList.where(reiseIsPast).toList()
      ..sort(
        (a, b) => (b.startDatum ?? DateTime(0)).compareTo(
          a.startDatum ?? DateTime(0),
        ),
      );
    final hasLocal =
        upcoming.isNotEmpty ||
        past.isNotEmpty ||
        ref.watch(recurringTripsProvider).trips.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Reisen')),
        actions: [
          IconButton(
            tooltip: tr('Ticket hinzufügen'),
            icon: const Icon(Icons.add_card),
            onPressed: () => showAddTicketDialog(context),
          ),
          if (loggedIn || hasLocal || hasManual)
            IconButton(
              tooltip: tr('Reisen als CSV exportieren'),
              icon: const Icon(Icons.ios_share),
              onPressed: () => _exportTrips(context, ref),
            ),
          // The big "deine Reisestatistik" card below is the way to the stats —
          // the AppBar icon was a second button to the same screen.
          const AppMenuButton(),
        ],
      ),
      body: (!loggedIn && !hasLocal && !hasManual)
          ? _empty(context)
          : RefreshIndicator(
              onRefresh: () async {
                // Pull-to-refresh = force a foreground fetch (bypasses the
                // disk cache's stale-while-revalidate). The controller
                // handles fallback to the cache on failure so the user is
                // never left with an empty list.
                await Future.wait([
                  if (loggedIn)
                    ref.read(reisenuebersichtProvider.notifier).refresh(),
                  ref.read(manualOrdersProvider.notifier).refreshAll(),
                ]);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                // Clear the floating nav bar — it hovers over this list.
                padding: EdgeInsets.only(
                  top: 8,
                  bottom: 32 + AppNavBar.insetOf(context),
                ),
                children: [
                  // Always-visible live Reisefortschritt for the soonest active
                  // trip (self-hides unless in progress or departing soon) — the
                  // in-app stand-in for a Live Activity / home widget.
                  if (upcoming.isNotEmpty)
                    TripProgressCard(
                      journey: withLiveTimes(upcoming.first.journey, liveTrips),
                      activeOnly: true,
                    ),
                  _constructionRadar(context, ref),
                  if (!stats.isEmpty) _statsTeaser(context, stats),
                  // Official DB tickets (bought on the account) whose trip is
                  // still ahead. No section header — tickets render directly so
                  // the surface stays glanceable, the way DB Navigator's Reisen
                  // tab does. The ones already travelled drop to the bottom.
                  if (tickets != null)
                    tickets.when(
                      data: (_) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final t in upcomingTickets)
                            _OfficialTicketTile(trip: t),
                        ],
                      ),
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (e, _) => Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Text(
                          tr('Tickets konnten nicht geladen werden.'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  // Gemerkte Reisen — official "Meine Reisen" the user marked
                  // on DB, minus the ones already behind us (those drop to
                  // "Vergangene Reisen" below, #46).
                  if (savedUpcoming.isNotEmpty) ...[
                    _sectionHeader(
                      context,
                      tr('Gemerkte Reisen'),
                      savedUpcoming.length,
                    ),
                    for (final s in savedUpcoming) _SavedReiseTile(index: s),
                  ],
                  RecurringTripsSection(
                    header: (title, count) =>
                        _sectionHeader(context, title, count),
                  ),
                  if (upcoming.isNotEmpty) ...[
                    _sectionHeader(
                      context,
                      tr('Anstehende Reisen'),
                      upcoming.length,
                    ),
                    for (final j in upcoming) _entry(context, ref, j),
                  ],
                  // (past trips below — a DB trip that already rendered above
                  // is filtered out of `upcoming`, see the build header.)
                  if (past.isNotEmpty ||
                      pastTickets.isNotEmpty ||
                      savedPast.isNotEmpty) ...[
                    _sectionHeader(
                      context,
                      tr('Vergangene Reisen'),
                      past.length + pastTickets.length + savedPast.length,
                    ),
                    ..._pastRows(context, ref, past, pastTickets),
                    for (final s in savedPast)
                      _SavedReiseTile(index: s, past: true),
                  ],
                ],
              ),
            ),
    );
  }

  /// The Reisen tab as CSV through the share sheet (#72). Loads what the tiles
  /// may not have loaded yet (tickets, gemerkte Reisen) — every one of those
  /// is disk-cached, so this is quick after the tab has been open once.
  Future<void> _exportTrips(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text(tr('Reisen werden zusammengestellt …'))),
    );
    try {
      final loggedIn = ref.read(dbAuthProvider).isLoggedIn;
      final tickets = await ref.read(ticketTripsProvider.future);
      final saved = loggedIn
          ? await ref.read(savedReisenProvider.future)
          : const <DbSavedReiseIndex>[];
      final savedJourneys = <String, Journey?>{};
      for (final s in saved) {
        try {
          savedJourneys[s.rkUuid] = await ref.read(
            savedReiseJourneyProvider(s.rkUuid).future,
          );
        } catch (_) {
          savedJourneys[s.rkUuid] = null;
        }
      }
      final lib = ref.read(libraryProvider);
      final rows = tripExportRows(
        tickets: tickets,
        savedReisen: saved,
        savedJourneys: savedJourneys,
        local: [...lib.pastJourneys, ...lib.upcomingJourneys],
        savedReiseIds: ref.read(dbSavedReiseIdsProvider),
      );
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/besser-bahn-reisen.csv');
      await file.writeAsString(tripsToCsv(rows));
      messenger.hideCurrentSnackBar();
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], subject: tr('Reisen (CSV)')),
      );
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(tr('Export fehlgeschlagen: {error}', {'error': e})),
        ),
      );
    }
  }

  /// "Vergangene Reisen": bought tickets and local bookmarks in ONE list, most
  /// recent first — a trip that's over is a trip that's over, whichever side it
  /// came from (#23).
  List<Widget> _pastRows(
    BuildContext context,
    WidgetRef ref,
    List<SavedJourney> past,
    List<DbTicketTrip> tickets,
  ) {
    final rows = <({DateTime? end, Widget child})>[
      for (final t in tickets)
        (end: t.endTime, child: _OfficialTicketTile(trip: t, past: true)),
      for (final j in past)
        (end: j.endTime, child: _entry(context, ref, j, past: true)),
    ]..sort((a, b) => (b.end ?? DateTime(0)).compareTo(a.end ?? DateTime(0)));
    return [for (final r in rows) r.child];
  }

  /// Bauarbeiten-Radar (#62): warns days ahead when a saved route has a planned
  /// construction / replacement-service disruption on an upcoming day. Self-
  /// hiding — nothing renders while scanning, on error, or when all clear.
  Widget _constructionRadar(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(constructionRadarProvider);
    final list = alerts.asData?.value ?? const <ConstructionAlert>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Card(
        color: theme.colorScheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.construction,
                    color: theme.colorScheme.onTertiaryContainer,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Bauarbeiten auf deinen Strecken'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final a in list) ...[
                Text(
                  a.routeLabel,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                for (final note in a.notes.take(2))
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 6),
                    child: Text(
                      '• $note',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Compact lifetime-stats banner that taps through to the full screen.
  Widget _statsTeaser(BuildContext context, TravelStats stats) {
    final theme = Theme.of(context);
    final km = stats.totalKm >= 100
        ? NumberFormat('#,##0', L10n.intlLocale).format(stats.totalKm.round())
        : NumberFormat('#,##0.0', L10n.intlLocale).format(stats.totalKm);
    final pct = (stats.onTimeRate * 100).round();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Card(
        color: theme.colorScheme.primaryContainer,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.push('/stats'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.insights,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stats.tripCount == 1
                            ? tr('{km} km · 1 Fahrt', {'km': km})
                            : tr('{km} km · {n} Fahrten', {
                                'km': km,
                                'n': stats.tripCount,
                              }),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        tr('{pct} % pünktlich · deine Reisestatistik', {
                          'pct': pct,
                        }),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer
                              .withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry(
    BuildContext context,
    WidgetRef ref,
    SavedJourney saved, {
    bool past = false,
  }) {
    final liveTrips = ref.watch(liveTripTrackerProvider.select((s) => s.trips));
    return Dismissible(
      key: ValueKey(saved.key),
      direction: DismissDirection.endToStart,
      dismissThresholds: _dismissThresholds,
      background: _deleteBackground(context),
      onDismissed: (_) => _dismissJourney(context, ref, saved),
      child: Opacity(
        opacity: past ? 0.7 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _dateLabel(context, saved),
            JourneyCard(
              journey: withLiveTimes(saved.journey, liveTrips),
              // Swipe-to-delete is out of reach for TalkBack (#74).
              onRemove: () => _dismissJourney(context, ref, saved),
            ),
            // Only for trips still ahead: packing a trip you've already taken
            // is pure noise (and would auto-refresh nothing).
            if (!past)
              OfflinePackageBar(journey: saved.journey, journeyKey: saved.key),
          ],
        ),
      ),
    );
  }

  Widget _dateLabel(BuildContext context, SavedJourney saved) =>
      _TripDateLabel(saved.journey.plannedDeparture ?? saved.journey.departure);

  Widget _sectionHeader(BuildContext context, String title, int count) {
    return Semantics(
      header: true,
      child: _sectionHeaderText(context, title, count),
    );
  }

  Widget _sectionHeaderText(BuildContext context, String title, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      // A header node, so TalkBack's "Überschriften" navigation jumps between
      // Tickets / Anstehend / Vergangen instead of walking every card (#74).
      child: Text(
        '$title ($count)',
        semanticsLabel: '$title, $count',
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _empty(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bookmark_border,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant.withAlpha(80),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Noch keine Reisen gespeichert'),
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Suche eine Verbindung und tippe in der Detailansicht\nauf das Lesezeichen, um sie hier zu speichern.\nMit DB-Konto-Login (Profil) erscheinen hier deine\nechten gekauften Tickets.',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => showAddTicketDialog(context),
              icon: const Icon(Icons.add_card),
              label: Text(tr('Ticket hinzufügen')),
            ),
          ],
        ),
      ),
    );
  }
}

/// One server-side "Gemerkte Reise" (tracked but unpaid). Lazily fetches the
/// individual reise via `/mob/reisen/{rkUuid}` and renders it as a regular
/// JourneyCard. Tap → /connection (no ticket — just the Reiseplan).
/// A swipe has to travel most of the card before it deletes. The default 40 %
/// fires on the sideways drift of an ordinary diagonal scroll, which cost
/// people whole saved trips (#51).
const Map<DismissDirection, double> _dismissThresholds = {
  DismissDirection.endToStart: 0.62,
};

Widget _deleteBackground(BuildContext context) => Container(
  alignment: Alignment.centerRight,
  padding: const EdgeInsets.only(right: 28),
  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
  decoration: BoxDecoration(
    color: Theme.of(context).colorScheme.errorContainer,
    borderRadius: BorderRadius.circular(16),
  ),
  child: Icon(
    Icons.delete_outline,
    color: Theme.of(context).colorScheme.onErrorContainer,
  ),
);

/// Swipe-delete a saved trip with an undo window (#51).
///
/// Only the local entry goes immediately — that's what makes the row vanish.
/// The irreversible halves (the DB account's "gemerkte Reise" and the
/// downloaded offline package) wait until the snackbar closes unclaimed, so
/// "Rückgängig" is a pure local restore instead of re-creating a server trip
/// and re-downloading megabytes.
void _dismissJourney(BuildContext context, WidgetRef ref, SavedJourney saved) {
  final key = saved.key;
  // Read every dependency up front: the row is being removed, so this widget's
  // `ref` must not be touched once the snackbar callback runs.
  final library = ref.read(libraryProvider.notifier);
  final offline = ref.read(offlinePackagesProvider.notifier);
  final reiseIds = ref.read(dbSavedReiseIdsProvider.notifier);
  final loggedIn = ref.read(dbAuthProvider).isLoggedIn;
  final account = ref.read(dbAccountServiceProvider);
  final reisen = ref.read(reisenuebersichtProvider.notifier);

  final existing = ref
      .read(libraryProvider)
      .journeys
      .where((j) => j.key == key)
      .firstOrNull;
  library.removeJourney(key);

  var undone = false;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // Two seconds is not enough to notice a trip vanished, let alone undo
        // it.
        duration: const Duration(seconds: 7),
        content: Text(tr('Reise entfernt')),
        action: SnackBarAction(
          label: tr('Rückgängig'),
          onPressed: () {
            undone = true;
            library.restoreJourney(existing ?? saved);
          },
        ),
      ),
    ).closed.then((_) {
      if (undone) return;
      // Swiping used to delete the local copy only, leaving the trip in the DB
      // account: it kept showing under "Gemerkte Reisen" with an empty
      // bookmark, and re-saving it then created duplicates (#15). Both sides go.
      final rkUuid = reiseIds.take(key);
      if (loggedIn && rkUuid != null) {
        Future(() async {
          try {
            await account.deleteReise(rkUuid);
            await reisen.refresh();
          } catch (_) {
            /* best-effort — the local entry is already gone */
          }
        });
      }
      // The trip is gone, so its offline package is just orphaned bytes.
      offline.delete(key);
    });
}

/// Date line above a trip card: "Heute · 14:30" / "Morgen · …" / "Gestern ·
/// …", else the date. Every list entry (local trip, Gemerkte Reise, ticket)
/// carries it, so trips on different days can be told apart (#107).
class _TripDateLabel extends StatelessWidget {
  final DateTime? departure;
  const _TripDateLabel(this.departure);

  @override
  Widget build(BuildContext context) {
    final dep = departure;
    if (dep == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 16, 0),
      child: Text(
        _relativeDate(dep),
        // "·" is read out as a symbol name; a comma is just a pause.
        semanticsLabel: _relativeDate(dep).replaceAll(' · ', ', '),
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// Day boundaries in German rail time, so a connection around midnight
  /// keeps its DB day abroad.
  static String _relativeDate(DateTime dt) {
    final b = dt.berlin;
    final now = DateTime.now().berlin;
    final d = DateTime(b.year, b.month, b.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = d.difference(today).inDays;
    if (diff == 0) return tr('Heute · {time}', {'time': b.hhmm});
    if (diff == 1) return tr('Morgen · {time}', {'time': b.hhmm});
    if (diff == -1) return tr('Gestern · {time}', {'time': b.hhmm});
    return b.dayMonthYear;
  }
}

class _SavedReiseTile extends ConsumerWidget {
  final DbSavedReiseIndex index;

  /// Rendered under "Vergangene Reisen" — dimmed like the other past trips.
  final bool past;
  const _SavedReiseTile({required this.index, this.past = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journey = ref.watch(savedReiseJourneyProvider(index.rkUuid));
    final j = journey.asData?.value;
    final Widget content;
    if (j != null && j.legs.isNotEmpty) {
      // Swipeable like a local trip: a "Gemerkte Reise" had no delete
      // affordance at all here, so a trip orphaned in the DB account couldn't
      // be removed from this screen by any gesture (#15).
      content = Dismissible(
        key: ValueKey('db-${index.rkUuid}'),
        direction: DismissDirection.endToStart,
        dismissThresholds: _dismissThresholds,
        background: _deleteBackground(context),
        onDismissed: (_) => _dismissJourney(
          context,
          ref,
          // No local entry to carry over here — the trip lives in the DB
          // account. Undo re-saves it locally and keeps the server copy.
          SavedJourney(
            journey: j,
            savedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TripDateLabel(j.plannedDeparture ?? j.departure),
            JourneyCard(
              journey: j,
              onTap: () => context.push('/connection', extra: j),
              onRemove: () => _dismissJourney(
                context,
                ref,
                SavedJourney(
                  journey: j,
                  savedAtMs: DateTime.now().millisecondsSinceEpoch,
                ),
              ),
            ),
            // Same journey key derivation the delete path above uses, so a
            // package always belongs to exactly one trip however it was saved.
            OfflinePackageBar(
              journey: j,
              journeyKey: SavedJourney(journey: j, savedAtMs: 0).key,
            ),
          ],
        ),
      );
    } else {
      final theme = Theme.of(context);
      content = Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: ListTile(
          leading: Icon(Icons.bookmark, color: theme.colorScheme.primary),
          title: Text(
            index.startDatum != null
                ? DateFormat(
                    'EEE, dd.MM.yyyy · HH:mm',
                    L10n.intlLocale,
                  ).format(index.startDatum!.berlin)
                : tr('Gemerkte Reise'),
          ),
          subtitle: Text(
            journey is AsyncLoading ? tr('lädt…') : tr('Konnte nicht laden'),
          ),
        ),
      );
    }
    return past ? Opacity(opacity: 0.55, child: content) : content;
  }
}

/// A booked official ticket in the Reisen list. The trip plan is already
/// resolved by [ticketTripsProvider]; once it parsed, this renders the same
/// [JourneyCard] used in search — so a bought ticket looks exactly like a found
/// connection, just routed to the ticket detail on tap. Falls back to a compact
/// placeholder tile when the Verbindung can't be parsed.
///
/// [past] dims it and prefixes the travel date, matching a past local trip —
/// a ticket for last week's trip used to sit on top looking current (#23).
class _OfficialTicketTile extends ConsumerWidget {
  final DbTicketTrip trip;
  final bool past;
  const _OfficialTicketTile({required this.trip, this.past = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = trip.index;
    // Use the leg this trip actually resolved — a round trip books outbound
    // and return under one auftragsnummer, each its own kundenwunschId (#90).
    // Deriving `.first` here made both tiles open the same leg.
    final kwId = trip.ticketKey.contains('/')
        ? trip.ticketKey.split('/').last
        : '';
    if (kwId.isEmpty) return const SizedBox.shrink();
    void onTap() => context.push(
      '/ticket',
      extra: {'auftragsnummer': index.auftragsnummer, 'kundenwunschId': kwId},
    );

    final t = trip.ticket;
    final theme = Theme.of(context);
    final Widget tile;
    if (trip.journey != null) {
      tile = JourneyCard(
        journey: withLiveTimes(
          trip.journey!,
          ref.watch(liveTripTrackerProvider.select((s) => s.trips)),
        ),
        onTap: onTap,
      );
    } else {
      // Placeholder while loading / when verbindung can't be parsed.
      tile = Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: ListTile(
          leading: Icon(
            Icons.confirmation_number_outlined,
            color: theme.colorScheme.primary,
          ),
          title: Text(
            t != null && (t.vonName != null || t.nachName != null)
                ? '${t.vonName ?? '—'} → ${t.nachName ?? '—'}'
                : tr('Auftrag {nr}', {'nr': index.auftragsnummer}),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              if ((t?.gueltigAb ?? index.aenderungsDatum) != null)
                DateFormat(
                  'dd.MM.yyyy',
                ).format((t?.gueltigAb ?? index.aenderungsDatum)!.berlin),
              if (t != null && t.hasClass)
                t.firstClass ? tr('1. Kl.') : tr('2. Kl.'),

              if (t?.angebotsname != null) t!.angebotsname!,
            ].where((s) => s.isNotEmpty).join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
    }
    final dep =
        trip.journey?.plannedDeparture ??
        trip.journey?.departure ??
        t?.gueltigAb;
    // Only label a card tile: the placeholder already shows the date.
    final label = trip.journey != null
        ? _TripDateLabel(dep)
        : const SizedBox.shrink();
    if (!past) {
      // A booked upcoming trip is the strongest case for an offline package —
      // and the only one where the ticket part can actually report a ticket.
      final j = trip.journey;
      final key = trip.journeyKey;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label,
          tile,
          if (j != null && key != null)
            OfflinePackageBar(journey: j, journeyKey: key),
        ],
      );
    }
    return Opacity(
      opacity: 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [label, tile],
      ),
    );
  }
}
