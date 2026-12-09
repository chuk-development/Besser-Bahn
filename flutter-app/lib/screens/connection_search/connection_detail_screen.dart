import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:latlong2/latlong.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_log.dart';
import '../../core/a11y_labels.dart';
import '../../core/extensions.dart';
import '../../core/lift_outage_transfer.dart';
import '../../core/missed_connection.dart';
import '../../core/trip_metrics.dart';
import '../../core/share_text.dart';
import '../../models/coach_sequence.dart';
import '../../models/journey.dart';
import '../../models/library_models.dart';
import '../../models/station.dart';
import '../../models/station_map.dart';
import '../../models/trip.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/recurring_trips.dart';
import '../../l10n/l10n.dart';
import '../../providers/library_provider.dart';
import '../../providers/recurring_trips_provider.dart';
import '../../widgets/recurring_trip_sheet.dart';
import '../../providers/live_trip_provider.dart';
import '../../providers/account_provider.dart';
import '../../providers/journey_search_provider.dart';
import '../../providers/service_providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/split_ticket_provider.dart';
import '../../providers/regional_transit_provider.dart';
import '../../providers/station_map_provider.dart';
import '../../providers/stopover_plan_provider.dart';
import '../../providers/travel_stats_provider.dart';
import '../../services/db_api_service.dart';
import '../../services/regional_transit_service.dart'
    show RegionalTransitService, PlatformCorrection;
import '../../services/notification_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/ui/message_card.dart';
import '../../utils/earlier_alight.dart';
import '../../utils/leg_swap.dart';
import '../../utils/plain_language.dart';
import '../../utils/transfer_risk.dart';
import '../../utils/split_stops.dart';
import '../../widgets/departure_card.dart';
import '../../widgets/fahrgastrechte_card.dart';
import '../../widgets/rights_now_card.dart';
import '../../widgets/offline_package_bar.dart';
import '../../widgets/prediction_badge.dart';
import '../../widgets/product_badge.dart';
import '../../widgets/traewelling_logo.dart';
import '../../widgets/trip_progress_inline.dart';
import '../../widgets/trwl_checkin_sheet.dart';
import '../train_lookup/widgets/train_detail_view.dart';
import 'best_price_calendar_screen.dart' show formatEuroCents;
import 'widgets/earlier_onward_hint.dart';
import 'widgets/tight_chain_hint.dart';
import '../../utils/earlier_onward.dart';
import 'widgets/leg_switcher.dart';
import 'widgets/transfer_coach_hint.dart';
import '../../widgets/app_nav_bar.dart';

/// In-memory cache (app session) so a leg's train data is fetched once and
/// reused — scrolling away and back never re-downloads or rebuilds from
/// scratch; cached data shows instantly and refreshes in the background.
final Map<String, Trip> _tripCache = {};
final Map<String, CoachSequence> _coachCache = {};

/// Full multi-leg connection as ONE screen: each train's complete detail
/// (header, live map, coach sequence, stops) stacked vertically — scroll down
/// to the next train. No intermediate "pick a leg" screen.
/// Identifies the booked ticket whose Reiseplan this screen is showing.
typedef TicketRef = ({String auftragsnummer, String kundenwunschId});

class ConnectionDetailScreen extends ConsumerStatefulWidget {
  final Journey journey;

  /// When this Reiseplan belongs to a *bought* ticket (opened from the Reisen
  /// tab), this ref points at the order so the AppBar can offer a "Ticket"
  /// action that opens the official Handyticket. Null for plain search-result
  /// connections.
  final TicketRef? ticketRef;

  /// Opened straight from a result list, so the alternatives are literally one
  /// back-tap away. "Alternative Verbindungen" then just re-runs the search the
  /// user came from — a second back button (#25). It stays for the ways in that
  /// have NO results behind them: the Reisen tab, a ticket, a saved trip.
  final bool fromSearch;

  /// Opened from the Live Update: scroll straight to the train the rider is
  /// on right now (or the next one), instead of the top of the trip.
  final bool focusCurrentLeg;

  const ConnectionDetailScreen({
    super.key,
    required this.journey,
    this.ticketRef,
    this.fromSearch = false,
    this.focusCurrentLeg = false,
  });

  @override
  ConsumerState<ConnectionDetailScreen> createState() =>
      _ConnectionDetailScreenState();
}

/// [old] up to where [alternative] starts, then [alternative]: the legs
/// already ridden stay part of the trip (stats, history), the rest is
/// replaced. A leg of [old] counts as ridden when it arrives no later than the
/// alternative's first departure.
Journey mergeAlternative(Journey old, Journey alternative) {
  final start =
      alternative.legs.firstOrNull?.departure ??
      alternative.legs.firstOrNull?.plannedDeparture;
  final ridden = start == null
      ? const <JourneyLeg>[]
      : old.legs.where((l) {
          final arr = l.arrival ?? l.plannedArrival;
          return arr != null && !arr.isAfter(start);
        }).toList();
  return Journey(
    legs: [...ridden, ...alternative.legs],
    refreshToken: alternative.refreshToken,
    price: old.price,
    disruptions: alternative.disruptions,
  );
}

class _ConnectionDetailScreenState
    extends ConsumerState<ConnectionDetailScreen> {
  // The working itinerary. Starts as the passed journey; swapping a leg via
  // "Weitere Abfahrten" rebuilds it (and drops the price/recon, which no longer
  // match the custom combination).
  late Journey _journey = widget.journey;

  /// True while the itinerary on screen is the rider's own swapped version
  /// from the library, not the one this screen was opened with (a ticket
  /// always rebuilds the booked plan) — shown with a way back.
  bool _showingSavedSwap = false;

  /// Legs as "train ids" — equal when two itineraries ride the same trains.
  static String _trainsOf(Journey j) => j.legs
      .where((l) => !l.isWalking)
      .map((l) => l.tripId ?? '${l.line?.name}@${l.plannedDeparture}')
      .join('|');

  /// Take the saved, swapped version of this trip if there is one.
  ///
  /// A swap is stored on the saved trip (same key: origin, destination,
  /// first departure — a middle leg does not change it). But a ticket opens
  /// with the booked plan from the order every time, so the swap seemed
  /// forgotten: the S5 the rider switched to was the S3 again on reopen.
  /// Not from a result list: there the rider looks at that exact connection.
  bool _adoptSavedSwap(LibraryState lib) {
    if (widget.fromSearch || _showingSavedSwap) return false;
    final key = SavedJourney(journey: widget.journey, savedAtMs: 0).key;
    final saved = lib.journeys.where((j) => j.key == key).firstOrNull;
    if (saved == null) return false;
    if (_trainsOf(saved.journey) == _trainsOf(widget.journey)) return false;
    _journey = saved.journey;
    _showingSavedSwap = true;
    return true;
  }

  /// The trip is under way: first departure passed, last arrival not yet.
  bool _underway(DateTime now) {
    final legs = _journey.legs;
    if (legs.isEmpty) return false;
    final dep = legs.first.departure ?? legs.first.plannedDeparture;
    final arr = legs.last.arrival ?? legs.last.plannedArrival;
    return dep != null && arr != null && now.isAfter(dep) && now.isBefore(arr);
  }

  @override
  void initState() {
    super.initState();
    _adoptSavedSwap(ref.read(libraryProvider));
    // Cold start: the library may not be read yet when this screen opens.
    ref.listenManual(libraryProvider, (prev, next) {
      if (!mounted || _journey != widget.journey) return;
      if (_adoptSavedSwap(next)) setState(() {});
    });
    // A trip in progress opens at the train the rider is on (or waits for),
    // from wherever it was opened — not only from the Live Update.
    if (widget.focusCurrentLeg || _underway(DateTime.now())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToCurrentLeg();
        Future<void>.delayed(const Duration(milliseconds: 900), () {
          if (mounted) _scrollToCurrentLeg();
        });
      });
    }
  }

  /// One anchor per leg section, so [_scrollToCurrentLeg] can reach it.
  final _legAnchors = <int, GlobalKey>{};
  GlobalKey _legAnchor(int i) => _legAnchors.putIfAbsent(i, GlobalKey.new);

  /// Index of the leg the rider is on now: the transit leg that has departed
  /// and not yet arrived (live times when known), else the next one to depart,
  /// else the last. Null when the journey has no transit leg.
  int? _currentLegIndex(List<JourneyLeg> legs, DateTime now) {
    int? next;
    int? last;
    for (var i = 0; i < legs.length; i++) {
      final leg = legs[i];
      if (leg.isWalking) continue;
      last = i;
      final dep = _liveDepartureOf(leg) ?? leg.plannedDeparture;
      final arr = _liveArrivalOf(leg) ?? leg.plannedArrival;
      if (dep == null) continue;
      if (!now.isBefore(dep) && (arr == null || now.isBefore(arr))) return i;
      if (next == null && now.isBefore(dep)) next = i;
    }
    return next ?? last;
  }

  /// Scrolls the current leg to the top. Run twice: once when the list is
  /// first laid out, once after the live data had a moment to change the
  /// heights above it.
  void _scrollToCurrentLeg() {
    final i = _currentLegIndex(journey.legs, DateTime.now());
    if (i == null || i == 0) return;
    final ctx = _legAnchors[i]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.02,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  Journey get journey => _journey;

  /// Bumped on pull-to-refresh. Handed to each leg section as a plain value
  /// (NOT part of its key), so a refresh nudges the sections to re-fetch in
  /// place instead of remounting them.
  int _refreshTick = 0;

  /// Pull-to-refresh: re-fetch every leg's live data **in the background**,
  /// leaving what's on screen exactly where it is until fresh data replaces it.
  ///
  /// The old version cleared the trip cache and rebuilt the sections from
  /// scratch — so a refresh in a dead spot (tunnel, Funkloch) wiped the
  /// timeline to the "details unavailable" fallback and, if the re-fetch then
  /// failed, left the rider with *less* than before they pulled. Now the cache
  /// is kept: the sections show their current data throughout and quietly swap
  /// in the new data leg by leg as it lands, or keep the old if a leg's fetch
  /// fails. No blank screen, no contradiction between a half-loaded timeline
  /// and the rest of the view.
  Future<void> _refreshAll() async {
    if (mounted) setState(() => _refreshTick++);
    // Hold the spinner briefly so the pull reads as "doing something"; the
    // actual fetches run inside the sections and update them as they return.
    await Future.delayed(const Duration(milliseconds: 700));
  }

  /// Take [next] as the itinerary on screen — and, if this trip is saved,
  /// carry the saved entry over to it.
  ///
  /// Every leg swap used to live only in this screen's state, so the library
  /// kept the itinerary as originally saved: reminders, live companion and
  /// background tracking all went on alerting for the train the rider had just
  /// swapped away (#58).
  void _adoptJourney(Journey next, {bool refresh = false}) {
    final oldKey = SavedJourney(journey: _journey, savedAtMs: 0).key;
    setState(() {
      _journey = next;
      if (refresh) _refreshTick++;
    });
    ref.read(libraryProvider.notifier).replaceJourney(oldKey, next);
  }

  /// Swap leg [index] for [newLeg] picked from "Weitere Abfahrten".
  void _replaceLeg(int index, JourneyLeg newLeg) {
    final legs = List<JourneyLeg>.of(_journey.legs);
    if (index < 0 || index >= legs.length) return;
    final old = legs[index];
    legs[index] = newLeg;
    _adoptJourney(
      Journey(legs: legs),
    ); // price/refreshToken intentionally dropped

    // Taking a later (or earlier) train on Kiel→München does not only change
    // that leg — everything behind it moves with it. The old onward legs
    // describe trains that have long gone, or that the rider now waits an hour
    // for, so they are re-planned from the new arrival (#55-Umstieg).
    final newArrival = newLeg.arrival ?? newLeg.plannedArrival;
    if (tailNeedsReplan(
      legs,
      index,
      oldArrival: old.arrival ?? old.plannedArrival,
      newArrival: newArrival,
    )) {
      _replanTail(index, newArrival!);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: Duration(seconds: 3),
        content: Text(tr('Fahrt ersetzt · Preis ggf. neu suchen')),
      ),
    );
  }

  /// The transit leg whose incoming change gets the "Schneller ankommen"
  /// card: the first one still ahead with a wait of 10+ minutes. Null = none.
  int? _tightChainIndex(List<JourneyLeg> legs, DateTime now) {
    for (var i = 0; i < legs.length; i++) {
      if (legs[i].isWalking) continue;
      final prev = _prevTransitLeg(legs, i);
      if (prev == null) continue;
      final arr = _liveArrivalOf(prev);
      final dep = _liveDepartureOf(legs[i]);
      if (arr == null || dep == null || !dep.isAfter(now)) continue;
      if (dep.difference(arr).inMinutes >= 10) return i;
    }
    return null;
  }

  /// Take the tight chain: everything after [prevIndex] becomes [chain].
  void _applyTightChain(int prevIndex, Journey chain) {
    final legs = _journey.legs;
    if (prevIndex < 0 || prevIndex >= legs.length) return;
    _adoptJourney(
      Journey(legs: [...legs.sublist(0, prevIndex + 1), ...chain.legs]),
      refresh: true,
    );
    final arr = chain.legs.last.arrival ?? chain.legs.last.plannedArrival;
    _snack(
      tr('Schnellere Kette übernommen') +
          (arr != null ? ' · ${tr('Ankunft {time}', {'time': arr.hhmm})}' : ''),
    );
  }

  /// Take a "Früher weiter" suggestion: everything after the arriving train
  /// [prevIndex] up to the following train [followingIndex] becomes the found
  /// connection. The following train stays — the hint only offers what still
  /// reaches it — so there is nothing to re-plan.
  void _applyEarlierOnward(
    int prevIndex,
    int? followingIndex,
    EarlierOnward onward,
  ) {
    final legs = _journey.legs;
    if (prevIndex < 0 || prevIndex >= legs.length) return;
    if (followingIndex != null &&
        (followingIndex <= prevIndex || followingIndex > legs.length)) {
      return;
    }
    _adoptJourney(
      Journey(
        legs: spliceEarlierOnward(
          legs,
          prevIndex + 1,
          followingIndex,
          onward.journey,
        ),
      ),
      refresh: true,
    );
    final t = onward.train;
    final dep = t.departure ?? t.plannedDeparture;
    _snack(
      tr('Früher weiter: {train} übernommen', {
        'train':
            '${t.line?.name ?? tr('Zug')}${dep != null ? ' ${dep.hhmm}' : ''}',
      }),
    );
  }

  /// Re-plan everything after leg [index] from [arrival] onwards.
  ///
  /// One search from that leg's destination to the journey's own destination.
  /// Failure keeps the itinerary as swapped and says so — a stale tail the
  /// rider can see beats silently pretending the swap didn't happen, but it
  /// must not pass as a checked connection either.
  Future<void> _replanTail(int index, DateTime arrival) async {
    final legs = List<JourneyLeg>.of(_journey.legs);
    final from = legs[index].destination;
    final to = journey.destination;
    if (to == null ||
        from.vendoLocationId.isEmpty ||
        to.vendoLocationId.isEmpty) {
      _snack(tr('Fahrt ersetzt · Anschlüsse dahinter bitte prüfen'));
      return;
    }
    setState(() => _replanning = true);
    _snack(tr('Fahrt ersetzt · Anschlüsse werden neu gesucht …'));
    try {
      final settings = ref.read(settingsProvider);
      final res = await ref
          .read(vendoServiceProvider)
          .searchJourneys(
            fromLocationId: from.vendoLocationId,
            toLocationId: to.vendoLocationId,
            dateTime: arrival,
            reisende: settings.searchParty.toReisendeJson(),
            deutschlandTicket: settings.hasDeutschlandTicket,
          );
      final onward = firstBoardable(res.journeys, arrival);
      if (!mounted) return;
      setState(() => _replanning = false);
      if (onward == null || onward.legs.isEmpty) {
        _snack(
          tr('Keine Anschlüsse ab {station} gefunden — bitte prüfen', {
            'station': from.name,
          }),
        );
        return;
      }
      _adoptJourney(
        Journey(legs: spliceTail(legs, index, onward)),
        refresh: true,
      );
      final arr = onward.arrival ?? onward.plannedArrival;
      _snack(
        tr('Anschlüsse neu gesucht') +
            (arr != null
                ? ' · ${tr('Ankunft {time}', {'time': arr.hhmm})}'
                : ''),
      );
    } catch (e) {
      AppLog.log('replan after leg swap failed: $e', tag: 'trip-detail');
      if (!mounted) return;
      setState(() => _replanning = false);
      _snack(tr('Anschlüsse konnten nicht neu gesucht werden — bitte prüfen'));
    }
  }

  /// True while [_replanTail] is running — the legs behind the swap are shown
  /// as provisional until it lands.
  bool _replanning = false;

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 4), content: Text(text)),
      );
  }

  /// Rescue option B for the transfer into leg [i] (#26): what the switcher
  /// needs to offer getting off [prev] earlier and going another way.
  ///
  /// Null when there's no train to get off (first leg) or no known
  /// destination. The stop list is built HERE because only this screen holds
  /// the trip cache — the freshest live times of the ridden train, re-fetched
  /// around every stop, versus the search's realtime snapshot.
  EarlierAlightInput? _earlierAlightInput(
    List<JourneyLeg> legs,
    int i,
    JourneyLeg? prev,
  ) {
    if (prev == null) return null;
    final destination = journey.destination;
    if (destination == null || destination.vendoLocationId.isEmpty) return null;
    final prevIndex = legs.indexOf(prev);
    if (prevIndex < 0) return null;
    final trip = prev.tripId != null ? _tripCache[prev.tripId] : null;
    final stops = alightStopsOfLeg(prev, trip: trip);
    if (stops.length < 3) return null; // no stop between board and change
    return EarlierAlightInput(
      journey: journey,
      currentLeg: prev,
      currentLegIndex: prevIndex,
      stops: stops,
      destination: destination,
      onApply: (option) => _applyEarlierAlight(prevIndex, option),
    );
  }

  /// Take a "get off earlier" suggestion: cut the ridden train short at the
  /// new exit and graft the found route on.
  ///
  /// Same deal as [_replaceLeg] — the price/recon of the booked journey no
  /// longer describe what's on screen, so they're dropped and said so. The
  /// ticket warning is repeated here on purpose: this is the moment the rider
  /// commits to leaving a possibly train-bound fare behind.
  void _applyEarlierAlight(int currentLegIndex, EarlierAlightOption option) {
    final legs = rerouteViaEarlierAlight(
      legs: _journey.legs,
      currentLegIndex: currentLegIndex,
      option: option,
    );
    if (legs == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Route konnte nicht übernommen werden.'))),
      );
      return;
    }
    // price/refreshToken intentionally dropped
    _adoptJourney(Journey(legs: legs), refresh: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        content: Text(
          '${tr('Neue Route ab {station}', {'station': option.stop.station.name})}'
          '${option.ticketNote == AlightTicketNote.dTicketCovered ? '' : ' · ${option.ticketNote.label}'}',
        ),
      ),
    );
  }

  /// First non-walking leg after [i], or null — the train this leg connects to.
  JourneyLeg? _nextTransitLeg(List<JourneyLeg> legs, int i) {
    for (var j = i + 1; j < legs.length; j++) {
      if (!legs[j].isWalking) return legs[j];
    }
    return null;
  }

  /// Last non-walking leg before [i], or null — the train you arrive on before
  /// changing into leg [i]. Used to judge whether the transfer into [i] is at
  /// risk and from when you can realistically board.
  JourneyLeg? _prevTransitLeg(List<JourneyLeg> legs, int i) {
    for (var j = i - 1; j >= 0; j--) {
      if (!legs[j].isWalking) return legs[j];
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final legs = journey.legs;
    final ticketRef = widget.ticketRef;
    final missed = MissedConnectionRescue.forJourney(journey);
    final tightAt = _tightChainIndex(legs, DateTime.now());
    return Scaffold(
      appBar: AppBar(
        // Full route is cut off on a phone here → moved into the summary block.
        title: Text(ticketRef != null ? tr('Reiseplan') : tr('Verbindung')),
        actions: [
          // For a booked ticket: prominent "Ticket" action top-right. The
          // BahnCard quick-jump lives on the Ticket view itself, not here —
          // one tap deeper but keeps the Reiseplan AppBar uncluttered.
          if (ticketRef != null)
            IconButton(
              icon: const Icon(Icons.qr_code_2),
              tooltip: tr('Ticket anzeigen'),
              onPressed: () => context.push('/ticket-view', extra: ticketRef),
            ),
          // Teilen + Öffnen folded into one button → a small menu asks which.
          PopupMenuButton<int>(
            icon: const Icon(Icons.ios_share),
            tooltip: tr('Teilen / Öffnen'),
            onSelected: (v) {
              if (v == 0) {
                _shareJourney(context, ref);
              } else if (v == 2) {
                _shareEta(context, ref);
              } else {
                _openOnBahn(context, ref);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 0,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.ios_share),
                  title: Text(tr('Reise teilen')),
                ),
              ),
              PopupMenuItem(
                value: 2,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.pin_drop_outlined),
                  title: Text(tr('Ankunft für Abholer teilen')),
                ),
              ),
              PopupMenuItem(
                value: 1,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.open_in_new),
                  title: Text(tr('Auf bahn.de öffnen')),
                ),
              ),
            ],
          ),
          if (!widget.fromSearch)
            IconButton(
              icon: const Icon(Icons.alt_route),
              // Says what it does: this starts a NEW search for the same route
              // and time. "Alternative Verbindungen" read like an in-place
              // feature (#25).
              tooltip: tr('Andere Fahrten für diese Strecke suchen'),
              onPressed: () => _showAlternatives(context, ref),
            ),
          // Two ways to break this trip up: by ticket (cheaper) or by time (a
          // deliberate stay at a hub). Folded into one "aufteilen" menu — the
          // AppBar has no room for a fifth icon, and they belong together.
          PopupMenuButton<int>(
            icon: const Icon(Icons.call_split),
            tooltip: tr('Reise aufteilen'),
            onSelected: (v) => v == 0
                ? _openSplitTicket(context, ref)
                : _openStopoverPlan(context),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 0,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.call_split),
                  title: Text(tr('Split-Ticket suchen')),
                  subtitle: Text(tr('Preis aufteilen')),
                ),
              ),
              PopupMenuItem(
                value: 1,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.free_breakfast_outlined),
                  title: Text(tr('Aufenthalt einplanen')),
                  subtitle: Text(tr('Früher fahren, Zeit dazwischen')),
                ),
              ),
            ],
          ),
          // "Reise überwachen" — per-trip live tracking, only offered once the
          // trip is saved locally (there's nothing to track otherwise, and the
          // tracker reads the local library). Explicit and trip-scoped, per
          // the privacy ask in #11.
          Builder(
            builder: (context) {
              final key = SavedJourney(journey: journey, savedAtMs: 0).key;
              final lib = ref.watch(libraryProvider);
              if (!lib.hasJourney(key)) return const SizedBox.shrink();
              final watched = ref
                  .read(libraryProvider.notifier)
                  .isJourneyWatched(key);
              return IconButton(
                icon: Icon(
                  watched
                      ? Icons.notifications_active
                      : Icons.notifications_off_outlined,
                ),
                tooltip: watched
                    ? tr('Benachrichtigungen aktiv — antippen zum Ausschalten')
                    : tr('Diese Reise überwachen'),
                onPressed: () {
                  ref
                      .read(libraryProvider.notifier)
                      .setJourneyWatched(key, !watched);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      duration: const Duration(seconds: 3),
                      content: Text(
                        watched
                            ? tr('Benachrichtigungen für diese Reise aus.')
                            : tr(
                                'Benachrichtigungen an: Erinnerungen, Verspätung, Gleiswechsel, Ausfall & Anschluss.',
                              ),
                      ),
                    ),
                  );
                  if (!watched) NotificationService.requestPermissions();
                },
              );
            },
          ),
          Builder(
            builder: (context) {
              final key = SavedJourney(journey: journey, savedAtMs: 0).key;
              // A trip saved to the DB account but no longer in the local
              // library still IS saved — showing an empty bookmark there made it
              // un-removable, and tapping it created a *second* DB trip (#15).
              final saved =
                  ref.watch(libraryProvider).hasJourney(key) ||
                  ref.watch(dbSavedReiseIdsProvider).containsKey(key);
              return IconButton(
                icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
                tooltip: saved ? tr('Reise entfernen') : tr('Reise speichern'),
                onPressed: () {
                  final wasSaved = saved;
                  // Explicit add/remove, not toggle: when the trip is saved in
                  // the DB account but absent locally, a local toggle would ADD
                  // it — the opposite of what the filled bookmark promises.
                  if (wasSaved) {
                    ref.read(libraryProvider.notifier).removeJourney(key);
                  } else {
                    ref.read(libraryProvider.notifier).toggleJourney(journey);
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      duration: const Duration(seconds: 2),
                      content: Text(
                        wasSaved
                            ? tr('Reise entfernt')
                            : tr('Reise gespeichert'),
                      ),
                    ),
                  );
                  // Saving + 'Automatisch einchecken' on → also push the trip's
                  // train legs to Träwelling. No-op when off / not connected.
                  if (!wasSaved) {
                    autoCheckinSavedJourney(context, ref, journey);
                  }
                  // When signed into a DB account, mirror the bookmark to the
                  // official "Meine Reisen" so it also lives in the DB account
                  // (and gets DB's delay tracking). Best-effort, never blocks UI.
                  _syncDbReise(ref, key, saved: !wasSaved);
                },
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        // Pull down → drop every cached trip for this journey and rebuild the
        // leg sections fresh (new keys), so all live data re-fetches.
        onRefresh: _refreshAll,
        child: ListView(
          padding: EdgeInsets.only(bottom: 32 + AppNavBar.insetOf(context)),
          // Always scrollable so the pull-to-refresh gesture works even when the
          // content is short.
          physics: const AlwaysScrollableScrollPhysics(),
          // Lay out every leg when we must jump to one: a ListView builds
          // lazily, and a leg below the fold has no context to scroll to.
          scrollCacheExtent: widget.focusCurrentLeg
              ? const ScrollCacheExtent.pixels(100000)
              : null,
          children: [
            _summary(context),
            // "Wiederholen …" (#123): only for a saved trip — the one the
            // rider takes again — or one that already repeats.
            Builder(
              builder: (context) {
                final key = SavedJourney(journey: journey, savedAtMs: 0).key;
                final saved = ref.watch(libraryProvider).hasJourney(key);
                final repeats =
                    RecurringTrips.forJourney(
                      ref.watch(recurringTripsProvider).trips,
                      journey,
                    ) !=
                    null;
                if (!saved && !repeats) return const SizedBox.shrink();
                return RecurringTripTile(journey: journey);
              },
            ),
            if (_showingSavedSwap)
              MessageCard(
                icon: Icons.swap_horiz_rounded,
                title: tr('Deine geänderte Fahrt'),
                body: tr(
                  'Du hast hier Züge getauscht. Das Ticket zeigt den gebuchten Plan.',
                ),
                trailing: TextButton(
                  // Back to the booked plan for good: the saved trip
                  // follows, so the next open shows the original too.
                  onPressed: () {
                    _showingSavedSwap = false;
                    _adoptJourney(widget.journey, refresh: true);
                  },
                  child: Text(tr('Original')),
                ),
              ),
            _ownExperience(context),
            _bikeNotice(context),
            _followInstead(context),
            // Offline, the legs below are replayed from this journey's package
            // (see the fallbacks in HafasService/CoachSequenceService/
            // StationMapService). Say how old they are — cached data presented
            // without its age is exactly what makes people distrust it (#29).
            OfflineDataNotice(
              journeyKey: SavedJourney(journey: journey, savedAtMs: 0).key,
            ),
            if (journey.hasCancelledLeg)
              const _JourneyCancelBanner(partial: false)
            else if (journey.hasPartialCancellation)
              const _JourneyCancelBanner(partial: true),
            // Notes about the connection as a whole, above the legs because they
            // can be the only place saying what changed ("Der Zielhalt Berlin
            // Hbf entfällt. Ausstieg in Berlin-Spandau möglich.") — the legs
            // themselves sometimes carry nothing.
            _LegNotes(notes: _visibleNotes(journey.disruptions)),
            _serviceDays(context),
            _buyButton(context, ref),
            // Live companion cards (each self-hides when not applicable):
            // Fahrgastrechte claim on a 60+ min late arrival, and one combined
            // pre-departure card (countdown + "wann musst du los") that
            // disappears once the train has left. The on-board progress lives
            // folded into the summary block above (TripProgressInline).
            RightsNowCard(
              journey: journey,
              ticketKey: widget.ticketRef == null
                  ? null
                  : '${widget.ticketRef!.auftragsnummer}/'
                        '${widget.ticketRef!.kundenwunschId}',
            ),
            FahrgastrechteCard(journey: journey),
            DepartureCard(journey: journey),
            if (missed != null)
              _MissedConnectionCard(
                rescue: missed,
                onPressed: () => _showMissedAlternatives(context, ref, missed),
              ),
            // The legs behind a swapped one are the OLD plan until the re-search
            // lands — say so rather than let them read as checked (#55-Umstieg).
            if (_replanning)
              MessageCard(
                tone: MessageTone.info,
                body: tr('Anschlüsse werden für die neue Ankunft gesucht …'),
              ),
            for (var i = 0; i < legs.length; i++) ...[
              if (i > 0) _transfer(context, ref, legs[i - 1], legs[i]),
              if (legs[i].isWalking)
                _walkLeg(
                  context,
                  ref,
                  legs[i],
                  i > 0 ? legs[i - 1] : null,
                  i + 1 < legs.length ? legs[i + 1] : null,
                )
              else ...[
                // The whole rest rebuilt with tight changes (#Bremen-Kiel: two
                // half-hour waits that 3-minute changes would have skipped).
                // Once per journey, at the first long wait still ahead.
                if (i == tightAt && journey.destination != null)
                  Builder(
                    builder: (_) {
                      final prev = _prevTransitLeg(legs, i)!;
                      final prevIndex = legs.indexOf(prev);
                      return TightChainHint(
                        key: ValueKey('tight-chain-${prev.tripId}'),
                        arriving: prev,
                        arrivingAt: _liveArrivalOf(prev),
                        destination: journey.destination!,
                        bookedArrival: _liveArrivalOf(legs.last),
                        bookedTail: legs.sublist(prevIndex + 1),
                        onApply: (chain) => _applyTightChain(prevIndex, chain),
                      );
                    },
                  ),
                // Long wait here while an earlier train already goes where the
                // next change is → "Früher weiter" (wait at the big station,
                // not on a cold S-Bahn platform). Self-hides otherwise.
                Builder(
                  builder: (_) {
                    final prev = _prevTransitLeg(legs, i);
                    if (prev == null) return const SizedBox.shrink();
                    final following = _nextTransitLeg(legs, i);
                    return EarlierOnwardHint(
                      key: ValueKey(
                        'earlier-onward-${prev.tripId}-${legs[i].tripId}',
                      ),
                      arriving: prev,
                      arrivingAt: _liveArrivalOf(prev),
                      booked: legs[i],
                      bookedDeparture: _liveDepartureOf(legs[i]),
                      following: following,
                      onApply: (onward) => _applyEarlierOnward(
                        legs.indexOf(prev),
                        following == null ? null : legs.indexOf(following),
                        onward,
                      ),
                    );
                  },
                ),
                // Which section of the train you're ON to be in, so the change
                // here is a step across the platform (#27). Sits right under the
                // transfer tile — vendo models the change as a FUSSWEG leg, so
                // that tile is the walk rendered at i-1. Self-hides unless both
                // Wagenreihungen back it up.
                Builder(
                  builder: (_) {
                    final prev = _prevTransitLeg(legs, i);
                    if (prev == null) return const SizedBox.shrink();
                    return TransferCoachHint(
                      key: ValueKey(
                        'coach-hint-${prev.tripId}-${legs[i].tripId}',
                      ),
                      arriving: prev,
                      departing: legs[i],
                      samePlatform: journey.samePlatformTransferInto(legs[i]),
                    );
                  },
                ),
                if (legs[i].cancelled ||
                    legs[i].partiallyCancelled ||
                    legs[i].endsEarly)
                  _LegCancelBanner(leg: legs[i]),
                _LegNotes(notes: _visibleNotes(legs[i].disruptions)),
                Builder(
                  builder: (_) {
                    final prev = _prevTransitLeg(legs, i);
                    final readyAt = prev != null ? _liveArrivalOf(prev) : null;
                    final gap = prev != null
                        ? _gapMinutes(readyAt, _liveDepartureOf(legs[i]))
                        : null;
                    return KeyedSubtree(
                      key: _legAnchor(i),
                      child: _LegSection(
                        // NB no _refreshTick in the key: a pull-to-refresh must NOT
                        // remount the section (that wipes its shown data); it flows
                        // in as refreshTick and triggers an in-place silent re-fetch.
                        key: ValueKey('leg-$i-${legs[i].tripId}'),
                        refreshTick: _refreshTick,
                        leg: legs[i],
                        index: i,
                        nextTransitLeg: _nextTransitLeg(legs, i),
                        incomingGapMinutes: gap,
                        readyAt: readyAt,
                        transferStationName: prev?.destination.name,
                        samePlatformTransfer: journey.samePlatformTransferInto(
                          legs[i],
                        ),
                        earlierAlight: _earlierAlightInput(legs, i, prev),
                        // A fresh trip fetch carries live delays → recompute the
                        // transfer windows above so a shrunk gap shows immediately.
                        onTripUpdated: () {
                          if (mounted) setState(() {});
                        },
                        onReplaceLeg: _replaceLeg,
                      ),
                    );
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// Mirror a bookmark toggle to the signed-in DB account's "Meine Reisen".
  /// No-op when logged out, or when the journey lacks a recon context /
  /// location ids (then it stays a purely local bookmark).
  Future<void> _syncDbReise(
    WidgetRef ref,
    String key, {
    required bool saved,
  }) async {
    if (!ref.read(dbAuthProvider).isLoggedIn) return;
    final service = ref.read(dbAccountServiceProvider);
    final ids = ref.read(dbSavedReiseIdsProvider.notifier);
    try {
      if (saved) {
        // Already mirrored to the DB account? Then saving again would create a
        // second, identical trip — which is how the same journey ended up
        // listed several times in the Reisen tab (#15).
        if (ids.lookup(key) != null) return;
        final kontext = journey.refreshToken;
        final from = journey.origin?.locationId;
        final to = journey.destination?.locationId;
        final dep = journey.plannedDeparture ?? journey.departure;
        if (kontext == null ||
            !kontext.contains('¶') ||
            from == null ||
            to == null ||
            dep == null) {
          return; // not enough to create a DB trip — local bookmark only
        }
        final rkUuid = await service.saveReise(
          kontext: kontext,
          fromLocationId: from,
          toLocationId: to,
          departure: dep,
        );
        if (rkUuid != null) ids.put(key, rkUuid);
      } else {
        final rkUuid = ids.take(key);
        if (rkUuid != null) await service.deleteReise(rkUuid);
      }
      // Refresh the official list so the Reisen tab reflects the change.
      // Refresh the SOURCE: ticketIndicesProvider is derived from the overview,
      // so invalidating it re-read the same in-memory data and the tab never
      // changed. It's also the wrong list — saved trips are reiseIndizes, not
      // bought orders.
      await ref.read(reisenuebersichtProvider.notifier).refresh();
    } catch (_) {
      /* best-effort — the local bookmark already succeeded */
    }
  }

  /// Prominent "Kaufen" call to action. Opens the EXACT connection on bahn.de
  /// (the `vbid` deep link lands on the booking/checkout page), where the user
  /// completes the purchase on the official Deutsche-Bahn flow. After buying,
  /// the Profil tab picks the ticket up automatically on app resume.
  ///
  /// Hidden when this Reiseplan IS a bought ticket ([widget.ticketRef] set) —
  /// the user already has a ticket, the AppBar's "Ticket" icon top-right is
  /// what they actually want.
  Widget _buyButton(BuildContext context, WidgetRef ref) {
    if (widget.ticketRef != null) return const SizedBox.shrink();
    final price = journey.price?.amount;
    final label = price != null
        ? tr('Kaufen ab {price}', {'price': formatEuroCents(price)})
        : tr('Auf bahn.de kaufen');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          icon: const Icon(Icons.shopping_cart_outlined),
          label: Text(label),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          onPressed: () => _openOnBahn(context, ref),
        ),
      ),
    );
  }

  /// Open this connection on bahn.de. Prefers the official `vbid` deep link
  /// (opens the EXACT connection), and only falls back to a pre-filled search
  /// link if the journey carries no recon context.
  Future<void> _openOnBahn(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    String? url;
    try {
      url = await ref.read(vendoServiceProvider).shareJourney(journey);
    } catch (_) {
      /* fall back below */
    }
    url ??= _searchLink(ref);
    if (url == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Verbindung nicht verfügbar.'))),
      );
      return;
    }
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  /// Share like the official DB app: rich text (route, date, each train with
  /// platforms) ending in the `vbid` deep link to the EXACT connection. Falls
  /// back to a pre-filled search link if no recon context is available.
  Future<void> _shareJourney(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    String? link;
    try {
      link = await ref.read(vendoServiceProvider).shareJourney(journey);
    } catch (_) {
      /* fall back below */
    }
    link ??= _searchLink(ref);
    if (link == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Reise lässt sich nicht teilen.'))),
      );
      return;
    }
    final o = journey.origin?.name ?? '';
    final d = journey.destination?.name ?? '';
    await SharePlus.instance.share(
      ShareParams(
        text: journeyShareText(journey, link),
        subject: o.isNotEmpty && d.isNotEmpty ? '$o → $d' : tr('Bahn-Reise'),
      ),
    );
  }

  /// Share a short arrival ETA for whoever's picking you up: destination, live
  /// arrival time + platform + delay, and the live `vbid` link to follow the
  /// train. Falls back to the search link if no recon context exists.
  Future<void> _shareEta(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    String? link;
    try {
      link = await ref.read(vendoServiceProvider).shareJourney(journey);
    } catch (_) {
      /* fall back below */
    }
    link ??= _searchLink(ref);
    if (link == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Ankunft lässt sich nicht teilen.'))),
      );
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        // The refreshed per-leg runs we already hold → live arrival platform/time
        // (a Gleiswechsel/delay the search snapshot missed, #50).
        text: etaShareText(journey, link, live: _tripCache),
        subject: tr('Meine Ankunft — {station}', {
          'station': journey.destination?.name ?? tr('Ziel'),
        }),
      ),
    );
  }

  /// Pre-filled bahn.de fahrplan-suche link (origin/destination, date, BahnCard /
  /// Deutschland-Ticket) — used for "open/book" and as the share fallback.
  String? _searchLink(WidgetRef ref) {
    final o = journey.origin, d = journey.destination;
    final dep = journey.plannedDeparture ?? journey.departure;
    if (o == null || d == null || dep == null) return null;
    final s = ref.read(settingsProvider);
    return DbApiService.generateJourneyLink(
      fromName: o.name,
      toName: d.name,
      fromId: o.id,
      toId: d.id,
      departureIso: dep.toIso8601String(),
      bahnCard: s.bahnCard,
      deutschlandTicket: s.hasDeutschlandTicket,
    );
  }

  /// Build the ordered station list (split points) from the journey's legs and
  /// kick off a split-ticket analysis, then jump to the Split tab — so the user
  /// goes from "found a connection" to "is it cheaper split?" in one tap, no
  /// copy-pasting a bahn.de link.
  /// "Alternative Verbindungen": re-run a normal journey search for the same
  /// origin → destination around this connection's departure, then jump to the
  /// Suche tab where the results render. No login / no booked-trip needed — the
  /// account-bound `mob/reisen/{id}/alternativen` endpoint isn't required; a
  /// fresh Vendo search from the same stops IS the alternatives list.
  void _showAlternatives(BuildContext context, WidgetRef ref) {
    final from = journey.origin;
    final to = journey.destination;
    if (from == null || to == null || from.id.isEmpty || to.id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Keine Alternativen — Start/Ziel unbekannt.')),
        ),
      );
      return;
    }
    final n = ref.read(journeySearchProvider.notifier);
    n.setFrom(from);
    n.setTo(to);
    n.setDateTime(journey.plannedDeparture ?? journey.departure);
    n.setIsArrival(false);
    context.go('/search');
    n.search();
  }

  /// Reroute from the specific boarding stop that was missed, not from the
  /// journey's original origin. The same action therefore also works halfway
  /// through a journey after a missed connection.
  void _showMissedAlternatives(
    BuildContext context,
    WidgetRef ref,
    MissedConnectionRescue rescue,
  ) {
    // Declaring the train missed ends this itinerary — silence it before
    // leaving, or its reminders and live alerts keep arriving next to the
    // replacement the rider is about to pick (#58). The trip stays saved, so
    // the bell in its Reiseplan turns the alerts back on if it was a misfire.
    final key = SavedJourney(journey: journey, savedAtMs: 0).key;
    final library = ref.read(libraryProvider.notifier);
    if (ref.read(libraryProvider).hasJourney(key)) {
      library.setJourneyWatched(key, false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: Duration(seconds: 4),
          content: Text(tr('Benachrichtigungen für diese Reise aus.')),
        ),
      );
    }
    final n = ref.read(journeySearchProvider.notifier);
    n.setFrom(rescue.from);
    n.setTo(rescue.to);
    n.setDateTime(DateTime.now().add(const Duration(minutes: 1)));
    n.setIsArrival(false);
    context.go('/search');
    n.search();
  }

  /// Break this trip in two at [hub] (asked for if not given) and plan the two
  /// halves independently — see [StopoverPlanScreen].
  ///
  /// The appointment starts as this connection's own arrival: it is the time the
  /// rider already accepted by opening it, and the plan screen lets them push it
  /// later ("eigentlich muss ich erst um 09:48 da sein").
  Future<void> _openStopoverPlan(BuildContext context, {Station? hub}) async {
    final from = journey.origin;
    final to = journey.destination;
    final deadline = journey.arrival ?? journey.plannedArrival;
    if (from == null || to == null || deadline == null) {
      _snack(tr('Für diese Verbindung fehlen Start, Ziel oder Ankunft.'));
      return;
    }
    final chosen = hub ?? await _pickStopoverHub(context);
    if (chosen == null || !context.mounted) return;
    ref
        .read(stopoverPlanProvider.notifier)
        .start(
          StopoverPlanArgs(from: from, hub: chosen, to: to, deadline: deadline),
        );
    context.push('/stopover-plan');
  }

  /// Where the trip could be broken: the changes first (a hub you already stand
  /// in), then every intermediate stop — a direct train has no change but plenty
  /// of places to get off, wait, and take a later one.
  Future<Station?> _pickStopoverHub(BuildContext context) async {
    final origin = journey.origin;
    final destination = journey.destination;
    final candidates = <String, Station>{};
    void offer(Station s) {
      if (s.name.isEmpty || s.vendoLocationId.isEmpty) return;
      if (s.id == origin?.id || s.id == destination?.id) return;
      candidates.putIfAbsent(s.id.isNotEmpty ? s.id : s.name, () => s);
    }

    final transitLegs = journey.legs.where((l) => !l.isWalking).toList();
    // Changes first, in travel order.
    for (final leg in transitLegs.take(transitLegs.length - 1)) {
      offer(leg.destination);
    }
    final transferCount = candidates.length;
    for (final leg in transitLegs) {
      for (final stop in leg.stopovers) {
        // A stop the train drops, or won't let you off at, is not a hub.
        if (stop.cancelled || stop.noAlighting) continue;
        offer(stop.stop);
      }
    }

    if (candidates.isEmpty) {
      _snack(tr('Keine Zwischenhalte bekannt — Verbindung erst öffnen/laden.'));
      return null;
    }

    final list = candidates.values.toList();
    return showModalBottomSheet<Station>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                tr('Wo willst du Zeit verbringen?'),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                tr(
                  'Die Reise wird dort geteilt: hin so früh du willst, weiter genau so, dass du rechtzeitig ankommst.',
                ),
                style: TextStyle(fontSize: 12),
              ),
            ),
            for (final (i, station) in list.indexed)
              ListTile(
                leading: Icon(
                  i < transferCount
                      ? Icons.swap_calls
                      : Icons.pause_circle_outline,
                ),
                title: Text(station.name),
                subtitle: Text(
                  i < transferCount ? tr('Umstieg') : tr('Zwischenhalt'),
                ),
                onTap: () => Navigator.of(context).pop(station),
              ),
          ],
        ),
      ),
    );
  }

  void _openSplitTicket(BuildContext context, WidgetRef ref) {
    // Same candidate list the bulk comparison uses, so both price identically.
    // This screen additionally has the leg's full train run cached, which is
    // handed over — trimmed to the ridden section, never the whole run (#22).
    final stops = splitStopsFromJourney(
      journey,
      tripFor: (leg) => leg.tripId != null ? _tripCache[leg.tripId] : null,
    );

    if (stops.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Zu wenige Haltestellen für ein Split-Ticket.')),
        ),
      );
      return;
    }

    final dep = journey.plannedDeparture ?? journey.departure;
    final date = dep != null ? dep.toIso8601String().split('T').first : '';

    ref
        .read(splitTicketProvider.notifier)
        .analyze(
          stops: stops,
          date: date,
          directPrice: journey.price?.amount ?? 0,
          routeLabel:
              '${journey.origin?.name ?? ''} → ${journey.destination?.name ?? ''}',
          // Stable per-connection key so re-opening the same connection resumes
          // the running analysis instead of restarting it.
          jobKey:
              '${journey.origin?.id}-${journey.destination?.id}-'
              '${(journey.plannedDeparture ?? journey.departure)?.toIso8601String()}',
        );
    context.push('/split-ticket', extra: journey);
  }

  /// The smallest live transfer buffer across the connection's changes, in
  /// minutes (null when there's no change or no live data yet). Negative means a
  /// transfer is live-missed.
  int? _worstLiveTransfer() {
    final legs = journey.legs.where((l) => !l.isWalking).toList();
    return worstTransferGapMinutes([
      for (final l in legs) (arr: _liveArrivalOf(l), dep: _liveDepartureOf(l)),
    ]);
  }

  /// Connection reliability for the top card. Prefers LIVE truth over the
  /// search-time model: once a transfer is live-missed (or down to the wire),
  /// the model's "Anschluss X%" (computed at search from planned times) would
  /// contradict the "-4 min zum Umsteigen" row below it. So when live data says
  /// a change is at risk, show that instead of a stale percentage (#live).
  Widget _reliabilityRow(BuildContext context) {
    final worst = _worstLiveTransfer();
    if (worst != null && worst <= 2) {
      final theme = Theme.of(context);
      final missed = worst < 0;
      final color = missed ? theme.colorScheme.error : const Color(0xFFCC8800);
      return Row(
        children: [
          Icon(
            missed ? Icons.link_off : Icons.warning_amber_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              missed
                  ? tr('Anschluss laut Live-Daten nicht erreichbar')
                  : tr('Anschluss sehr knapp ({min} Min, live)', {
                      'min': worst <= 0 ? 0 : worst,
                    }),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    }
    return PredictionBadge(journey: journey, axis: Axis.horizontal);
  }

  /// What DB says about bikes on this connection (#68) — only for riders who
  /// put a bike in the search, and only when DB actually said something.
  ///
  /// The strictest rule of all trains on the connection: with a bike, one
  /// reservation-only leg decides the whole trip. The fare itself needs no
  /// note — vendo already prices the Fahrradkarte into the total as soon as
  /// the bike is in the party (Kiel→Berlin: 45,99 € → 54,98 €), and drops the
  /// price entirely for connections that can't take one.
  /// "Diese Verbindung verfolgen": the rider is on a tracked trip to the same
  /// destination and has picked this connection instead (a cancelled train, a
  /// missed transfer). One tap swaps the tracked trip — the legs already
  /// ridden stay, this connection replaces the rest — so the Live Update and
  /// the transfer alerts follow the trains actually taken from now on.
  Widget _followInstead(BuildContext context) {
    final activeKey = ref.watch(
      liveTripTrackerProvider.select((s) => s.activeKey),
    );
    if (activeKey == null) return const SizedBox.shrink();
    final lib = ref.watch(libraryProvider);
    final active = lib.journeys.where((j) => j.key == activeKey).firstOrNull;
    final mine = SavedJourney(journey: journey, savedAtMs: 0).key;
    if (active == null || active.key == mine) return const SizedBox.shrink();
    final dest = journey.destination;
    final activeDest = active.journey.destination;
    final sameDest =
        dest != null &&
        activeDest != null &&
        ((dest.id.isNotEmpty && dest.id == activeDest.id) ||
            dest.name == activeDest.name);
    if (!sameDest) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Card(
        color: theme.colorScheme.primaryContainer,
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: Icon(
            Icons.alt_route,
            color: theme.colorScheme.onPrimaryContainer,
          ),
          title: Text(tr('Diese Verbindung verfolgen')),
          subtitle: Text(
            tr(
              'Statt deiner bisherigen Reise. Live-Anzeige und Umstiegs-Hinweise folgen dann diesen Zügen.',
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            final merged = mergeAlternative(active.journey, journey);
            ref
                .read(libraryProvider.notifier)
                .replaceJourney(active.key, merged);
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(tr('Wird jetzt verfolgt'))));
          },
        ),
      ),
    );
  }

  Widget _bikeNotice(BuildContext context) {
    if (!ref.watch(settingsProvider).searchParty.hasBike) {
      return const SizedBox.shrink();
    }
    final text = journey.bike.detail;
    if (text == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final urgent = journey.bike.reservationRequired;
    final color = urgent
        ? AppColors.warning
        : theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(Icons.directions_bike, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: color,
                fontWeight: urgent ? FontWeight.w600 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "Bei dir: 4 von 6 Fahrten pünktlich" — how THIS route has actually gone
  /// for this rider (#63).
  ///
  /// Counted from their own completed trips, on device, and labelled as such:
  /// the issue asks for a clean separation between live data, our forecast, and
  /// observation, so this never sits inside the prediction badge and never gets
  /// phrased as a probability. Below three trips it says nothing at all — "1 von
  /// 1 pünktlich" is a claim about one Tuesday, not about a route.
  Widget _ownExperience(BuildContext context) {
    final route = TripMetrics.routeLabel(journey);
    final seen = ref.watch(travelStatsProvider).experienceOn(route);
    if (seen == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(
            Icons.history,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr('Bei dir: {n} von {total} Fahrten pünktlich', {
                'n': seen.onTime,
                'total': seen.trips,
              }),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summary(BuildContext context) {
    final theme = Theme.of(context);
    final t = journey.transfers;
    final dep = journey.plannedDeparture;
    final arr = journey.plannedArrival;
    final depDelay = journey.legs.firstOrNull?.departureDelay ?? 0;
    final arrDelay = journey.legs.lastOrNull?.arrivalDelay ?? 0;
    // One top block summarising the whole connection: ab→an times + price,
    // total duration · number of transfers, and the connection-wide
    // Anschluss/Pünktlichkeit. The per-train scores live inside each leg below.
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Read as one sentence (#74): the rows below came out as "Kiel Hbf
            // Pfeil Hamburg Hbf, ab, 10:04, plus 5, an, …" piece by piece.
            Semantics(
              container: true,
              label: journeyCardLabel(journey),
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Full route here (moved out of the AppBar, where it was clipped on
                  // a phone) — free to wrap onto a second line.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${journey.origin?.name ?? ''} → '
                          '${journey.destination?.name ?? ''}',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Big "ab 20:00 → an 23:45" headline, top-left, with the price right.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (dep != null) ...[
                        _summaryTime(
                          context,
                          trIn('kurz', 'ab'),
                          dep,
                          depDelay,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(
                            Icons.arrow_forward,
                            size: 18,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (arr != null)
                        _summaryTime(
                          context,
                          trIn('kurz', 'an'),
                          arr,
                          arrDelay,
                        ),
                      const Spacer(),
                      if (journey.price != null)
                        Text(
                          journey.price!.formatted,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.schedule,
                        size: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        journey.durationString,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        Icons.swap_calls,
                        size: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        t == 0
                            ? tr('Direkt')
                            : t == 1
                            ? tr('1 Umstieg')
                            : tr('{n} Umstiege', {'n': t}),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 10),
            _reliabilityRow(context),
            // Live "Reisefortschritt" folded into this main block (instead of a
            // separate card) — only while on board, else it collapses.
            TripProgressInline(journey: journey),
          ],
        ),
      ),
    );
  }

  /// "ab/an HH:MM" with a red "+N" when the leg endpoint is delayed.
  Widget _summaryTime(
    BuildContext context,
    String label,
    DateTime time,
    int delaySec,
  ) {
    final theme = Theme.of(context);
    final mins = delaySec ~/ 60;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          '$label ',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          time.hhmm,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        // Delay as a clear pill (white on red/amber) next to *this* time — so a
        // late arrival shows behind the arrival time, not a tiny grey "+15".
        if (mins > 0)
          Padding(
            padding: const EdgeInsets.only(left: 5),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: mins <= 5 ? Colors.orange.shade700 : Colors.red.shade700,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '+$mins',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Warning banner above a leg listing its disruption notes (HIM messages,
  /// realtime notes) — e.g. "Aufzug in Elmshorn außer Betrieb".
  /// Notes worth keeping in the (collapsed) leg-notes menu. Drops the wing-train
  /// split note — the loud red banner under the boarding stop says it better, so
  /// keeping the text too would just be the clutter we're trying to remove.
  List<String> _visibleNotes(List<String> notes) {
    final plain = ref.watch(settingsProvider).plainLanguage;
    return notes
        .where((n) => !n.toLowerCase().contains('zugteil'))
        .map((n) => plainNote(n, enabled: plain))
        .toList();
  }

  /// When this connection doesn't run, in DB's words (#20, point 8) — e.g.
  /// "nicht 22. Aug bis 4. Sep 2026".
  ///
  /// Neutral on purpose, and it says "diese Verbindung": the day you searched
  /// is always a day it runs, so this is for planning the *next* trip or
  /// re-booking, not a warning about this one. Toned as information, not as a
  /// disruption — it isn't one.
  Widget _serviceDays(BuildContext context) {
    final note = journey.serviceDaysNote;
    if (note == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.event_repeat,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              // "Verkehrstage" is DB's own label, and it stays grammatical for
              // both shapes the string takes: a bare "nicht 20. Jul bis 11.
              // Sep" and a period with exceptions ("16. Jul bis 30. Okt;
              // nicht 22. Aug bis 4. Sep").
              tr('Verkehrstage dieser Verbindung: {days}', {'days': note}),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Tone for an available transfer time: red ≤2 min (Anschluss gefährdet),
  /// amber ≤5, else null (normal). Returns (textColor, warningText).
  ///
  /// [samePlatform] is DB's `weiterfahrtAmGleichenBahnsteig` (#20, point 6):
  /// the next train leaves from the platform you're standing on. 3 minutes is
  /// then genuinely enough, so the amber "knapp" hint would be noise — but a
  /// train you cannot physically reach (≤2 min) stays red either way.
  (Color?, String?) _transferTone(
    BuildContext context,
    int? mins, {
    bool samePlatform = false,
  }) {
    if (mins == null) return (null, null);
    if (mins <= 2) {
      return (
        Theme.of(context).colorScheme.error,
        tr('Anschluss evtl. nicht erreichbar'),
      );
    }
    if (mins <= 5 && !samePlatform) return (const Color(0xFFCC8800), null);
    return (null, null);
  }

  /// The second line of a transfer tile: what the change actually involves.
  ///
  /// DB's own words where it has them (#20, point 6) — "gleicher Bahnsteig"
  /// when it says so, and the real walking time when the walk crosses between
  /// stations ("12 min Zeit, davon 7 min Fußweg"). It only sends those for
  /// inter-station walks; within one station there's nothing but the window
  /// itself, so the tile stays at the plain "mit Fußweg" it had.
  String _walkDetail(JourneyLeg leg) {
    final parts = <String>[
      if (leg.samePlatformTransfer)
        tr('gleicher Bahnsteig')
      else
        tr('mit Fußweg'),
      if (leg.walkingDuration != null)
        tr('{min} min Weg', {'min': leg.walkingDuration!.inMinutes}),
      if (leg.walkingDistance != null) '${leg.walkingDistance} m',
    ];
    return parts.join(' · ');
  }

  /// Minutes from [a] to [b], or null if either time is missing.
  int? _gapMinutes(DateTime? a, DateTime? b) =>
      (a != null && b != null) ? b.difference(a).inMinutes : null;

  /// Stopover in [trip] for [station] — match by id, fall back to name.
  Stopover? _stopFor(Trip trip, Station station) {
    if (station.id.isNotEmpty) {
      for (final so in trip.stopovers) {
        if (so.stop.id == station.id) return so;
      }
    }
    for (final so in trip.stopovers) {
      if (station.name.isNotEmpty && so.stop.name == station.name) return so;
    }
    return null;
  }

  /// Freshest arrival of [leg] at its destination: the live time from the
  /// background-refreshed trip when we have it, else the leg's search-time
  /// value. This is what lets a delay shrink a transfer window after the fact.
  DateTime? _liveArrivalOf(JourneyLeg leg) {
    final trip = leg.tripId != null ? _tripCache[leg.tripId] : null;
    final so = trip != null ? _stopFor(trip, leg.destination) : null;
    return so?.arrival ?? leg.arrival;
  }

  /// Freshest departure of [leg] from its origin.
  DateTime? _liveDepartureOf(JourneyLeg leg) {
    final trip = leg.tripId != null ? _tripCache[leg.tripId] : null;
    final so = trip != null ? _stopFor(trip, leg.origin) : null;
    return so?.departure ?? leg.departure;
  }

  /// Freshest arrival Gleis of [leg] at its destination — the live `ezGleis`
  /// from the refreshed run, not the platform the search happened to return.
  /// A Gleiswechsel announced after the search otherwise kept the old number
  /// on the transfer row and on the platform-to-platform map (#50).
  String? _livePlatformAtArrival(JourneyLeg leg) {
    final trip = leg.tripId != null ? _tripCache[leg.tripId] : null;
    final so = trip != null ? _stopFor(trip, leg.destination) : null;
    return so?.platform ?? leg.arrivalPlatform;
  }

  /// Freshest departure Gleis of [leg] at its origin — see above.
  ///
  /// For a bus in Schleswig-Holstein the regional backend gets the last word:
  /// it is the only source that knows a bay has been closed and the departure
  /// moved (Kiel Hbf B1 → B2), while DB and DELFI both still say B1. Everywhere
  /// else, and for every train, this reads exactly as before.
  String? _livePlatformAtDeparture(JourneyLeg leg) {
    final moved = _movedBay(leg);
    if (moved != null) return moved.live;
    final trip = leg.tripId != null ? _tripCache[leg.tripId] : null;
    final so = trip != null ? _stopFor(trip, leg.origin) : null;
    return so?.platform ?? leg.departurePlatform;
  }

  /// The bay this bus has been moved to, if any. Watched (not read) so the row
  /// and the map redraw the moment the answer lands.
  PlatformCorrection? _movedBay(JourneyLeg leg) {
    final query = BayQuery.forLeg(leg);
    if (query == null || !query.worthAsking) return null;
    return ref.watch(bayCorrectionProvider(query)).asData?.value;
  }

  /// "(statt 6)" for DB's own platform change, "(VBB statt 6 — DB sagt 6)" when
  /// a regional authority is the one contradicting DB.
  ///
  /// The rider gets told which backend says what rather than a single value
  /// swapped underneath them: the two disagree because DB has not been told, and
  /// a bay you can check against the sign beats a number with no provenance.
  String _insteadOf(String previous, PlatformCorrection? moved) {
    if (moved == null) {
      return ' (${tr('statt {previous}', {'previous': previous})})';
    }
    // Both agreed on what was planned, they only disagree on today — naming
    // DB's value again would just repeat the number already on the line.
    if (moved.planned == previous) {
      return ' (${tr('{source} statt {previous}', {'source': moved.source, 'previous': previous})})';
    }
    return ' (${tr('{source} statt {previous} — DB sagt {planned}', {'source': moved.source, 'previous': previous, 'planned': moved.planned})})';
  }

  /// What the thing you stand on is called here: a bus/tram has a Steig, a
  /// train a Gleis. Same field in the data, different word on the sign — and at
  /// a bus station "Gleis B1" reads like a mistake.
  String _platformWord(JourneyLeg? a, JourneyLeg? b) {
    bool bus(JourneyLeg? l) =>
        RegionalTransitService.coversProduct(l?.line?.product);
    return (bus(a) || bus(b)) ? tr('Steig') : tr('Gleis');
  }

  /// The planned Gleis this leg leaves from, when it differs from the live one
  /// — i.e. there was a Gleiswechsel and we can name what it used to be.
  String? _changedFromPlatform(JourneyLeg leg, String? live) {
    final planned =
        _movedBay(leg)?.planned ??
        leg.plannedDeparturePlatform ??
        leg.departurePlatform;
    if (live == null || planned == null || planned == live) return null;
    return planned;
  }

  /// A FUSSWEG leg between two trains. The headline number is the *time you
  /// have* to change (arrival → next departure), NOT how long the walk takes;
  /// the walk itself is shown as the secondary detail.
  Widget _walkLeg(
    BuildContext context,
    WidgetRef ref,
    JourneyLeg leg,
    JourneyLeg? prev,
    JourneyLeg? next,
  ) {
    // Available transfer time: from the train's arrival to the next departure.
    // Use the freshest (live) times so a delay shrinks the window; strike the
    // scheduled value when it no longer holds. The leg's own
    // `verfuegbareZeit` says the same thing, but only for the planned times —
    // it can't know about today's delay, so it stays out of the headline.
    final liveArr = prev != null ? _liveArrivalOf(prev) : leg.departure;
    final liveDep = next != null ? _liveDepartureOf(next) : leg.arrival;
    final planArr = prev != null
        ? (prev.plannedArrival ?? prev.arrival)
        : (leg.plannedDeparture ?? leg.departure);
    final planDep = next != null
        ? (next.plannedDeparture ?? next.departure)
        : (leg.plannedArrival ?? leg.arrival);

    final liveGap = _gapMinutes(liveArr, liveDep);
    final planGap = _gapMinutes(planArr, planDep);
    final shown = liveGap ?? planGap;
    final changed = liveGap != null && planGap != null && liveGap != planGap;
    final (color, warn) = _transferTone(
      context,
      shown,
      samePlatform: leg.samePlatformTransfer,
    );

    final head = shown != null
        ? tr('{min} min zum Umsteigen', {'min': shown})
        : tr('Umstieg');
    // Which Gleis you arrive on and which one you leave from — live, and
    // saying so when it changed. Vendo models nearly every transfer as this
    // FUSSWEG leg, so without it the Gleiswechsel at a change was nowhere on
    // the Reiseplan (#50).
    final arrG = prev != null ? _livePlatformAtArrival(prev) : null;
    final depG = next != null ? _livePlatformAtDeparture(next) : null;
    final wasG = next != null ? _changedFromPlatform(next, depG) : null;
    final word = _platformWord(prev, next);
    // Who says so, and why. Naming the source is the point when two backends
    // disagree: "B2 (NAH.SH statt B1, DB sagt B1)" is checkable, a silently
    // swapped bay is not — and the note is the operator's own reason.
    final movedBay = next != null ? _movedBay(next) : null;
    final gleise = (arrG != null || depG != null)
        ? '$word ${arrG ?? '?'} → $word ${depG ?? '?'}'
              '${wasG != null ? _insteadOf(wasG, movedBay) : ''}'
        : null;
    final detail = [?gleise, ?movedBay?.note, _walkDetail(leg)].join(' · ');
    // Vendo models nearly every transfer as this walking leg, so the step-free
    // check has to sit here too, not just on the direct-transfer path (#73).
    final lift = _stepFreeWarning(
      ref,
      leg.origin.name,
      [arrG, depG],
      gap: shown,
      samePlatform: leg.samePlatformTransfer,
    );
    final warnText = [?warn, ?lift?.text].join(' · ');

    final way = leg.samePlatformTransfer
        ? null
        : _transferWay(ref, leg.origin.name, arrG, depG, prev);
    return _transferTile(
      context,
      way: way,
      icon: leg.samePlatformTransfer ? Icons.swap_horiz : Icons.directions_walk,
      head: head,
      strikeBefore: changed ? '$planGap min' : null,
      headColor: color,
      detail: detail,
      warn: warnText.isEmpty ? null : warnText,
      actions: _liftActions(context, ref, leg.origin, lift),
      trailing: _stopoverButton(context, leg.origin),
      onTap: leg.origin.name.isEmpty
          ? null
          : () => _openTransferMap(
              context,
              ref,
              leg.origin,
              // Live Gleise (#50) — see [_livePlatformAtArrival].
              prev != null ? _livePlatformAtArrival(prev) : null,
              next != null ? _livePlatformAtDeparture(next) : null,
              // Einstieg (primary) = the departing/next train; Ausstieg
              // (secondary) = the arriving/prev train — each drawn to scale.
              // SCHEDULED times throughout: the Wagenreihung is keyed by
              // service date, and a live time that has slipped past midnight
              // asks for the next day's run (#32).
              depRef: (next?.line?.fahrtNr.isNotEmpty ?? false)
                  ? (
                      category: next!.line?.productName ?? '',
                      trainNumber: next.line!.fahrtNr,
                      time: next.plannedDeparture ?? next.departure,
                    )
                  : null,
              arrRef: (prev?.line?.fahrtNr.isNotEmpty ?? false)
                  ? (
                      category: prev!.line?.productName ?? '',
                      trainNumber: prev.line!.fahrtNr,
                      time: prev.plannedArrival ?? prev.arrival,
                    )
                  : null,
              // ORIGIN refs → each train's real composition, fetched at its
              // origin departure (a stop the sequence endpoint always serves).
              depFallbackRef: (next?.line?.fahrtNr.isNotEmpty ?? false)
                  ? (
                      category: next!.line?.productName ?? '',
                      trainNumber: next.line!.fahrtNr,
                      originEva: next.origin.id,
                      departureTime: next.plannedDeparture ?? next.departure,
                    )
                  : null,
              arrFallbackRef: (prev?.line?.fahrtNr.isNotEmpty ?? false)
                  ? (
                      category: prev!.line?.productName ?? '',
                      trainNumber: prev.line!.fahrtNr,
                      originEva: prev.origin.id,
                      departureTime: prev.plannedDeparture ?? prev.departure,
                    )
                  : null,
              product: next?.line?.product, // Einstieg (primary)
              secondaryProduct: prev?.line?.product, // Ausstieg (secondary)
              primaryTypes: {
                ...primaryPoiTypesForProduct(prev?.line?.product),
                ...primaryPoiTypesForProduct(next?.line?.product),
              },
            ),
    );
  }

  /// Open the platform-to-platform map straight away (no intermediate screen):
  /// Einstieg Gleis green, Ausstieg Gleis red, both with their section bands.
  void _openTransferMap(
    BuildContext context,
    WidgetRef ref,
    Station station,
    String? arrGleis,
    String? depGleis, {
    ({String category, String trainNumber, DateTime? time})? depRef,
    ({String category, String trainNumber, DateTime? time})? arrRef,
    ({
      String category,
      String trainNumber,
      String originEva,
      DateTime? departureTime,
    })?
    depFallbackRef,
    ({
      String category,
      String trainNumber,
      String originEva,
      DateTime? departureTime,
    })?
    arrFallbackRef,
    String? product,
    String? secondaryProduct,
    Set<String>? primaryTypes,
  }) {
    final note = (arrGleis != null && depGleis != null)
        ? tr('Ausstieg Gleis {arr} · Einstieg Gleis {dep}', {
            'arr': arrGleis,
            'dep': depGleis,
          })
        : depGleis != null
        ? tr('Einstieg Gleis {platform}', {'platform': depGleis})
        : arrGleis != null
        ? tr('Ausstieg Gleis {platform}', {'platform': arrGleis})
        : tr('Umstieg in {station}', {'station': station.name});
    ref
        .read(dedicatedStationMapProvider.notifier)
        .loadForStation(
          station,
          highlightGleis: depGleis, // Einstieg — primary, green
          role: GleisRole.board,
          secondaryGleis: arrGleis, // Ausstieg — secondary, red
          secondaryRole: GleisRole.alight,
          coachRef: depRef, // departing train
          secondaryCoachRef: arrRef, // arriving train
          // ORIGIN refs → real per-car compositions for the Einstieg (primary)
          // and Ausstieg (secondary) trains, fetched at each train's origin so
          // they draw to scale even where this stop's Wagenreihung 404s.
          fallbackRef: depFallbackRef, // departing train (Einstieg)
          secondaryFallbackRef: arrFallbackRef, // arriving train (Ausstieg)
          // Products → a realistically-sized generic body where a train has no
          // per-stop Wagenreihung (best-effort, vs a too-long bare line).
          product: product,
          secondaryProduct: secondaryProduct,
          transferNote: note,
          primaryTypes: primaryTypes,
        );
    context.push('/station-map');
  }

  Widget _transfer(
    BuildContext context,
    WidgetRef ref,
    JourneyLeg prev,
    JourneyLeg next,
  ) {
    if (prev.isWalking || next.isWalking) return const SizedBox(height: 8);
    // Time you actually have to change trains (arrival → next departure), from
    // the freshest live data. When a delay has eaten into the scheduled gap we
    // strike the old number and show what's really left.
    final liveGap = _gapMinutes(_liveArrivalOf(prev), _liveDepartureOf(next));
    final planGap = _gapMinutes(
      prev.plannedArrival ?? prev.arrival,
      next.plannedDeparture ?? next.departure,
    );
    final shown = liveGap ?? planGap;
    final changed = liveGap != null && planGap != null && liveGap != planGap;

    // Live Gleise (#50): a Gleiswechsel announced after the search must show
    // here and on the map this row opens, not the number the search returned.
    final arrGleis = _livePlatformAtArrival(prev);
    final depGleis = _livePlatformAtDeparture(next);
    final wasGleis = _changedFromPlatform(next, depGleis);
    final station = prev.destination;
    // Vendo models every transfer as a FUSSWEG leg, so this path is for the
    // other sources; the flag rides on the arriving side there.
    final samePlatform = next.samePlatformTransfer;
    final (color, warn) = _transferTone(
      context,
      shown,
      samePlatform: samePlatform,
    );

    // "Gleis 4 → Gleis 5" reads like a hike; DB knows 4 and 5 are two sides of
    // one island platform and says so.
    final word = _platformWord(prev, next);
    final movedInfo = _movedBay(next);
    final gleisText = (arrGleis != null || depGleis != null)
        ? '$word ${arrGleis ?? '?'} → $word ${depGleis ?? '?'}'
              '${wasGleis != null ? _insteadOf(wasGleis, movedInfo) : ''}'
              '${movedInfo?.note != null ? ' · ${movedInfo!.note}' : ''}'
              '${samePlatform ? ' · ${tr('gleicher Bahnsteig')}' : ''}'
        : (samePlatform ? tr('gleicher Bahnsteig') : null);

    // A lift that is out at exactly this transfer (#73) — only asked for by the
    // profiles that depend on one, and only ever additive: no data, no warning.
    final lift = _stepFreeWarning(
      ref,
      station.name,
      [arrGleis, depGleis],
      gap: shown,
      samePlatform: samePlatform,
    );
    final warnText = [?warn, ?lift?.text].join(' · ');

    final way = samePlatform
        ? null
        : _transferWay(ref, station.name, arrGleis, depGleis, prev);
    return _transferTile(
      context,
      way: way,
      icon: samePlatform ? Icons.swap_horiz : Icons.swap_calls,
      head: shown != null
          ? tr('{min} min zum Umsteigen in {station}', {
              'min': shown,
              'station': station.name,
            })
          : tr('Umstieg in {station}', {'station': station.name}),
      strikeBefore: changed ? '$planGap min' : null,
      headColor: color,
      detail: gleisText,
      warn: warnText.isEmpty ? null : warnText,
      actions: _liftActions(context, ref, station, lift),
      trailing: _stopoverButton(context, station),
      onTap: station.name.isEmpty
          ? null
          : () => _openTransferMap(
              context,
              ref,
              station,
              arrGleis,
              depGleis,
              // ORIGIN refs → real per-car compositions for both trains,
              // fetched at each train's origin so the Ausstieg train draws to
              // scale even where this transfer stop's Wagenreihung 404s.
              // Scheduled times: keyed by service date (#32).
              depFallbackRef: (next.line?.fahrtNr.isNotEmpty ?? false)
                  ? (
                      category: next.line?.productName ?? '',
                      trainNumber: next.line!.fahrtNr,
                      originEva: next.origin.id,
                      departureTime: next.plannedDeparture ?? next.departure,
                    )
                  : null,
              arrFallbackRef: (prev.line?.fahrtNr.isNotEmpty ?? false)
                  ? (
                      category: prev.line?.productName ?? '',
                      trainNumber: prev.line!.fahrtNr,
                      originEva: prev.origin.id,
                      departureTime: prev.plannedDeparture ?? prev.departure,
                    )
                  : null,
              product: next.line?.product, // Einstieg (primary)
              secondaryProduct: prev.line?.product, // Ausstieg (secondary)
              primaryTypes: {
                ...primaryPoiTypesForProduct(prev.line?.product),
                ...primaryPoiTypesForProduct(next.line?.product),
              },
            ),
    );
  }

  /// The way from [arrG] to [depG] at [stationName] as short steps
  /// ("Auf dem Bahnsteig nach vorne zur Treppe, runter auf Ebene −2 …"), or
  /// null while loading / when the change is simple. Only when the Gleise
  /// are known — a guess would send the rider the wrong way.
  List<String>? _transferWay(
    WidgetRef ref,
    String stationName,
    String? arrG,
    String? depG,
    JourneyLeg? arriving,
  ) {
    if (stationName.isEmpty || arrG == null || depG == null) return null;
    if (arrG == depG) return null;
    final profile = ref.watch(settingsProvider).transferProfile;
    return ref
        .watch(
          transferWayProvider((
            station: stationName,
            fromGleis: arrG,
            toGleis: depG,
            bearing: arriving == null ? null : _arrivalBearing(arriving),
            stepFree: dependsOnLift(profile),
          )),
        )
        .asData
        ?.value;
  }

  /// Which way [leg] travels into its destination (degrees), from the stop
  /// before it. Null when the stops carry no coordinates. Rounded to 10° so
  /// a provider key does not change with every refresh.
  double? _arrivalBearing(JourneyLeg leg) {
    final stops = leg.stopovers;
    final i = stops.lastIndexWhere((s) => s.stop.id == leg.destination.id);
    final end = i >= 0 ? stops[i].stop : leg.destination;
    Station? before;
    for (var k = (i >= 0 ? i : stops.length) - 1; k >= 0; k--) {
      if (stops[k].stop.hasLocation) {
        before = stops[k].stop;
        break;
      }
    }
    if (before == null || !end.hasLocation) return null;
    final b = const Distance().bearing(
      LatLng(before.latitude!, before.longitude!),
      LatLng(end.latitude!, end.longitude!),
    );
    return ((b / 10).round() * 10).toDouble();
  }

  /// Shared tappable transfer/walk row.
  /// "Aufzug zu Gleis 7 außer Betrieb" for a transfer, or null (#73).
  ///
  /// Only asked for by the profiles that actually depend on a lift — Barrierearm,
  /// Mit Kind, Mit Fahrrad. For everyone else a broken lift is noise, and the
  /// station map behind it is a network request not worth making.
  ///
  /// Additive by design: while the map loads, and whenever bahnhof.de has no
  /// facility data, this is null and the transfer reads exactly as before. It
  /// never *removes* a warning the timetable already earned.
  ///
  /// [risky]: with the lift out, [gap] is below what this profile needs
  /// ([liftOutageTransferMinutes]) — the row then offers a search with more
  /// transfer time.
  ({String text, bool risky, int needMinutes})? _stepFreeWarning(
    WidgetRef ref,
    String stationName,
    List<String?> gleise, {
    int? gap,
    bool samePlatform = false,
  }) {
    final profile = ref.watch(settingsProvider).transferProfile;
    if (!dependsOnLift(profile) || stationName.isEmpty) return null;

    final broken =
        ref
            .watch(
              stepFreeTransferProvider((
                station: stationName,
                gleise: gleise.whereType<String>().join(','),
              )),
            )
            .asData
            ?.value ??
        const <StationFacility>[];
    if (broken.isEmpty) return null;

    final f = broken.first;
    final where = f.gleise.isEmpty
        ? ''
        : ' ${tr('zu Gleis {platform}', {'platform': f.gleise.join('/')})}';
    final more = broken.length > 1 ? ' (+${broken.length - 1})' : '';
    final need = liftOutageTransferMinutes(profile);
    final risky = liftOutageRisky(
      gapMinutes: gap,
      profile: profile,
      samePlatform: samePlatform,
    );
    return (
      text:
          '${tr('{facility} außer Betrieb', {'facility': '${f.germanKind}$where'})}$more — '
          '${tr('barrierefreier Umstieg hier unsicher')}'
          '${risky ? ', ${LiftOutageText.risky(need)}' : ''}',
      risky: risky,
      needMinutes: need,
    );
  }

  /// The two ways out of a transfer with a broken lift (#73): a search with
  /// more slack per change (only when the gap is too short for the detour),
  /// and a search that avoids changing at [station].
  List<Widget>? _liftActions(
    BuildContext context,
    WidgetRef ref,
    Station station,
    ({String text, bool risky, int needMinutes})? lift,
  ) {
    if (lift == null) return null;
    final from = journey.origin;
    final to = journey.destination;
    if (from == null || to == null || from.id.isEmpty || to.id.isEmpty) {
      return null;
    }
    void go({int? minTransfer, Station? avoid}) {
      final n = ref.read(journeySearchProvider.notifier);
      context.go('/search');
      n.researchForLiftOutage(
        from: from,
        to: to,
        at: journey.plannedDeparture ?? journey.departure,
        minTransferMinutes: minTransfer,
        avoidTransferAt: avoid,
      );
    }

    return [
      if (lift.risky)
        TextButton.icon(
          onPressed: () => go(minTransfer: lift.needMinutes),
          icon: const Icon(Icons.more_time, size: 16),
          label: Text(LiftOutageText.moreTime),
        ),
      if (station.name.isNotEmpty)
        TextButton.icon(
          onPressed: () => go(avoid: station),
          icon: const Icon(Icons.alt_route, size: 16),
          label: Text(LiftOutageText.otherStation),
        ),
    ];
  }

  Widget _transferTile(
    BuildContext context, {
    required IconData icon,
    required String head,
    String? strikeBefore,
    Color? headColor,
    String? detail,
    String? warn,
    VoidCallback? onTap,
    Widget? trailing,
    List<String>? way,
    List<Widget>? actions,
  }) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: headColor ?? theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        if (strikeBefore != null) ...[
                          Text(
                            strikeBefore,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              decoration: TextDecoration.lineThrough,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            head,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: headColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (detail != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          detail,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (way != null && way.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var k = 0; k < way.length; k++)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 18,
                                      child: Text(
                                        '${k + 1}.',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        way[k],
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (warn != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 14,
                              color: theme.colorScheme.error,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                warn,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (actions != null && actions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 0,
                          children: actions,
                        ),
                      ),
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.map_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
              ],
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }

  /// "Hier Aufenthalt einplanen" on a change: the hub is already named on this
  /// row, so the plan is one tap away instead of a station picked out of a list.
  Widget _stopoverButton(BuildContext context, Station station) {
    return IconButton(
      icon: const Icon(Icons.free_breakfast_outlined, size: 18),
      tooltip: tr('Hier Aufenthalt einplanen — früher fahren, Zeit dazwischen'),
      // No compact density: the glyph stays small, the touch target is the
      // full 48 dp (#74).
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onPressed: station.name.isEmpty
          ? null
          : () => _openStopoverPlan(context, hub: station),
    );
  }
}

/// One leg = one train, shown with its full detail (fetched on demand).
class _LegSection extends ConsumerStatefulWidget {
  final JourneyLeg leg;

  /// This leg's position in the journey — passed back to [onReplaceLeg] when
  /// the user swaps in a different departure.
  final int index;

  /// Fired after a fresh trip lands (carries live delays) so the parent can
  /// recompute the transfer windows shown above/below this leg.
  final VoidCallback? onTripUpdated;

  /// Swap this leg for the [newLeg] picked from "Weitere Abfahrten". Null on
  /// the last/only leg combos where replacing makes no sense → button hides
  /// the replace action.
  final void Function(int index, JourneyLeg newLeg)? onReplaceLeg;

  /// The next transit leg after this one (skipping walks), if any — used to
  /// score this leg's Anschluss (probability of catching the following train).
  final JourneyLeg? nextTransitLeg;

  /// Live minutes available for the transfer INTO this train (null = first leg
  /// / unknown), when you'll realistically be ready, and the change station —
  /// drive the at-risk "next reachable train" offer in the leg switcher.
  final int? incomingGapMinutes;
  final DateTime? readyAt;
  final String? transferStationName;

  /// DB says that transfer stays on one platform — the profile then has no
  /// walk to price (#20, point 6).
  final bool samePlatformTransfer;

  /// Everything the "get off earlier and go another way" rescue needs (#26).
  final EarlierAlightInput? earlierAlight;

  /// Bumped by the parent's pull-to-refresh. A change means "re-fetch your
  /// live data silently" — the section keeps showing what it has until the new
  /// data lands, so a refresh never blanks the timeline.
  final int refreshTick;

  const _LegSection({
    super.key,
    required this.leg,
    required this.index,
    this.refreshTick = 0,
    this.onTripUpdated,
    this.onReplaceLeg,
    this.nextTransitLeg,
    this.incomingGapMinutes,
    this.readyAt,
    this.transferStationName,
    this.samePlatformTransfer = false,
    this.earlierAlight,
  });

  @override
  ConsumerState<_LegSection> createState() => _LegSectionState();
}

class _LegSectionState extends ConsumerState<_LegSection>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  Trip? _trip;
  CoachSequence? _coach;
  bool _loading = true;

  /// Why the last getTrip failed. Kept so the fallback can say *something*
  /// happened and offer a retry, instead of silently degrading (#14).
  Object? _tripError;

  /// Lets the whole-block swipe hand its fling to the switcher's step logic,
  /// so grabbing the Fahrtblock anywhere cycles departures the same way the
  /// little switcher bar does.
  final _switcherKey = GlobalKey<LegAlternativeSwitcherState>();

  /// One-shot timer that re-fetches this leg's live data shortly before the
  /// train's next stop, then re-arms itself. Stop-aligned beats constant polling:
  /// the data only changes around stops, so that's when we refresh.
  Timer? _refreshTimer;

  // Keep the leg alive when scrolled off-screen → no dispose, no re-fetch,
  // no UI rebuild when scrolling back to it.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Coming back to the foreground → refresh now and re-arm.
      final id = widget.leg.tripId;
      if (id != null && mounted) _fetchFresh(id, silent: true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _refreshTimer?.cancel(); // never fetch while backgrounded
    }
  }

  /// Schedule the next silent re-fetch ~60 s before the train's next stop event,
  /// clamped to [30 s, 10 min]. Re-armed after every fetch (success or failure,
  /// using the freshest trip we hold). No future stop ⇒ the run is over ⇒ stop.
  void _scheduleNextRefresh(Trip trip) {
    _refreshTimer?.cancel();
    final id = widget.leg.tripId;
    if (id == null) return;
    final now = DateTime.now();
    DateTime? nextEvent;
    for (final so in trip.stopovers) {
      final t =
          so.departure ??
          so.plannedDeparture ??
          so.arrival ??
          so.plannedArrival;
      if (t != null && t.isAfter(now)) {
        nextEvent = t;
        break;
      }
    }
    if (nextEvent == null) return;
    var delay = nextEvent.difference(now) - const Duration(seconds: 60);
    if (delay < const Duration(seconds: 30)) {
      delay = const Duration(seconds: 30);
    }
    if (delay > const Duration(minutes: 10)) {
      delay = const Duration(minutes: 10);
    }
    _refreshTimer = Timer(delay, () {
      if (mounted) _fetchFresh(id, silent: true);
    });
  }

  @override
  void didUpdateWidget(_LegSection old) {
    super.didUpdateWidget(old);
    // The leg was swapped for a different departure → reload its train detail.
    if (widget.leg.tripId != old.leg.tripId) {
      setState(() {
        _trip = null;
        _coach = null;
        _loading = true;
      });
      _load();
      return;
    }
    // Pull-to-refresh: re-fetch in the background, keeping what's shown. `silent`
    // is what makes it non-destructive — the current trip stays visible, a
    // failed fetch leaves it untouched (no blank timeline in a Funkloch).
    if (widget.refreshTick != old.refreshTick) {
      final id = widget.leg.tripId;
      if (id != null) _fetchFresh(id, silent: true);
    }
  }

  Future<void> _load() async {
    final id = widget.leg.tripId;
    if (id == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    // Serve cached data instantly, then refresh silently in the background.
    final cached = _tripCache[id];
    if (cached != null) {
      _trip = cached;
      _coach = _coachCache[id];
      _loading = false;
    }
    await _fetchFresh(id, silent: cached != null);
  }

  Future<void> _fetchFresh(String id, {required bool silent}) async {
    final leg = widget.leg;
    // Fire trip and coach sequence in parallel — they were sequential, ~doubling
    // the wait before the live location renders. Each side handles its own
    // failure so one slow call doesn't block the other.
    final tripFuture = ref.read(hafasServiceProvider).getTrip(id);
    final coachFuture = ref
        .read(coachSequenceServiceProvider)
        .getCoachSequenceForDeparture(
          category: leg.line?.productName ?? '',
          trainNumber: leg.line?.fahrtNr ?? '',
          stationEva: leg.origin.id,
          // Scheduled, not live: the endpoint keys on the service DATE, which
          // is derived from this DateTime — a delay past midnight would ask for
          // tomorrow's run and 404 (#32).
          departureTime: leg.plannedDeparture ?? leg.departure,
        )
        .catchError((_) => null);
    try {
      var trip = await tripFuture;
      // The `fahrt` API drops the line label ("RE7"); the journey leg still has
      // it, so carry it in → header shows "RE 7 (11281)", not the bare number.
      final label = leg.line?.name.trim() ?? '';
      if (label.isNotEmpty) {
        trip = trip.copyWith(line: trip.line.withName(label));
      }
      _tripCache[id] = trip;
      if (mounted) {
        setState(() {
          _trip = trip;
          _tripError = null;
        });
      }
      // Post-await (never during build) → safe to nudge the parent to recompute
      // transfer windows from the live arrival/departure this fetch just added.
      widget.onTripUpdated?.call();
    } catch (e) {
      // Log it: swallowing this silently is what made the rate-limit cause of
      // the fallback card invisible for so long.
      AppLog.log(
        'getTrip failed for ${AppLog.pii(id, 'Fahrt')}: $e',
        tag: 'trip-detail',
      );
      if (mounted) setState(() => _tripError = e);
    }
    try {
      final cs = await coachFuture;
      if (cs != null) {
        _coachCache[id] = cs;
        if (mounted) setState(() => _coach = cs);
      }
    } catch (_) {
      /* optional */
    }
    if (mounted && !silent) setState(() => _loading = false);
    // Re-arm the stop-aligned refresh from the freshest trip we hold.
    if (mounted && _trip != null) _scheduleNextRefresh(_trip!);
  }

  void _openStopMap(Stopover stop) {
    if (stop.stop.name.isEmpty) return;
    final leg = widget.leg;
    // Which pole of a bus stop the rider needs is often not printed anywhere,
    // and then the ride itself answers it: the line, where this ride is headed,
    // and the next stop on the run (the direction of travel — buses stop on the
    // right). See `pickPole` (#55).
    final stops = _trip?.stopovers ?? const <Stopover>[];
    final here = stops.indexWhere(
      (s) =>
          (s.stop.id.isNotEmpty && s.stop.id == stop.stop.id) ||
          s.stop.name == stop.stop.name,
    );
    final next = (here >= 0 && here + 1 < stops.length)
        ? stops[here + 1]
        : null;
    final nextLat = next?.stop.latitude, nextLon = next?.stop.longitude;

    // On a wing train, when this is the stop you board at, narrow the map's
    // section highlight to the portion bound for YOUR destination (e.g. just
    // "I"), not the whole train's range — and label it on the map banner.
    ({String start, String end})? sectionOverride;
    String? transferNote;
    final coach = _coach;
    final isLegBoarding =
        (stop.stop.id.isNotEmpty && stop.stop.id == leg.origin.id) ||
        (stop.stop.name.isNotEmpty && stop.stop.name == leg.origin.name);
    // Where the RIDER gets off this leg — not the train's terminus. On an
    // intermediate boarding/alighting stop (Büchen for an ICE that starts in
    // Hamburg) the stopover's own isOrigin/isTerminus are both false, so the
    // Gleis came out role-less (grey, no green/red). The leg endpoints are the
    // truth for who boards/alights here. (#50-Karte)
    final isLegAlighting =
        (stop.stop.id.isNotEmpty && stop.stop.id == leg.destination.id) ||
        (stop.stop.name.isNotEmpty && stop.stop.name == leg.destination.name);
    final gleisRole = isLegBoarding
        ? GleisRole.board
        : isLegAlighting
        ? GleisRole.alight
        : GleisRole.none;
    if (coach != null && coach.splits && isLegBoarding) {
      final portion = coach.portionTo(leg.destination.name);
      final range = portion?.sectorRange;
      if (range != null) {
        sectionOverride = range;
        final sec = range.start == range.end
            ? tr('Abschnitt {sector}', {'sector': range.start})
            : tr('Abschnitt {sector}', {
                'sector': '${range.start}–${range.end}',
              });
        transferNote = tr('Zugteil Richtung {station} · {sector}', {
          'station': leg.destination.name,
          'sector': sec,
        });
      }
    }

    ref
        .read(dedicatedStationMapProvider.notifier)
        .loadForStation(
          stop.stop,
          highlightGleis: stop.platform,
          lineName: leg.line?.name.trim(),
          // Where this ride goes — the run's direction where we have it (a bus
          // headsign names the terminus, not the rider's exit), else the leg's
          // own destination.
          towardsName: (_trip?.direction.trim().isNotEmpty ?? false)
              ? _trip!.direction.trim()
              : leg.destination.name,
          nextStopAt: (nextLat != null && nextLon != null)
              ? LatLng(nextLat, nextLon)
              : null,
          role: gleisRole,
          sectionOverride: sectionOverride,
          // The Wagenreihung is for this leg's boarding stop, so only hand it to
          // the map there — drawing it on a later stop's platform would be wrong.
          // Draw the train on EVERY stop's platform (not just boarding): the
          // map fetches this train's Wagenreihung for this stop itself.
          coachRef: (leg.line?.fahrtNr != null && leg.line!.fahrtNr.isNotEmpty)
              ? (
                  category: leg.line?.productName ?? '',
                  trainNumber: leg.line!.fahrtNr,
                  // Scheduled — keyed by service date, see #32.
                  time: stop.sequenceTime,
                )
              : null,
          // The leg's composition (fetched at its origin) — the fallback so we
          // can still draw the train at a stop the per-station Wagenreihung
          // endpoint doesn't serve (a regional train's terminus/Ausstieg 404s).
          fallbackCoachSequence: coach,
          // Also hand the leg's ORIGIN ref so the map can fetch the composition
          // itself even when [coach] wasn't preloaded — the origin departure is
          // a stop the vehicle-sequence endpoint always serves.
          fallbackRef:
              (leg.line?.fahrtNr != null && leg.line!.fahrtNr.isNotEmpty)
              ? (
                  category: leg.line?.productName ?? '',
                  trainNumber: leg.line!.fahrtNr,
                  originEva: leg.origin.id,
                  departureTime: leg.plannedDeparture ?? leg.departure,
                )
              : null,
          product: leg.line?.product,
          trainLabel: leg.line?.name,
          transferNote: transferNote,
          primaryTypes: primaryPoiTypesForProduct(leg.line?.product),
        );
    context.push('/station-map');
  }

  /// Per-leg check-in (#108). Shown on every train in the connection, including
  /// the timeline rebuilt from the search when the live run fails to load.
  Widget? _trwlCheckinButton(Trip trip) {
    final leg = widget.leg;
    if (leg.isWalking || leg.line == null) return null;
    return IconButton(
      icon: const TraewellingLogo(size: 22),
      tooltip: tr('In Träwelling einchecken'),
      onPressed: () => startTrwlCheckin(
        context,
        ref,
        trip,
        boardingName: leg.origin.name,
        boardingDeparture: leg.plannedDeparture ?? leg.departure,
        alightingName: leg.destination.name,
        boardingEva: leg.origin.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // required by AutomaticKeepAliveClientMixin
    final trip = _trip;
    if (trip != null) {
      final leg = widget.leg;
      // Swipe/step control to cycle this segment's other departures and swap
      // the train in place. Only when a swap target exists (onReplaceLeg) and
      // it's a real train leg.
      final switcher =
          (widget.onReplaceLeg != null && !leg.isWalking && leg.line != null)
          ? LegAlternativeSwitcher(
              key: _switcherKey,
              leg: leg,
              index: widget.index,
              onReplace: widget.onReplaceLeg!,
              incomingGapMinutes: widget.incomingGapMinutes,
              samePlatformTransfer: widget.samePlatformTransfer,
              readyAt: widget.readyAt,
              transferStationName: widget.transferStationName,
              earlierAlight: widget.earlierAlight,
            )
          : null;
      final trainDetail = TrainDetailView(
        trip: trip,
        coach: _coach,
        onStopTap: _openStopMap,
        boardingId: leg.origin.id.isNotEmpty ? leg.origin.id : leg.origin.name,
        alightingId: leg.destination.id.isNotEmpty
            ? leg.destination.id
            : leg.destination.name,
        // "Weitere Abfahrten" stays in the switcher bar below. The Träwelling
        // symbol stays here: saving a journey only checks in when that setting
        // is on, and the documented check-in is a tap on this symbol (#108).
        headerAction: _trwlCheckinButton(trip),
        predictionStrip: (!leg.isWalking && leg.line != null)
            ? LegPredictionBadge(leg: leg, nextLeg: widget.nextTransitLeg)
            : null,
        legDestinationName: leg.destination.name.isNotEmpty
            ? leg.destination.name
            : null,
      );
      final hints = legHints(context, leg, trip);
      final detail = hints.isEmpty
          ? trainDetail
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [...hints, trainDetail],
            );
      if (switcher == null) return detail;
      // The ENTIRE Fahrtblock is the swipe surface: grab anywhere on the block
      // and fling sideways to cycle this segment's other departures (left →
      // later, right → earlier). The handler reuses the switcher's own step
      // logic. onHorizontalDragEnd yields to vertical list scroll (other axis),
      // so paging the connection still works untouched.
      return GestureDetector(
        onHorizontalDragEnd: (d) => _switcherKey.currentState
            ?.handleHorizontalFling(d.primaryVelocity ?? 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [switcher, detail],
        ),
      );
    }
    // getTrip failed or hasn't landed. Before falling back to the bare card,
    // use the stops the journey search already gave us for this leg — a
    // timeline without platforms/occupancy beats a train number alone (#14).
    final leg = widget.leg;
    final line = leg.line;
    if (!_loading && _tripError != null) {
      final degraded = Trip.fromLeg(leg);
      if (degraded != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TripDetailsUnavailable(onRetry: _retryTrip),
            TrainDetailView(
              trip: degraded,
              coach: _coach,
              onStopTap: _openStopMap,
              boardingId: leg.origin.id.isNotEmpty
                  ? leg.origin.id
                  : leg.origin.name,
              alightingId: leg.destination.id.isNotEmpty
                  ? leg.destination.id
                  : leg.destination.name,
              headerAction: _trwlCheckinButton(degraded),
              legDestinationName: leg.destination.name.isNotEmpty
                  ? leg.destination.name
                  : null,
            ),
          ],
        );
      }
    }
    // Nothing to build a timeline from (walk, no stops, unknown line): show the
    // leg with the SAME circled product badge as the live header, built from
    // the leg's own line data, so every product gets its "[RJX] 69"-style
    // badge, not just RE/ICE.
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: ListTile(
        leading: _loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : (line != null
                  ? ProductBadge(label: line.productBadge)
                  : const Icon(Icons.train)),
        title: Text(line != null ? line.lineNumberWithFahrt : tr('Zug')),
        subtitle: Text(
          '${leg.origin.name} → ${leg.destination.name}'
          '${leg.direction != null ? '  ·  ${tr('Richtung {direction}', {'direction': leg.direction})}' : ''}',
          // "→" and "·" are read as symbol names (#74).
          semanticsLabel:
              tr('von {from} nach {to}', {
                'from': leg.origin.name,
                'to': leg.destination.name,
              }) +
              (leg.direction != null
                  ? ', ${tr('Richtung {direction}', {'direction': leg.direction})}'
                  : ''),
        ),
        trailing: (!_loading && _tripError != null)
            ? IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: tr('Details erneut laden'),
                onPressed: _retryTrip,
              )
            : null,
      ),
    );
  }

  Future<void> _retryTrip() async {
    setState(() {
      _loading = true;
      _tripError = null;
    });
    await _load();
    if (mounted) setState(() => _loading = false);
  }
}

/// Shown above a timeline rebuilt from the journey search's own stop list,
/// because the live train-run fetch failed. Says what's missing (platforms,
/// occupancy) so a rider doesn't read the absence of a Gleis as "no platform
/// assigned yet", and offers a retry (#14).
class _TripDetailsUnavailable extends StatelessWidget {
  final VoidCallback onRetry;
  const _TripDetailsUnavailable({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            Icon(Icons.cloud_off, size: 18, color: scheme.outline),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(
                  'Live-Zugdetails nicht geladen — Halte aus der Verbindung, ohne Gleise und Auslastung.',
                ),
                // onSurfaceVariant, not outline: outline on this fill is
                // 3.5:1, under the 4.5:1 small text needs (#74).
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            TextButton(onPressed: onRetry, child: Text(tr('Erneut'))),
          ],
        ),
      ),
    );
  }
}

/// Top-of-screen banner: the connection as planned can't be travelled because a
/// train fully cancels (red) or drops a stop (amber). Points the rider at the
/// per-Fahrtblock alternative-departure switcher further down.
class _MissedConnectionCard extends StatelessWidget {
  final MissedConnectionRescue rescue;
  final VoidCallback onPressed;

  const _MissedConnectionCard({required this.rescue, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.directions_run, color: colors.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rescue.isConnection
                        ? tr('Anschluss nicht geschafft?')
                        : tr('Zug nicht geschafft?'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('Neue Verbindungen ab {station} suchen.', {
                      'station': rescue.from.name,
                    }),
                    style: TextStyle(color: colors.onSecondaryContainer),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: onPressed, child: Text(tr('Verpasst'))),
          ],
        ),
      ),
    );
  }
}

class _JourneyCancelBanner extends StatelessWidget {
  final bool partial;
  const _JourneyCancelBanner({required this.partial});

  @override
  Widget build(BuildContext context) {
    final title = partial
        ? tr('Teilausfall auf dieser Verbindung')
        : tr('Diese Verbindung fällt aus');
    final body = partial
        ? tr(
            'Auf einem Abschnitt entfällt ein Halt. Prüfe die markierten Halte und weiche bei Bedarf auf eine andere Abfahrt aus.',
          )
        : tr(
            'Mindestens ein Zug dieser Verbindung fährt nicht. Wische über den betroffenen Fahrtblock oder tippe „Weitere Abfahrten“, um auf eine andere Abfahrt zu wechseln.',
          );
    // One shared shape for every "the app is telling you something" block, so
    // a cancellation reads louder than a note by its tone, not by inventing its
    // own panel (#38).
    return MessageCard(
      tone: partial ? MessageTone.caution : MessageTone.alert,
      icon: partial ? Icons.warning_amber_rounded : Icons.cancel,
      title: title,
      body: body,
    );
  }
}

/// Per-Fahrtblock banner repeated directly above the affected leg, so the
/// cancellation is visible right where the train is rendered (and the
/// alternative-departure switcher sits).
class _LegCancelBanner extends StatelessWidget {
  final JourneyLeg leg;
  const _LegCancelBanner({required this.leg});

  /// " um 00:04", or nothing when the time is unknown.
  static String? _hhmm(DateTime? t) =>
      t == null ? null : ' ${tr('um {time}', {'time': t.hhmm})}';

  @override
  Widget build(BuildContext context) {
    final partial = !leg.cancelled;
    final color = partial ? AppColors.warning : AppColors.dbRed;
    final line = leg.line?.lineNumberWithFahrt ?? tr('Zug');
    final dropped = leg.stopovers
        .where((s) => s.cancelled)
        .map((s) => s.stop.name)
        .where((n) => n.isNotEmpty)
        .toList();
    // Where the train really ends beats listing which stops it drops — that's
    // the bit the rider has to act on.
    final endsAt = leg.replacementDestination?.name;
    final label = endsAt != null
        ? '${tr('{train} endet vorzeitig in {station}', {'train': line, 'station': endsAt})}'
              '${_hhmm(leg.replacementArrival) ?? ''}'
              '${leg.replacementArrivalPlatform != null ? ', ${tr('Gleis {platform}', {'platform': leg.replacementArrivalPlatform})}' : ''}'
        : partial
        ? (dropped.isEmpty
              ? tr('{train}: Halt entfällt', {'train': line})
              : tr('{train}: Halt entfällt – {stops}', {
                  'train': line,
                  'stops': dropped.join(', '),
                }))
        : tr('{train} fällt aus', {'train': line});
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        children: [
          Icon(
            partial ? Icons.warning_amber_rounded : Icons.cancel,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsed leg notices (lift out of service, "fährt mit anderem Fahrzeug", …).
/// These are low-value most of the time, so they sit behind a single tap — out
/// of the way until the rider actually wants them. The wing-train split note is
/// filtered out upstream (the red banner covers it). Renders nothing when empty.
class _LegNotes extends StatefulWidget {
  final List<String> notes;
  const _LegNotes({required this.notes});

  @override
  State<_LegNotes> createState() => _LegNotesState();
}

class _LegNotesState extends State<_LegNotes> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final notes = widget.notes;
    if (notes.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 15, color: muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _open
                          ? tr('Hinweise ausblenden')
                          : notes.length == 1
                          ? tr('1 Hinweis')
                          : tr('{n} Hinweise', {'n': notes.length}),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    _open ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final n in notes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('•', style: TextStyle(color: muted)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              n,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// "Ersatzbus zwischen Banteln und Alfeld (Leine)" from DB's free-text notes
/// ("Für 82835 verkehrt Ersatzfahrt Bus RE2 zwischen Banteln und
/// Alfeld(Leine)", "Ein Ersatzverkehr mit Bussen ist … zwischen A und B
/// eingerichtet"). Null when no note names a replacement section.
({String from, String to})? replacementBusSection(Iterable<String> notes) {
  final re = RegExp(
    r'Ersatz(?:fahrt|verkehr)[^.]*?zwischen\s+(.+?)\s+und\s+(.+?)(?:\s+eingerichtet|[.,;]|$)',
    caseSensitive: false,
  );
  for (final n in notes) {
    final m = re.firstMatch(n);
    if (m != null) {
      String clean(String s) => s.replaceAll(RegExp(r'\s*\('), ' (').trim();
      return (from: clean(m[1]!), to: clean(m[2]!));
    }
  }
  return null;
}

/// Hints shown on top of a train section where they matter:
/// - a replacement bus on this train's run (the rider has to change to it),
/// - the train begins at the boarding station: it may already stand at the
///   platform still showing its previous destination — the case that made a
///   rider in Göttingen ask whether the "Göttingen" train was really his.
List<Widget> legHints(BuildContext context, JourneyLeg leg, Trip trip) {
  final theme = Theme.of(context);
  final out = <Widget>[];
  Widget hint(IconData icon, Color color, String title, String body) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 22, child: Icon(icon, size: 20, color: color)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
                Text(body, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  final bus = replacementBusSection([...leg.disruptions, ...trip.disruptions]);
  if (bus != null) {
    out.add(
      hint(
        Icons.directions_bus,
        AppColors.warning,
        tr('Ersatzbus zwischen {from} und {to}', {
          'from': bus.from,
          'to': bus.to,
        }),
        tr(
          'Auf diesem Abschnitt fährt kein Zug. In {from} bzw. {to} in den Bus umsteigen, danach geht es mit dem Zug weiter.',
          {'from': bus.from, 'to': bus.to},
        ),
      ),
    );
  }

  final first = trip.stopovers.firstOrNull;
  final dep = leg.departure ?? leg.plannedDeparture;
  final startsHere =
      first != null &&
      ((leg.origin.id.isNotEmpty && first.stop.id == leg.origin.id) ||
          first.stop.name == leg.origin.name);
  final soon =
      dep != null &&
      dep.isAfter(DateTime.now().subtract(const Duration(minutes: 2))) &&
      dep.isBefore(DateTime.now().add(const Duration(minutes: 60)));
  if (startsHere && soon && !leg.isWalking) {
    out.add(
      hint(
        Icons.u_turn_left,
        theme.colorScheme.primary,
        tr('Zug beginnt hier'),
        tr(
          'Er steht oft schon am Gleis und zeigt noch sein voriges Ziel an. Die Anzeige wechselt meist erst kurz vor der Abfahrt.',
        ),
      ),
    );
  }
  return out;
}
