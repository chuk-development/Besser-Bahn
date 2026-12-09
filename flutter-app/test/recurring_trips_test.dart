import 'package:besser_bahn/core/recurring_trips.dart';
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/library_models.dart';
import 'package:besser_bahn/models/recurring_trip.dart';
import 'package:besser_bahn/services/trip_reminder_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

/// Recurring trips (#123): "jeden Werktag 7:12 Bus 7". Times are German
/// wall-clock (CET in December, +01:00).

DateTime _t(String s) => DateTime.parse(s).toLocal();

Journey _bus(
  String dep, {
  String line = 'Bus 7',
  int? delayMin,
  String? platform = '3',
  String? livePlatform,
  bool cancelled = false,
}) {
  final planned = _t(dep);
  return Journey.fromJson({
    'legs': [
      {
        'origin': {'id': '111', 'name': 'Dorfplatz'},
        'destination': {'id': '222', 'name': 'Bahnhof'},
        'plannedDeparture': planned.toIso8601String(),
        if (delayMin != null)
          'departure': planned
              .add(Duration(minutes: delayMin))
              .toIso8601String(),
        if (delayMin != null) 'departureDelay': delayMin * 60,
        'plannedDeparturePlatform': platform,
        'departurePlatform': livePlatform ?? platform,
        'plannedArrival': planned
            .add(const Duration(minutes: 20))
            .toIso8601String(),
        'line': {'name': line},
        'cancelled': cancelled,
      },
    ],
  });
}

RecurringTrip _trip({
  Set<int> days = RecurringTrip.weekdaySet,
  RecurringNotifyMode mode = RecurringNotifyMode.always,
  int lead = 15,
  String? lookupDate,
  bool lookupFound = false,
  int lookupAtMs = 0,
}) => RecurringTrip(
  id: 'x',
  // Template from a Monday.
  template: _bus('2026-12-07T07:12:00+01:00'),
  weekdays: days,
  leadMinutes: lead,
  mode: mode,
  lookupDate: lookupDate,
  lookupFound: lookupFound,
  lookupAtMs: lookupAtMs,
);

SavedJourney _saved(Journey j, {bool watched = true}) =>
    SavedJourney(journey: j, savedAtMs: 1, watched: watched);

void main() {
  group('days', () {
    test('weekdays skip the weekend', () {
      // Friday evening → next runs Mon 14th …
      final now = _t('2026-12-11T20:00:00+01:00');
      final runs = RecurringTrips.upcomingDepartures(_trip(), now, days: 3);
      expect(runs, [_t('2026-12-14T07:12:00+01:00')]);
    });

    test('a single weekday ("jeden Donnerstag")', () {
      final now = _t('2026-12-07T08:00:00+01:00');
      final runs = RecurringTrips.upcomingDepartures(_trip(days: {4}), now);
      expect(runs.first, _t('2026-12-10T07:12:00+01:00'));
      expect(runs, hasLength(1));
    });

    test('today counts only before departure', () {
      final before = _t('2026-12-09T07:00:00+01:00');
      final after = _t('2026-12-09T07:13:00+01:00');
      expect(
        RecurringTrips.upcomingDepartures(_trip(), before).first,
        _t('2026-12-09T07:12:00+01:00'),
      );
      expect(
        RecurringTrips.upcomingDepartures(_trip(), after).first,
        _t('2026-12-10T07:12:00+01:00'),
      );
    });

    test('keeps German wall-clock across the DST switch', () {
      // Template in winter (CET), run in summer (CEST): still 07:12 local.
      final now = _t('2026-03-30T05:00:00+02:00');
      final run = RecurringTrips.upcomingDepartures(_trip(), now).first;
      expect(run, _t('2026-03-30T07:12:00+02:00'));
    });

    test('labels', () {
      expect(RecurringTrips.patternLabel(RecurringTrip.weekdaySet), 'Werktags');
      expect(RecurringTrips.patternLabel(RecurringTrip.everyDay), 'Täglich');
      expect(RecurringTrips.patternLabel({4}), 'Jeden Donnerstag');
      expect(RecurringTrips.patternLabel({1, 4}), 'Mo, Do');
    });
  });

  group('daily lookup', () {
    final now = _t('2026-12-09T05:00:00+01:00');

    test('due within the window, not before', () {
      expect(
        RecurringTrips.dueLookup(_trip(), now, const []),
        _t('2026-12-09T07:12:00+01:00'),
      );
      expect(
        RecurringTrips.dueLookup(
          _trip(),
          _t('2026-12-09T03:00:00+01:00'),
          const [],
        ),
        isNull,
      );
    });

    test('not due when the run is already saved', () {
      final run = _saved(_bus('2026-12-09T07:12:00+01:00'));
      expect(RecurringTrips.dueLookup(_trip(), now, [run]), isNull);
    });

    test('once per day: a definite answer ends it', () {
      final t = _trip(
        lookupDate: '2026-12-09',
        lookupFound: false,
        lookupAtMs: now.millisecondsSinceEpoch - 3600000,
      );
      expect(RecurringTrips.dueLookup(t, now, const []), isNull);
    });

    test('a failed attempt retries only after a pause', () {
      final recent = _trip(lookupAtMs: now.millisecondsSinceEpoch - 60000);
      expect(RecurringTrips.dueLookup(recent, now, const []), isNull);
      final old = _trip(lookupAtMs: now.millisecondsSinceEpoch - 3600000);
      expect(RecurringTrips.dueLookup(old, now, const []), isNotNull);
    });

    test('paused trips never search', () {
      final t = _trip().copyWith(enabled: false);
      expect(RecurringTrips.dueLookup(t, now, const []), isNull);
    });
  });

  group('match', () {
    final dep = _t('2026-12-09T07:12:00+01:00');

    test('picks the same line at the same minute', () {
      final results = [
        _bus('2026-12-09T07:02:00+01:00'),
        _bus('2026-12-09T07:12:00+01:00', line: 'Bus 9'),
        _bus('2026-12-09T07:12:00+01:00'),
      ];
      expect(RecurringTrips.match(_trip(), results, dep), same(results[2]));
    });

    test('nothing at that minute → null', () {
      final results = [_bus('2026-12-09T07:20:00+01:00')];
      expect(RecurringTrips.match(_trip(), results, dep), isNull);
    });

    test('forJourney finds the trip from any day\'s run', () {
      final t = _trip();
      expect(
        RecurringTrips.forJourney([t], _bus('2026-12-10T07:12:00+01:00')),
        same(t),
      );
      expect(
        RecurringTrips.forJourney([t], _bus('2026-12-10T07:20:00+01:00')),
        isNull,
      );
    });
  });

  group('notifications', () {
    final now = _t('2026-12-09T06:00:00+01:00');
    List<TripReminder> today(List<TripReminder> all) => all
        .where((r) => r.when.isBefore(_t('2026-12-09T08:00:00+01:00')))
        .toList();

    test('always: a ping from the timetable before any lookup', () {
      final r = today(RecurringTrips.plan([_trip()], const [], now));
      expect(r, hasLength(1));
      expect(r.first.when, _t('2026-12-09T06:57:00+01:00'));
      expect(r.first.body, contains('Gleis 3'));
    });

    test('disruption only: silent without data, silent when on time', () {
      final t = _trip(mode: RecurringNotifyMode.disruptionsOnly);
      expect(RecurringTrips.plan([t], const [], now), isEmpty);
      final run = _saved(_bus('2026-12-09T07:12:00+01:00', delayMin: 1));
      expect(today(RecurringTrips.plan([t], [run], now)), isEmpty);
    });

    test('disruption only: delay, platform change, cancellation', () {
      final t = _trip(mode: RecurringNotifyMode.disruptionsOnly);
      final late = _saved(_bus('2026-12-09T07:12:00+01:00', delayMin: 6));
      expect(
        today(RecurringTrips.plan([t], [late], now)).single.title,
        'Bus 7 heute +6 Min',
      );
      final moved = _saved(
        _bus('2026-12-09T07:12:00+01:00', livePlatform: '5'),
      );
      expect(
        today(RecurringTrips.plan([t], [moved], now)).single.title,
        contains('Gleis 5'),
      );
      final gone = _saved(_bus('2026-12-09T07:12:00+01:00', cancelled: true));
      final ping = today(RecurringTrips.plan([t], [gone], now)).single;
      expect(ping.title, startsWith('Fällt aus'));
      expect(ping.tripKey, gone.key);
    });

    test('not in today\'s timetable → told in both modes', () {
      final t = _trip(
        mode: RecurringNotifyMode.disruptionsOnly,
        lookupDate: '2026-12-09',
        lookupFound: false,
      );
      final r = today(RecurringTrips.plan([t], const [], now)).single;
      expect(r.title, contains('nicht im Fahrplan'));
    });

    test('the rider switched the day\'s run off → no ping', () {
      final run = _saved(_bus('2026-12-09T07:12:00+01:00'), watched: false);
      expect(today(RecurringTrips.plan([_trip()], [run], now)), isEmpty);
    });

    test('the standard scheduler leaves the departure pings to us', () {
      final run = _saved(_bus('2026-12-09T07:12:00+01:00'));
      final owned = RecurringTrips.ownedKeys([_trip()], [run], now);
      expect(owned, {run.key});
      final planned = TripReminderScheduler.plan(
        [run],
        leadMinutes: 30,
        departureReminders: true,
        transferAlerts: true,
        arrivalAlert: false,
        arrivalAlarmSound: false,
        extra: RecurringTrips.plan([_trip()], [run], now),
        ownDepartureKeys: owned,
        now: now,
      );
      // Only the recurring ping (15 min), not "In 30 Min" + "Gleich Abfahrt".
      expect(today(planned), hasLength(1));
      expect(today(planned).single.title, 'In 15 Min: Bus 7');
    });
  });

  test('json round trip', () {
    final t = _trip(
      days: {1, 4},
      mode: RecurringNotifyMode.disruptionsOnly,
      lead: 30,
      lookupDate: '2026-12-09',
      lookupFound: true,
      lookupAtMs: 5,
    );
    final back = RecurringTrip.fromJson(t.toJson());
    expect(back.weekdays, {1, 4});
    expect(back.mode, RecurringNotifyMode.disruptionsOnly);
    expect(back.leadMinutes, 30);
    expect(back.lookupDate, '2026-12-09');
    expect(back.lookupFound, isTrue);
    expect(back.template.origin?.id, '111');
  });
}
