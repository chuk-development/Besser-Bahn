import '../core/extensions.dart';
import '../l10n/l10n.dart';
import '../models/journey.dart';
import '../models/library_models.dart';
import '../models/trip.dart';
import '../providers/live_trip_provider.dart' show withLiveTimes;

/// Text of the home-screen widget's Dart half (#65), in the app language
/// (#125). The native half keeps its own words in the plugin's `strings.xml`.
abstract final class TripWidgetText {
  static String get departure => tr('Abfahrt');
  static String arrival(String station) =>
      tr('Ankunft {station}', {'station': station});
  static String get transferDeparture => tr('Umstieg · Abfahrt');
  static String get defaultLine => tr('Zug');
  static String transfer(String station, int minutes) =>
      tr('Umstieg {station} · {min} Min', {'station': station, 'min': minutes});
  static String transferLate(String station, int minutesLate) => tr(
    'Anschluss in {station} gefährdet · {min} Min zu spät',
    {'station': station, 'min': minutesLate},
  );
  static String transferCancelled(String station) =>
      tr('Anschluss in {station} fällt aus', {'station': station});

  /// The words the native widget writes itself (countdown, chips, empty
  /// state), in the app language. Android would pick its `strings.xml` by the
  /// phone language, which is wrong when the rider set the app to another
  /// one (#125). Java format strings, as in `strings.xml`.
  static Map<String, String> get nativeWords => {
    'now': tr('jetzt'),
    'minutes': tr('%d Min'),
    'hours': tr('%d Std'),
    'hoursMinutes': tr('%d Std %d Min'),
    'labelIn': tr('%s in'),
    'onTime': tr('pünktlich'),
    'cancelled': tr('fällt aus'),
    'platform': tr('Gl. %s'),
    'updated': tr('Stand %s'),
    'empty': tr('Keine anstehende Reise'),
    'emptyHint': tr('Gemerkte Reisen erscheinen hier'),
  };

  static List<String> get weekdays => [
    tr('Mo.'),
    tr('Di.'),
    tr('Mi.'),
    tr('Do.'),
    tr('Fr.'),
    tr('Sa.'),
    tr('So.'),
  ];
}

/// The widget snapshot: the next saved trips cut into time phases.
///
/// The widget runs no Dart. So every value it shows is computed here, and
/// every time it needs is absolute: the native side only picks the phase that
/// holds now and counts down to that phase's `at`. That keeps "in 12 Min"
/// right between two snapshots, and lets a finished trip hand over to the next
/// one on its own.
///
/// A trip becomes these phases (transit legs only, walks fall into the gap):
///   before the first train → countdown to its departure,
///   on train i            → countdown to its arrival, next change named,
///   between trains        → countdown to the next departure (that IS the
///                           remaining transfer time).
abstract final class TripWidgetSnapshot {
  /// At most this many trips — enough to roll over to the next one when the
  /// current one ends while the app stays closed.
  static const maxTrips = 3;

  /// [journeys] are all saved trips; [activeKey] and [liveTrips] come from the
  /// live tracker. The active trip goes first, the rest by departure.
  static Map<String, Object?> build({
    required List<SavedJourney> journeys,
    required DateTime now,
    String? activeKey,
    Map<String, Trip> liveTrips = const {},
  }) {
    final trips = <({SavedJourney saved, List<Map<String, Object?>> phases})>[];
    for (final saved in journeys) {
      final live = saved.key == activeKey
          ? withLiveTimes(saved.journey, liveTrips)
          : saved.journey;
      final phases = phasesFor(
        live,
        liveTrips: saved.key == activeKey ? liveTrips : const {},
      );
      if (phases.isEmpty) continue;
      // Already over (with live times): nothing to show for it.
      if ((phases.last['until'] as int) <= now.millisecondsSinceEpoch) continue;
      trips.add((saved: saved, phases: phases));
    }
    int dep(SavedJourney s) =>
        (s.journey.departure ?? s.journey.plannedDeparture)
            ?.millisecondsSinceEpoch ??
        0;
    trips.sort((a, b) {
      final aActive = a.saved.key == activeKey;
      final bActive = b.saved.key == activeKey;
      if (aActive != bActive) return aActive ? -1 : 1;
      return dep(a.saved).compareTo(dep(b.saved));
    });
    return {
      'v': 1,
      'updated': now.hhmm,
      'words': TripWidgetText.nativeWords,
      'trips': [
        for (final t in trips.take(maxTrips))
          {
            'key': t.saved.key,
            'title': _title(t.saved.journey),
            'day': _day(
              t.saved.journey.departure ?? t.saved.journey.plannedDeparture,
            ),
            'phases': t.phases,
          },
      ],
    };
  }

  /// The phases of one journey, in order. Empty when it has no timed train.
  static List<Map<String, Object?>> phasesFor(
    Journey journey, {
    Map<String, Trip> liveTrips = const {},
  }) {
    final legs = journey.legs.where((l) => !l.isWalking).toList();
    final out = <Map<String, Object?>>[];
    for (var i = 0; i < legs.length; i++) {
      final leg = legs[i];
      final dep = leg.departure ?? leg.plannedDeparture;
      final arr = leg.arrival ?? leg.plannedArrival;
      if (dep == null || arr == null) continue;
      final live = leg.tripId == null ? null : liveTrips[leg.tripId];
      final next = i + 1 < legs.length ? legs[i + 1] : null;
      final line = _line(leg);

      // Before boarding this train: the first one, or the change into it.
      final depPlat = _depPlatform(leg, live);
      out.add({
        'until': dep.millisecondsSinceEpoch,
        'at': dep.millisecondsSinceEpoch,
        'label': i == 0
            ? TripWidgetText.departure
            : TripWidgetText.transferDeparture,
        'clock': dep.hhmm,
        'line': line,
        'platform': depPlat.live,
        'platformChanged': depPlat.changed,
        'delay': _delay(leg.departureDelay, live),
        'cancelled': leg.cancelled,
        'next': null,
        'nextAtRisk': false,
      });

      // On board: count down to the arrival, name the next change.
      final arrPlat = _arrPlatform(leg, live);
      final transfer = next == null ? null : _transfer(leg, next);
      out.add({
        'until': arr.millisecondsSinceEpoch,
        'at': arr.millisecondsSinceEpoch,
        'label': TripWidgetText.arrival(leg.destination.name),
        'clock': arr.hhmm,
        'line': line,
        'platform': arrPlat.live,
        'platformChanged': arrPlat.changed,
        'delay': _delay(leg.arrivalDelay, live),
        'cancelled': leg.cancelled,
        'next': transfer?.text,
        'nextAtRisk': transfer?.atRisk ?? false,
      });
    }
    // A phase's end must never go back in time — a malformed or reversed
    // timetable would make the widget jump between phases.
    final clean = <Map<String, Object?>>[];
    for (final p in out) {
      if (clean.isNotEmpty &&
          (p['until'] as int) < (clean.last['until'] as int)) {
        continue;
      }
      clean.add(p);
    }
    return clean;
  }

  static String _line(JourneyLeg leg) {
    final name = leg.line?.displayName ?? TripWidgetText.defaultLine;
    return '$name → ${leg.destination.name}';
  }

  /// Delay in minutes, only when we really know it: from live data or a
  /// delay the saved trip carries. Null = no claim.
  static int? _delay(int? seconds, Trip? live) {
    if (seconds == null) return live == null ? null : 0;
    return seconds ~/ 60;
  }

  static ({String? live, bool changed}) _depPlatform(
    JourneyLeg leg,
    Trip? trip,
  ) {
    final s = trip == null
        ? null
        : _stopFor(trip, leg.origin.id, leg.origin.name);
    final planned = s?.plannedDeparturePlatform ?? leg.plannedDeparturePlatform;
    final live = s?.departurePlatform ?? leg.departurePlatform ?? planned;
    return (live: _nz(live), changed: _changed(live, planned));
  }

  static ({String? live, bool changed}) _arrPlatform(
    JourneyLeg leg,
    Trip? trip,
  ) {
    final s = trip == null
        ? null
        : _stopFor(trip, leg.destination.id, leg.destination.name);
    final planned = s?.plannedArrivalPlatform ?? leg.plannedArrivalPlatform;
    final live = s?.arrivalPlatform ?? leg.arrivalPlatform ?? planned;
    return (live: _nz(live), changed: _changed(live, planned));
  }

  static bool _changed(String? live, String? planned) =>
      live != null &&
      planned != null &&
      live.isNotEmpty &&
      planned.isNotEmpty &&
      live != planned;

  static String? _nz(String? s) => (s == null || s.isEmpty) ? null : s;

  /// "Umstieg Hannover Hbf · 9 Min", from the live arrival and departure.
  static ({String text, bool atRisk})? _transfer(
    JourneyLeg from,
    JourneyLeg to,
  ) {
    final arr = from.arrival ?? from.plannedArrival;
    final dep = to.departure ?? to.plannedDeparture;
    if (arr == null || dep == null) return null;
    final gap = dep.difference(arr).inMinutes;
    final station = to.origin.name;
    if (to.cancelled) {
      return (text: TripWidgetText.transferCancelled(station), atRisk: true);
    }
    if (gap < 0) {
      return (text: TripWidgetText.transferLate(station, -gap), atRisk: true);
    }
    final atRisk = gap < 3;
    return (text: TripWidgetText.transfer(station, gap), atRisk: atRisk);
  }

  static Stopover? _stopFor(Trip trip, String id, String name) {
    for (final s in trip.stopovers) {
      if (id.isNotEmpty && s.stop.id == id) return s;
    }
    for (final s in trip.stopovers) {
      if (s.stop.name == name) return s;
    }
    return null;
  }

  static String _title(Journey j) =>
      '${j.origin?.name ?? '?'} → ${j.destination?.name ?? '?'}';

  /// "Fr. 12.12." in Berlin time, for a trip a day or more away.
  static String? _day(DateTime? dt) {
    if (dt == null) return null;
    final b = dt.berlin;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${TripWidgetText.weekdays[b.weekday - 1]} '
        '${two(b.day)}.${two(b.month)}.';
  }
}
