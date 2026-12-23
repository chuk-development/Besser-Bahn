import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../core/app_log.dart';
import '../core/extensions.dart';
import '../core/missed_connection.dart';
import '../models/journey.dart';
import '../models/library_models.dart';
import '../models/station.dart';
import '../models/transfer_profile.dart';
import '../models/trip.dart';
import '../services/live_update_service.dart';
import '../services/notification_service.dart';
import 'library_provider.dart';
import 'service_providers.dart';
import 'settings_provider.dart';

/// Live snapshot of the trip currently being tracked, for any UI that wants to
/// show it. [trips] maps a leg's tripId → its freshest live run.
class LiveTripState {
  final String? activeKey; // SavedJourney.key being tracked, null if none
  final Map<String, Trip> trips;
  const LiveTripState({this.activeKey, this.trips = const {}});

  LiveTripState copyWith({String? activeKey, Map<String, Trip>? trips}) =>
      LiveTripState(
        activeKey: activeKey ?? this.activeKey,
        trips: trips ?? this.trips,
      );
}

/// The foreground half of the notification feature: while the app is in the
/// foreground and one of the user's saved trips is "active" (departing within
/// the hour, or in progress), this polls that trip's live run on an adaptive
/// cadence — every 30 s near a stop or transfer, slower in between — and fires
/// an OS alert the moment something the user cares about changes: a delay jump,
/// a platform change at *their* stop, a cancellation, or a connection that no
/// longer holds.
///
/// It deliberately polls only the active trip's one or two relevant legs, and
/// only while foreground, so each device touches DB exactly like the official
/// app's own live view — distributed across all users, no server in the loop
/// (see [TripReminderScheduler] for why that matters at scale). GPS intelligence
/// is handled separately by the persistent background companion and needs no
/// server polling while the app is closed.
class LiveTripTracker extends Notifier<LiveTripState>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;
  bool _polling = false;
  bool _disposed = false;

  /// Last value we alerted per category, so a steady delay doesn't re-ping
  /// every 30 s — only a *change* does.
  final Map<String, String> _lastAlert = {};

  @override
  LiveTripState build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      _disposed = true;
      WidgetsBinding.instance.removeObserver(this);
      _timer?.cancel();
    });
    // Re-evaluate the active trip whenever the saved trips or the master
    // notification toggle change.
    ref.listen(libraryProvider, (prev, next) => _evaluate());
    ref.listen(
      settingsProvider.select((s) => s.remindersEnabled),
      (prev, next) => _evaluate(),
    );
    // The GPS companion toggle also gates us: while it's on, a foreground
    // service keeps this isolate alive in the background, so we keep polling
    // and can push a Gleiswechsel with the app pocketed (#50).
    ref.listen(
      settingsProvider.select((s) => s.exitAlarmEnabled),
      (prev, next) => _evaluate(),
    );
    ref.listen(settingsProvider.select((s) => s.liveUpdateEnabled), (
      prev,
      on,
    ) async {
      if (on) {
        await LiveUpdateService.allowAgain();
        _evaluate();
      } else {
        await LiveUpdateService.hide();
      }
    });
    // Defer the first evaluation: it reads `state`, which isn't valid until
    // this build() returns the initial value. Running it in a microtask lets
    // the provider finish initialising first (else Riverpod throws "tried to
    // read the state of an uninitialized provider" and the whole app crashes).
    Future.microtask(() {
      if (!_disposed) _evaluate();
    });
    return const LiveTripState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _evaluate(); // came back → refresh now
    } else if (!_keepAliveInBackground) {
      _timer
          ?.cancel(); // no foreground service → the isolate freezes; stand down
    }
    // else: the GPS companion's foreground service is holding this isolate
    // alive, so leave the poll timer running to catch a Gleiswechsel in the
    // background (#50).
  }

  /// Whether we may keep polling once the app is backgrounded. Only true while
  /// the GPS journey companion is enabled — its libre_location foreground
  /// service is what keeps this isolate (and its timers) running; without it
  /// Android freezes us the moment we lose the foreground.
  bool get _keepAliveInBackground =>
      ref.read(settingsProvider).exitAlarmEnabled;

  /// Pick the active saved trip and (re)arm polling. Active = now is within the
  /// hour before departure or anytime before final arrival.
  void _evaluate() {
    final settings = ref.read(settingsProvider);
    // Either half can drive live tracking: reminders (foreground alerts) or the
    // GPS companion (which keeps us alive to alert in the background too, #50).
    final enabled = settings.remindersEnabled || settings.exitAlarmEnabled;
    final upcoming = ref.read(libraryProvider).upcomingJourneys;
    final active = enabled ? _pickActive(upcoming) : null;
    if (active == null) {
      AppLog.log(
        'live tracker: keine aktive Reise '
        '(Benachrichtigungen=${settings.remindersEnabled}, '
        'GPS=${settings.exitAlarmEnabled}, gemerkte anstehende=${upcoming.length}, '
        'davon getrackt im Fenster Abfahrt−1h…Ankunft: 0) → kein Live-Update',
        tag: 'live',
      );
      _timer?.cancel();
      _lastAlert.clear();
      if (state.activeKey != null) {
        // No trip is running any more — the Live Update promises to be current,
        // so it goes with it.
        unawaited(LiveUpdateService.hide());
        state = const LiveTripState();
      }
      return;
    }
    if (active.key != state.activeKey) {
      AppLog.log(
        'live tracker: aktive Reise "${AppLog.pii(active.journey.origin?.name ?? '?')} → '
        '${AppLog.pii(active.journey.destination?.name ?? '?')}" → poll + Live-Update',
        tag: 'live',
      );
      _lastAlert.clear();
      // A different trip: a Live Update dismissed on the previous one must not
      // suppress this one.
      LiveUpdateService.reset();
      state = LiveTripState(activeKey: active.key);
    }
    _poll(); // immediate, then self-arms
  }

  SavedJourney? _pickActive(List<SavedJourney> upcoming) =>
      pickActiveTrip(upcoming, DateTime.now());

  /// Which saved trip the live notification should follow right now.
  ///
  /// Smart pick (#live-active): when two saved trips overlap in time — e.g. one
  /// you booked but skipped and the one you're actually riding — the tracker
  /// used to grab the FIRST in window, which was often the skipped earlier one.
  /// Now it prefers a trip that has already departed (you're on it) and, among
  /// several, the one that started most recently — the train you just boarded,
  /// not an earlier one you left behind. Only if none has departed yet does it
  /// fall back to the soonest upcoming.
  static SavedJourney? pickActiveTrip(
    List<SavedJourney> upcoming,
    DateTime now,
  ) {
    final running = <({SavedJourney j, DateTime dep})>[];
    final pending = <({SavedJourney j, DateTime dep})>[];
    for (final j in upcoming) {
      // Per-trip opt-out: this trip's live tracking was switched off (#11.2).
      if (!j.watched) continue;
      final dep = j.journey.plannedDeparture ?? j.journey.departure;
      final arr = j.journey.arrival ?? j.journey.plannedArrival;
      if (dep == null) continue;
      final from = dep.subtract(const Duration(hours: 1));
      final to = arr ?? dep.add(const Duration(hours: 3));
      if (now.isBefore(from) || !now.isBefore(to)) continue; // out of window
      (now.isBefore(dep) ? pending : running).add((j: j, dep: dep));
    }
    if (running.isNotEmpty) {
      running.sort((a, b) => b.dep.compareTo(a.dep)); // most recently boarded
      return running.first.j;
    }
    if (pending.isEmpty) return null;
    pending.sort((a, b) => a.dep.compareTo(b.dep)); // soonest to depart
    return pending.first.j;
  }

  Future<void> _poll() async {
    if (_polling || !(_foreground || _keepAliveInBackground)) return;
    final key = state.activeKey;
    final journey = ref
        .read(libraryProvider)
        .upcomingJourneys
        .where((j) => j.key == key)
        .firstOrNull;
    if (journey == null) {
      _evaluate();
      return;
    }
    _polling = true;
    try {
      await _refreshAndAlert(journey.journey);
      // The Live Update rides along with the poll: same data, same cadence, and
      // it is the thing the rider actually looks at while travelling. Where the
      // device won't promote it this is a no-op and the alerts above stay the
      // only channel.
      final settings = ref.read(settingsProvider);
      LiveUpdateService.chipShowsStops = settings.liveChipStops;
      if (settings.liveUpdateEnabled) {
        unawaited(
          LiveUpdateService.show(
            withLiveTimes(journey.journey, state.trips),
            tripKey: journey.key,
          ),
        );
      }
    } catch (e) {
      AppLog.log('live poll failed ($e)', tag: 'live');
    } finally {
      _polling = false;
    }
    _armNext();
  }

  /// Fetch the current leg (and the next one, for transfer risk), diff against
  /// what we last alerted, and fire notifications for meaningful changes.
  Future<void> _refreshAndAlert(Journey journey) async {
    final transit = journey.legs.where((l) => !l.isWalking).toList();
    final now = DateTime.now();

    // Current leg = first one not yet completed (its arrival still ahead).
    final idx = transit.indexWhere((l) {
      final arr = l.arrival ?? l.plannedArrival;
      return arr == null ||
          arr.isAfter(now.subtract(const Duration(minutes: 2)));
    });
    if (idx < 0) {
      _evaluate(); // whole trip done
      return;
    }
    final leg = transit[idx];
    final hafas = ref.read(hafasServiceProvider);
    final trips = Map<String, Trip>.from(state.trips);

    Trip? curTrip;
    if (leg.tripId != null) {
      curTrip = await hafas.getTrip(leg.tripId!);
      trips[leg.tripId!] = curTrip;
    }

    final boarded =
        (leg.departure ?? leg.plannedDeparture)?.isBefore(now) ?? false;

    if (curTrip != null) {
      final lineName = leg.line?.displayName ?? tr('Zug');
      if (!boarded) {
        // Before boarding: watch the departure at *my* boarding stop.
        final s = _stopFor(curTrip, leg.origin.id, leg.origin.name);
        if (s != null && s.cancelled) {
          unawaited(
            _offerReplacement(
              journey,
              legIndex: idx,
              from: leg.origin,
              readyAt: now,
              line: lineName,
              cancelled: true,
              key: curTrip.id,
            ),
          );
        }
        if (s != null) {
          _checkCancelled(s, lineName);
          _checkDelay(
            curTrip.id,
            tr('{line} ab {station}', {
              'line': lineName,
              'station': leg.origin.name,
            }),
            s.departureDelay,
            s.departure ?? s.plannedDeparture,
            tag: 'dep',
          );
          _checkPlatform(
            curTrip.id,
            leg.origin.name,
            s.departurePlatform,
            s.plannedDeparturePlatform,
            tag: 'depplat',
          );
          _checkZugbindung(leg, s);
        }
      } else {
        // On board: watch arrival at the leg's end (the transfer / final stop).
        final s = _stopFor(curTrip, leg.destination.id, leg.destination.name);
        if (s != null) {
          _checkCancelled(s, lineName);
          _checkDelay(
            curTrip.id,
            tr('{line} an {station}', {
              'line': lineName,
              'station': leg.destination.name,
            }),
            s.arrivalDelay,
            s.arrival ?? s.plannedArrival,
            tag: 'arr',
          );
          _checkZugbindung(leg, s);
        }
      }
    }

    // Transfer risk: is there still time to catch the next train?
    final next = idx + 1 < transit.length ? transit[idx + 1] : null;
    if (next != null && next.tripId != null) {
      final nextTrip = await hafas.getTrip(next.tripId!);
      trips[next.tripId!] = nextTrip;
      final arrStop = curTrip != null
          ? _stopFor(curTrip, leg.destination.id, leg.destination.name)
          : null;
      final depStop = _stopFor(nextTrip, next.origin.id, next.origin.name);
      final liveArr = arrStop?.arrival ?? arrStop?.plannedArrival;
      final liveDep = depStop?.departure ?? depStop?.plannedDeparture;
      _checkPlatform(
        nextTrip.id,
        next.origin.name,
        depStop?.departurePlatform,
        depStop?.plannedDeparturePlatform,
        tag: 'nextplat',
      );
      // The connection itself is gone: its train skips the transfer stop, or
      // we arrive after it leaves. Find the replacement now and say which train
      // to take — the rider should not have to work that out on the platform.
      final skipsStop = depStop?.cancelled ?? false;
      final missed =
          liveArr != null && liveDep != null && liveDep.isBefore(liveArr);
      if (skipsStop || missed) {
        unawaited(
          _offerReplacement(
            journey,
            legIndex: idx + 1,
            from: next.origin,
            readyAt: liveArr ?? now,
            line: next.line?.displayName ?? tr('Anschluss'),
            cancelled: skipsStop,
            key: next.tripId!,
          ),
        );
      }
      if (liveArr != null && liveDep != null && !missed && !skipsStop) {
        final gap = liveDep.difference(liveArr).inMinutes;
        _checkTransfer(
          next.tripId!,
          next.line?.displayName ?? tr('Anschluss'),
          next.origin.name,
          gap,
          liveDep,
          samePlatform: journey.samePlatformTransferInto(next),
        );
      }
    }

    state = state.copyWith(trips: trips);
  }

  // ---- change detectors (only ping when the value actually changes) ----

  void _checkCancelled(Stopover s, String line) {
    if (!s.cancelled) return;
    _alertOnce(
      'cancel:${s.stop.id}',
      'fällt aus',
      title: tr('Fahrt fällt aus'),
      body: tr('{line} entfällt an {station}.', {
        'line': line,
        'station': s.stop.name,
      }),
    );
  }

  void _checkDelay(
    String tripId,
    String what,
    int? delaySec,
    DateTime? when, {
    required String tag,
  }) {
    if (delaySec == null || delaySec < 300) return; // only ≥5 min
    final min = delaySec ~/ 60;
    // Bucket to 5-min steps so we re-ping when it worsens, not every minute.
    final bucket = (min ~/ 5) * 5;
    _alertOnce(
      'delay:$tag:$tripId',
      '$bucket',
      title: tr('+{n} Min: {what}', {'n': min, 'what': what}),
      body: when != null
          ? tr('Neu: {time}.', {'time': when.hhmm})
          : tr('Verspätung +{n} Min.', {'n': min}),
    );
  }

  void _checkPlatform(
    String tripId,
    String station,
    String? live,
    String? planned, {
    required String tag,
  }) {
    if (live == null || planned == null || live == planned) return;
    _alertOnce(
      'plat:$tag:$tripId',
      live,
      title: tr('⚠️ Gleiswechsel: {station}', {'station': station}),
      body: tr('Jetzt Gleis {platform} (statt {planned}).', {
        'platform': live,
        'planned': planned,
      }),
    );
  }

  void _checkTransfer(
    String tripId,
    String nextLine,
    String station,
    int gap,
    DateTime dep, {
    bool samePlatform = false,
  }) {
    // Judge the gap the way the rider experiences it, so the push and the
    // on-screen risk banner can't disagree about the same transfer (#11.7).
    // Same platform → nothing to walk, so the profile doesn't scale it (#20.6)
    // and we don't buzz someone's pocket over a 6-minute step across.
    final profile = ref.read(settingsProvider).transferProfile;
    final felt = profile.effectiveGap(gap, samePlatform: samePlatform);
    if (felt >= 5) return; // comfortable, stay quiet
    final String title, body;
    if (gap < 0) {
      title = tr('Anschluss gefährdet: {line}', {'line': nextLine});
      body = tr('In {station} {n} Min zu spät — Anschluss könnte weg sein.', {
        'station': station,
        'n': gap.abs(),
      });
    } else {
      title = tr('Knapper Umstieg: {line}', {'line': nextLine});
      // Quote the planned minutes (that's what the board says) and name the
      // profile when IT is the reason we're pinging at all — "Nur 10 Min ·
      // beeil dich" would otherwise look like a miscalculation.
      final why = (gap > 5 && profile != TransferProfile.normal)
          ? tr(' (Profil „{profile}")', {'profile': profile.label})
          : '';
      body = tr('Nur {n} Min in {station}{why} · ab {time}, beeil dich.', {
        'n': gap,
        'station': station,
        'why': why,
        'time': dep.hhmm,
      });
    }
    _alertOnce('transfer:$tripId', '$gap', title: title, body: body);
  }

  /// A Sparpreis' Zugbindung falls away once the booked long-distance train
  /// (ICE/IC/EC) runs ≥20 min late or is cancelled — then the rider may legally
  /// switch to any train to the destination. We can't see the ticket, so this
  /// fires informationally the moment a Fernverkehr leg crosses that line — the
  /// exact "hoff dass die Zugbindung ausfällt" moment (#zugbindung).
  static bool isFernverkehr(String? product) =>
      product == 'nationalExpress' || product == 'national';

  /// Whether a Sparpreis' Zugbindung is lifted: a long-distance train that's
  /// cancelled or ≥20 min late frees the rider to take any train (#zugbindung).
  /// Pure + public so the rule is unit-tested, not just wired in.
  static bool zugbindungAufgehoben({
    String? product,
    int delaySeconds = 0,
    bool cancelled = false,
  }) => isFernverkehr(product) && (cancelled || delaySeconds >= 1200);

  void _checkZugbindung(JourneyLeg leg, Stopover s) {
    final delaySec = s.arrivalDelay ?? s.departureDelay ?? 0;
    if (!zugbindungAufgehoben(
      product: leg.line?.product,
      delaySeconds: delaySec,
      cancelled: s.cancelled,
    )) {
      return;
    }
    final line = leg.line?.displayName ?? tr('Fernzug');
    _alertOnce(
      'zugbindung:${leg.tripId ?? line}',
      s.cancelled ? 'X' : 'late',
      title: tr('✅ Zugbindung aufgehoben'),
      body: s.cancelled
          ? tr(
              '{line} fällt aus — bei Sparpreis darfst du jetzt beliebige Züge zum Ziel nehmen.',
              {'line': line},
            )
          : tr(
              '{line} +{n} Min — bei Sparpreis ist die Zugbindung aufgehoben, nimm den nächsten passenden Zug.',
              {'line': line, 'n': delaySec ~/ 60},
            ),
    );
  }

  /// Search what to take instead of a train that is gone (it skips [from], or
  /// the rider arrives after it left) and push ONE notification that names it:
  /// "Nimm RE2 21:04 Gl. 6 → an 21:24". Its action opens the full list of
  /// alternatives from [from]. Once per lost train ([key]); a failed search
  /// still pushes, then only with the offer to search.
  Future<void> _offerReplacement(
    Journey journey, {
    required int legIndex,
    required Station from,
    required DateTime readyAt,
    required String line,
    required bool cancelled,
    required String key,
  }) async {
    final to = journey.destination;
    if (to == null ||
        from.vendoLocationId.isEmpty ||
        to.vendoLocationId.isEmpty) {
      return;
    }
    if (!ref.read(settingsProvider).liveAlerts) return;
    final alertKey = 'replace:$key';
    if (_lastAlert.containsKey(alertKey)) return;
    _lastAlert[alertKey] = 'pending';
    final what = cancelled
        ? tr('{line} hält nicht in {station}', {
            'line': line,
            'station': from.name,
          })
        : tr('Anschluss {line} in {station} weg', {
            'line': line,
            'station': from.name,
          });
    String body = tr('Alternativen ab {station} suchen?', {
      'station': from.name,
    });
    try {
      final result = await ref
          .read(vendoServiceProvider)
          .searchJourneys(
            fromLocationId: from.vendoLocationId,
            toLocationId: to.vendoLocationId,
            dateTime: readyAt,
          );
      final pick = pickReplacement(result.journeys, readyAt: readyAt);
      if (pick != null) body = replacementText(pick);
    } catch (e) {
      AppLog.log('replacement search failed ($e)', tag: 'live');
    }
    _lastAlert[alertKey] = body;
    await NotificationService.showMissedConnectionPrompt(
      id: alertKey.hashCode,
      title: what,
      body: body,
      rescue: MissedConnectionRescue(
        from: from,
        to: to,
        scheduledDeparture: readyAt,
        legIndex: legIndex,
        isConnection: legIndex > 0,
      ),
    );
    AppLog.log('replacement offered: $what → $body', tag: 'live');
  }

  /// The first connection the rider can still make: its first train leaves at
  /// least two minutes after [readyAt] (time to walk to the platform). Pure
  /// and public for the tests.
  static Journey? pickReplacement(
    List<Journey> journeys, {
    required DateTime readyAt,
  }) {
    final earliest = readyAt.add(const Duration(minutes: 2));
    final ok =
        journeys.where((j) {
          final first = j.legs.where((l) => !l.isWalking).firstOrNull;
          final dep = first?.departure ?? first?.plannedDeparture;
          return first != null &&
              !first.cancelled &&
              dep != null &&
              !dep.isBefore(earliest);
        }).toList()..sort((a, b) {
          DateTime arr(Journey j) =>
              j.legs.last.arrival ??
              j.legs.last.plannedArrival ??
              DateTime(2100);
          return arr(a).compareTo(arr(b));
        });
    return ok.firstOrNull;
  }

  /// "Nimm RE2 21:04 Gl. 6 → an 21:24" (+ "1 Umstieg" when it has one).
  static String replacementText(Journey j) {
    final trains = j.legs.where((l) => !l.isWalking).toList();
    final first = trains.first;
    final dep = first.departure ?? first.plannedDeparture;
    final arr = j.legs.last.arrival ?? j.legs.last.plannedArrival;
    final gleis = first.departurePlatform ?? first.plannedDeparturePlatform;
    final changes = trains.length - 1;
    final train = first.line?.displayName ?? tr('den nächsten Zug');
    return tr('Nimm {train}', {'train': train}) +
        (dep != null ? ' ${dep.hhmm}' : '') +
        (gleis != null && gleis.isNotEmpty
            ? tr(' Gl. {platform}', {'platform': gleis})
            : '') +
        (arr != null ? tr(' → an {time}', {'time': arr.hhmm}) : '') +
        (changes == 1
            ? tr(' (1 Umstieg)')
            : changes > 1
            ? tr(' ({n} Umstiege)', {'n': changes})
            : '');
  }

  /// Fire an alert for [key] only when [value] differs from what we last sent
  /// for it — kills repeat-pings on every poll.
  void _alertOnce(
    String key,
    String value, {
    required String title,
    required String body,
  }) {
    if (!ref.read(settingsProvider).liveAlerts) return;
    if (_lastAlert[key] == value) return;
    _lastAlert[key] = value;
    // The alert is about the trip being tracked, so a tap opens its Reiseplan.
    NotificationService.showTripAlert(
      id: key.hashCode,
      title: title,
      body: body,
      tripKey: state.activeKey,
    );
    AppLog.log(
      'live alert: ${AppLog.pii(title, 'Text')} — ${AppLog.pii(body, 'Text')}',
      tag: 'live',
    );
  }

  /// The stopover for a station on a live run, matched by id then by name.
  Stopover? _stopFor(Trip trip, String id, String name) {
    for (final s in trip.stopovers) {
      if (id.isNotEmpty && s.stop.id == id) return s;
    }
    for (final s in trip.stopovers) {
      if (s.stop.name == name) return s;
    }
    return null;
  }

  /// Re-arm the next poll: 30 s when a stop event is within 6 min, else 2 min.
  /// Stops entirely if the active trip has ended.
  void _armNext() {
    _timer?.cancel();
    if (!(_foreground || _keepAliveInBackground) || state.activeKey == null) {
      return;
    }
    final now = DateTime.now();
    var soon = false;
    for (final t in state.trips.values) {
      for (final s in t.stopovers) {
        final e =
            s.departure ?? s.plannedDeparture ?? s.arrival ?? s.plannedArrival;
        if (e != null && e.isAfter(now)) {
          if (e.difference(now) <= const Duration(minutes: 6)) soon = true;
          break;
        }
      }
    }
    _timer = Timer(
      soon ? const Duration(seconds: 30) : const Duration(minutes: 2),
      _poll,
    );
  }
}

final liveTripTrackerProvider =
    NotifierProvider<LiveTripTracker, LiveTripState>(LiveTripTracker.new);

/// [journey] with each leg's departure/arrival (and delays, cancellation)
/// taken from the live run the tracker holds for it, matched by `tripId` and
/// the leg's own boarding/alighting stop. Legs without a live run stay as
/// they are.
///
/// The saved trip keeps the times it was saved with. Every progress display
/// — the Live Update chip, the Reisen cards — computed "where am I" from
/// those, so a train running 17 minutes late showed as already arrived once
/// its planned arrival had passed.
Journey withLiveTimes(Journey journey, Map<String, Trip> trips) {
  if (trips.isEmpty) return journey;
  Stopover? stopFor(Trip trip, String id, String name) {
    for (final s in trip.stopovers) {
      if (id.isNotEmpty && s.stop.id == id) return s;
    }
    for (final s in trip.stopovers) {
      if (s.stop.name == name) return s;
    }
    return null;
  }

  var changed = false;
  final legs = <JourneyLeg>[];
  for (final leg in journey.legs) {
    final trip = leg.tripId == null ? null : trips[leg.tripId];
    if (trip == null || leg.isWalking) {
      legs.add(leg);
      continue;
    }
    final from = stopFor(trip, leg.origin.id, leg.origin.name);
    final to = stopFor(trip, leg.destination.id, leg.destination.name);
    if (from == null && to == null) {
      legs.add(leg);
      continue;
    }
    changed = true;
    legs.add(
      leg.withLiveTimes(
        departure: from?.departure,
        departureDelay: from?.departureDelay,
        arrival: to?.arrival,
        arrivalDelay: to?.arrivalDelay,
        departurePlatform: _nonEmpty(from?.departurePlatform),
        arrivalPlatform: _nonEmpty(to?.arrivalPlatform),
        cancelled: (from?.cancelled ?? false) || (to?.cancelled ?? false)
            ? true
            : null,
      ),
    );
  }
  if (!changed) return journey;
  return Journey(
    legs: legs,
    refreshToken: journey.refreshToken,
    price: journey.price,
    disruptions: journey.disruptions,
    serviceDaysNote: journey.serviceDaysNote,
  );
}

String? _nonEmpty(String? s) => (s == null || s.isEmpty) ? null : s;
