import 'package:besser_bahn/models/departure.dart' show TransitLine;
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/library_models.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/models/trip.dart';
import 'package:besser_bahn/providers/live_trip_provider.dart';
import 'package:besser_bahn/services/trip_reminder_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

/// #129, 2026-12-09: RE1 München Hbf → Ingolstadt, planned 17:04, live 17:14.
/// "Gleich Abfahrt: 17:04" rang at 16:59 and the exit alarm used the planned
/// arrival — the reminders were planned from the saved timetable only.

const _muc = Station(id: '8000261', name: 'München Hbf', locationId: 'm');
const _ing = Station(id: '8000183', name: 'Ingolstadt Hbf', locationId: 'i');
const _re1 = TransitLine(
  name: 'RE 1',
  fahrtNr: '4001',
  productName: 'RE',
  product: 'regional',
);

DateTime _at(int h, int m) => DateTime(2026, 12, 9, h, m);

final _saved = Journey(
  legs: [
    JourneyLeg(
      tripId: 'zl-re1',
      origin: _muc,
      destination: _ing,
      departure: _at(17, 4),
      plannedDeparture: _at(17, 4),
      departurePlatform: '24',
      arrival: _at(17, 52),
      plannedArrival: _at(17, 52),
      line: _re1,
    ),
  ],
);

final _live = Trip(
  id: 'zl-re1',
  line: _re1,
  direction: 'Nürnberg Hbf',
  origin: _muc,
  destination: _ing,
  stopovers: [
    Stopover(
      stop: _muc,
      departure: _at(17, 14),
      plannedDeparture: _at(17, 4),
      departureDelay: 600,
      departurePlatform: '23',
    ),
    Stopover(
      stop: _ing,
      arrival: _at(18, 2),
      plannedArrival: _at(17, 52),
      arrivalDelay: 600,
    ),
  ],
);

List<TripReminder> _plan(
  Journey j, {
  required DateTime now,
  Set<String> fired = const {},
}) => TripReminderScheduler.plan(
  [SavedJourney(journey: j, savedAtMs: 0)],
  leadMinutes: 15,
  departureReminders: true,
  transferAlerts: true,
  arrivalAlert: true,
  arrivalAlarmSound: false,
  now: now,
  alreadyFired: fired,
);

void main() {
  test('with the live run, the pings move with the delay', () {
    final pings = _plan(
      withLiveTimes(_saved, {'zl-re1': _live}),
      now: _at(16, 40),
    );
    final board = pings.firstWhere((r) => r.title.startsWith('Gleich Abfahrt'));
    expect(board.when, _at(17, 9));
    expect(board.body, contains('17:14 (+10)'));
    expect(board.body, contains('Gleis 23'), reason: 'live platform');

    final exit = pings.firstWhere(
      (r) => r.title.startsWith('Gleich aussteigen'),
    );
    expect(exit.when, _at(17, 57));
    expect(exit.body, contains('18:02'));
  });

  test('without live data the timetable is used, as before', () {
    final pings = _plan(_saved, now: _at(16, 40));
    final board = pings.firstWhere((r) => r.title.startsWith('Gleich Abfahrt'));
    expect(board.when, _at(16, 59));
    expect(board.body, isNot(contains('(+')));
  });

  test(
    'a ping that already rang does not ring again once the delay moves it',
    () {
      // "Gleich Abfahrt" rang at 16:59 (timetable). At 17:00 the tracker reports
      // +10: the same ping would now be due at 17:09 — it must not come twice.
      final first = _plan(_saved, now: _at(16, 40));
      final board = first.firstWhere(
        (r) => r.title.startsWith('Gleich Abfahrt'),
      );
      final again = _plan(
        withLiveTimes(_saved, {'zl-re1': _live}),
        now: _at(17, 0),
        fired: {board.slot},
      );
      expect(again.where((r) => r.title.startsWith('Gleich Abfahrt')), isEmpty);
      expect(
        again.where((r) => r.title.startsWith('Gleich aussteigen')),
        hasLength(1),
        reason: 'the other pings still come, at the live times',
      );
    },
  );

  group('short rides are not bombarded (#139)', () {
    // Bus 411, 18:04 to 18:08.
    SavedJourney ride(int minutes) => SavedJourney(
      savedAtMs: 0,
      journey: Journey(
        legs: [
          JourneyLeg(
            origin: _muc,
            destination: _ing,
            departure: _at(18, 4),
            arrival: _at(18, 4 + minutes),
            line: _re1,
          ),
        ],
      ),
    );
    List<(String, DateTime)> pings(int minutes, {bool notice = true}) => [
      for (final r in TripReminderScheduler.plan(
        [ride(minutes)],
        leadMinutes: 30,
        departureReminders: false,
        transferAlerts: false,
        arrivalAlert: true,
        arrivalAlarmSound: false,
        arrivalNotice: notice,
        now: _at(17, 0),
      ))
        (r.slot.split('|').last, r.when),
    ];

    test('nothing about arriving rings before the bus has left', () {
      expect(pings(4), [('exit', _at(18, 6))]);
      expect(pings(8), [('exit', _at(18, 7))]);
      expect(pings(1), isEmpty);
    });

    test('a normal ride keeps both, or only the last one if asked', () {
      expect(pings(40), [('arrive', _at(18, 34)), ('exit', _at(18, 39))]);
      expect(pings(40, notice: false), [('exit', _at(18, 39))]);
    });
  });
}
