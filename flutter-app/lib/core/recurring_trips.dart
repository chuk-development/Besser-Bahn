import 'package:timezone/timezone.dart' as tz;

import '../models/journey.dart';
import '../models/library_models.dart';
import '../models/recurring_trip.dart';
import '../services/trip_reminder_scheduler.dart';
import '../l10n/l10n.dart';
import 'berlin_time.dart';
import 'extensions.dart';

/// Pure logic for recurring trips (#123): which days they run, when the daily
/// lookup is due, which search result is "the same connection", and which
/// notifications to plan. No network, no plugins — the provider does the I/O.
///
/// All day math is in German rail time (Europe/Berlin), like every DB time in
/// the app (#106): "7:12 Bus 7" means 7:12 on the German departure board,
/// also on a phone set to another zone.
class RecurringTrips {
  RecurringTrips._();

  /// How far ahead the daily lookup may run. The search is only worth it when
  /// the run is close enough for DB to know about changes, and one search per
  /// trip per day keeps us far from the /mob rate limit.
  static const Duration lookupWindow = Duration(hours: 3);

  /// After a failed search (network, 429) wait this long before trying again.
  static const Duration retryAfter = Duration(minutes: 20);

  /// How many days ahead reminders are planned (OS-scheduled, offline).
  static const int planDays = 7;

  /// A delay from this many minutes counts as a disruption.
  static const int delayThresholdMinutes = 3;

  /// The template's planned departure (first transit leg), or null.
  static DateTime? templateDeparture(RecurringTrip trip) {
    final first = _transit(trip.template).firstOrNull;
    return first?.plannedDeparture ?? first?.departure;
  }

  /// Planned departure of the run on the Berlin calendar day of [day].
  static DateTime? departureOn(RecurringTrip trip, DateTime day) {
    final tpl = templateDeparture(trip);
    if (tpl == null) return null;
    final t = toBerlin(tpl);
    final d = toBerlin(day);
    final at = tz.TZDateTime(
      t.location,
      d.year,
      d.month,
      d.day,
      t.hour,
      t.minute,
    );
    return DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch);
  }

  /// Berlin date key `yyyy-MM-dd` of [instant].
  static String dayKey(DateTime instant) => instant.isoDate;

  /// Planned departures of the runs from [now] on (not yet departed), up to
  /// [days] calendar days ahead, soonest first.
  static List<DateTime> upcomingDepartures(
    RecurringTrip trip,
    DateTime now, {
    int days = planDays,
  }) {
    if (trip.weekdays.isEmpty) return const [];
    final out = <DateTime>[];
    final today = toBerlin(now);
    for (var i = 0; i <= days; i++) {
      // Noon avoids DST edges when stepping calendar days.
      final day = tz.TZDateTime(
        today.location,
        today.year,
        today.month,
        today.day + i,
        12,
      );
      if (!trip.weekdays.contains(day.weekday)) continue;
      final dep = departureOn(trip, day);
      if (dep != null && dep.isAfter(now)) out.add(dep);
    }
    return out;
  }

  /// The saved trip that IS this run, if any: same start and end station,
  /// same planned departure minute.
  static SavedJourney? savedRun(
    RecurringTrip trip,
    DateTime departure,
    List<SavedJourney> saved,
  ) {
    final origin = trip.template.origin?.id;
    final dest = trip.template.destination?.id;
    for (final s in saved) {
      if (s.journey.origin?.id != origin) continue;
      if (s.journey.destination?.id != dest) continue;
      final dep = _transit(s.journey).firstOrNull?.plannedDeparture;
      if (dep != null && _sameMinute(dep, departure)) return s;
    }
    return null;
  }

  /// The run the daily lookup should search for right now, or null.
  ///
  /// Due when the next run departs within [lookupWindow], is not already in
  /// the library, and was not already looked up today (a failed attempt may
  /// retry after [retryAfter]).
  static DateTime? dueLookup(
    RecurringTrip trip,
    DateTime now,
    List<SavedJourney> saved,
  ) {
    if (!trip.enabled) return null;
    for (final dep in upcomingDepartures(trip, now, days: 1)) {
      if (dep.difference(now) > lookupWindow) return null;
      if (savedRun(trip, dep, saved) != null) continue;
      // A definite answer for that day (found, or not in the timetable) ends
      // the lookup. Found but no longer saved = the rider removed it: respect
      // that, do not save it again.
      if (trip.lookupDate == dayKey(dep)) continue;
      // Any attempt (also a failed one) throttles the next.
      if (trip.lookupAtMs > 0) {
        final last = DateTime.fromMillisecondsSinceEpoch(trip.lookupAtMs);
        if (now.difference(last) < retryAfter) return null;
      }
      return dep;
    }
    return null;
  }

  /// Picks today's run of [trip] from search [results]: the connection with
  /// the template's lines at the [departure] minute. A changed line name
  /// (timetable change) still matches when start time and first line agree.
  static Journey? match(
    RecurringTrip trip,
    List<Journey> results,
    DateTime departure,
  ) {
    final wanted = lineSignature(trip.template);
    final origin = trip.template.origin?.id;
    Journey? loose;
    for (final j in results) {
      final first = _transit(j).firstOrNull;
      final dep = first?.plannedDeparture ?? first?.departure;
      if (dep == null || !_sameMinute(dep, departure)) continue;
      if (origin != null && origin.isNotEmpty && j.origin?.id != origin) {
        continue;
      }
      final lines = lineSignature(j);
      if (_listEquals(lines, wanted)) return j;
      if (lines.isNotEmpty &&
          wanted.isNotEmpty &&
          lines.first == wanted.first) {
        loose ??= j;
      }
    }
    return loose;
  }

  /// The recurring trip [journey] belongs to (template or any day's run):
  /// same stations, same lines, same Berlin departure time of day.
  static RecurringTrip? forJourney(List<RecurringTrip> trips, Journey journey) {
    final first = _transit(journey).firstOrNull;
    final dep = first?.plannedDeparture ?? first?.departure;
    if (dep == null) return null;
    final b = toBerlin(dep);
    final lines = lineSignature(journey);
    for (final t in trips) {
      if (t.template.origin?.id != journey.origin?.id) continue;
      if (t.template.destination?.id != journey.destination?.id) continue;
      final tpl = templateDeparture(t);
      if (tpl == null) continue;
      final tb = toBerlin(tpl);
      if (tb.hour != b.hour || tb.minute != b.minute) continue;
      if (!_listEquals(lineSignature(t.template), lines)) continue;
      return t;
    }
    return null;
  }

  /// The normalised line names of the transit legs, in order.
  static List<String> lineSignature(Journey j) => [
    for (final l in _transit(j))
      (l.line?.displayName ?? '').toLowerCase().replaceAll(RegExp(r'\s+'), ''),
  ];

  /// Short label like "Bus 7 · 07:12" for lists and notifications.
  static String lineLabel(RecurringTrip trip) {
    final names = _transit(trip.template)
        .map((l) => l.line?.displayName)
        .whereType<String>()
        .where((n) => n.isNotEmpty)
        .toList();
    if (names.isEmpty) return tr('Verbindung');
    return names.length == 1
        ? names.first
        : '${names.first} +${names.length - 1}';
  }

  /// Human pattern text: "Werktags", "Täglich", "Mo, Do".
  static String patternLabel(Set<int> weekdays) {
    if (weekdays.length == 7) return tr('Täglich');
    if (weekdays.length == 5 &&
        weekdays.containsAll(RecurringTrip.weekdaySet)) {
      return tr('Werktags');
    }
    if (weekdays.length == 2 && weekdays.containsAll({6, 7})) {
      return tr('Am Wochenende');
    }
    if (weekdays.length == 1) {
      return tr('Jeden {weekday}', {'weekday': weekdayLong[weekdays.first]});
    }
    final sorted = weekdays.toList()..sort();
    return sorted.map((d) => weekdayShort[d]).join(', ');
  }

  static Map<int, String> get weekdayShort => {
    1: tr('Mo'),
    2: tr('Di'),
    3: tr('Mi'),
    4: tr('Do'),
    5: tr('Fr'),
    6: tr('Sa'),
    7: tr('So'),
  };

  static Map<int, String> get weekdayLong => {
    1: tr('Montag'),
    2: tr('Dienstag'),
    3: tr('Mittwoch'),
    4: tr('Donnerstag'),
    5: tr('Freitag'),
    6: tr('Samstag'),
    7: tr('Sonntag'),
  };

  /// Keys of saved trips that are runs of an enabled recurring trip. The
  /// standard scheduler leaves their departure pings to [plan], so the rider
  /// does not get "In 30 Min" and "In 10 Min" for the same bus.
  static Set<String> ownedKeys(
    List<RecurringTrip> trips,
    List<SavedJourney> saved,
    DateTime now,
  ) {
    final out = <String>{};
    for (final t in trips.where((t) => t.enabled)) {
      for (final dep in upcomingDepartures(t, now)) {
        final run = savedRun(t, dep, saved);
        if (run != null) out.add(run.key);
      }
    }
    return out;
  }

  /// The daily pings for all recurring trips, planned offline.
  ///
  /// Per run:
  ///  - run saved (looked up): use its data. Cancelled / delayed / platform
  ///    changed → a disruption ping in both modes; otherwise a plain ping only
  ///    in [RecurringNotifyMode.always], with the platform.
  ///  - looked up and not found: "fährt heute nicht?" in both modes.
  ///  - not looked up yet: [RecurringNotifyMode.always] gets a ping from the
  ///    timetable (planned platform). Disruption-only cannot know yet → none.
  ///
  /// Times are always planned departure − lead: the rider leaves home at a
  /// fixed time, the text carries the delay.
  static List<TripReminder> plan(
    List<RecurringTrip> trips,
    List<SavedJourney> saved,
    DateTime now,
  ) {
    final out = <TripReminder>[];
    for (final trip in trips.where((t) => t.enabled)) {
      final runs = upcomingDepartures(trip, now);
      for (final dep in runs) {
        final when = dep.subtract(Duration(minutes: trip.leadMinutes));
        if (!when.isAfter(now)) continue;
        final r = _reminderFor(trip, dep, when, saved);
        if (r != null) out.add(r);
      }
    }
    out.sort((a, b) => a.when.compareTo(b.when));
    return out;
  }

  static TripReminder? _reminderFor(
    RecurringTrip trip,
    DateTime dep,
    DateTime when,
    List<SavedJourney> saved,
  ) {
    final line = lineLabel(trip);
    final origin = trip.template.origin?.name ?? '';
    final run = savedRun(trip, dep, saved);
    final lead = trip.leadMinutes;

    // The rider switched this day's run off (bell in the Reiseplan).
    if (run != null && !run.watched) return null;

    if (run != null) {
      final leg = _transit(run.journey).first;
      final plat = leg.departurePlatform ?? leg.plannedDeparturePlatform;
      final platText = plat != null
          ? tr(' · Gleis {platform}', {'platform': plat})
          : '';
      final delay = leg.departureDelayMinutes;
      final live = leg.departure;
      if (run.journey.hasCancelledLeg) {
        return TripReminder(
          when: when,
          title: tr('Fällt aus: {line} {time}', {
            'line': line,
            'time': dep.hhmm,
          }),
          body: tr(
            'Deine Verbindung ab {origin} fällt heute aus. Tippe für Ersatz.',
            {'origin': origin},
          ),
          tripKey: run.key,
        );
      }
      final disrupted =
          delay >= delayThresholdMinutes ||
          leg.hasDeparturePlatformChange ||
          run.journey.legs.any((l) => l.partiallyCancelled);
      if (!disrupted && trip.mode == RecurringNotifyMode.disruptionsOnly) {
        return null;
      }
      final String title;
      if (leg.hasDeparturePlatformChange) {
        title = tr('Gleiswechsel: {line} jetzt Gleis {platform}', {
          'line': line,
          'platform': plat,
        });
      } else if (delay >= delayThresholdMinutes) {
        title = tr('{line} heute +{n} Min', {'line': line, 'n': delay});
      } else {
        title = tr('In {n} Min: {line}', {'n': lead, 'line': line});
      }
      final liveText = (delay > 0 && live != null)
          ? tr(' (heute {time})', {'time': live.hhmm})
          : '';
      return TripReminder(
        when: when,
        title: title,
        body:
            '${tr('ab {origin} um {time}', {'origin': origin, 'time': dep.hhmm})}'
            '$liveText$platText.',
        tripKey: run.key,
      );
    }

    if (trip.lookupDate == dayKey(dep) && !trip.lookupFound) {
      return TripReminder(
        when: when,
        title: tr('{line} {time} nicht im Fahrplan', {
          'line': line,
          'time': dep.hhmm,
        }),
        body: tr(
          'Heute keine passende Verbindung ab {origin} gefunden. Bitte prüfen.',
          {'origin': origin},
        ),
      );
    }

    if (trip.mode == RecurringNotifyMode.always) {
      final leg = _transit(trip.template).first;
      final plat = leg.plannedDeparturePlatform ?? leg.departurePlatform;
      return TripReminder(
        when: when,
        title: tr('In {n} Min: {line}', {'n': lead, 'line': line}),
        body: [
          tr('ab {origin} um {time}', {'origin': origin, 'time': dep.hhmm}),
          if (plat != null)
            tr(' · Gleis {platform} (laut Plan)', {'platform': plat}),
          '.',
        ].join(),
      );
    }
    return null;
  }

  static List<JourneyLeg> _transit(Journey j) =>
      j.legs.where((l) => !l.isWalking).toList();

  static bool _sameMinute(DateTime a, DateTime b) =>
      a.difference(b).inSeconds.abs() < 60;

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
