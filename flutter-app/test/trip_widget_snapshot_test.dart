import 'package:besser_bahn/models/departure.dart' show TransitLine;
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/library_models.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/models/trip.dart';
import 'package:besser_bahn/services/trip_widget_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

/// Home-screen widget snapshot (#65): Köln → Hannover → Berlin with one change.

const _koeln = Station(id: '8000207', name: 'Köln Hbf');
const _hannover = Station(id: '8000152', name: 'Hannover Hbf');
const _berlin = Station(id: '8011160', name: 'Berlin Hbf');

TransitLine _ice(String nr) => TransitLine(
  name: 'ICE $nr',
  fahrtNr: nr,
  productName: 'ICE',
  product: 'nationalExpress',
);

DateTime _at(int h, int m, {int day = 10}) => DateTime(2026, 12, day, h, m);

Journey _journey({int day = 10}) => Journey(
  legs: [
    JourneyLeg(
      tripId: 'zl-1',
      origin: _koeln,
      destination: _hannover,
      plannedDeparture: _at(10, 0, day: day),
      departure: _at(10, 0, day: day),
      plannedArrival: _at(12, 40, day: day),
      arrival: _at(12, 40, day: day),
      plannedDeparturePlatform: '4',
      departurePlatform: '4',
      plannedArrivalPlatform: '7',
      line: _ice('623'),
    ),
    JourneyLeg(origin: _hannover, destination: _hannover, isWalking: true),
    JourneyLeg(
      tripId: 'zl-2',
      origin: _hannover,
      destination: _berlin,
      plannedDeparture: _at(12, 52, day: day),
      departure: _at(12, 52, day: day),
      plannedArrival: _at(14, 30, day: day),
      arrival: _at(14, 30, day: day),
      plannedDeparturePlatform: '8',
      line: _ice('1013'),
    ),
  ],
);

SavedJourney _saved(Journey j) => SavedJourney(journey: j, savedAtMs: 0);

int _ms(DateTime d) => d.millisecondsSinceEpoch;

void main() {
  test('a two-train trip becomes four phases in order', () {
    final phases = TripWidgetSnapshot.phasesFor(_journey());
    expect(phases.map((p) => p['label']), [
      'Abfahrt',
      'Ankunft Hannover Hbf',
      'Umstieg · Abfahrt',
      'Ankunft Berlin Hbf',
    ]);
    expect(phases.map((p) => p['until']), [
      _ms(_at(10, 0)),
      _ms(_at(12, 40)),
      _ms(_at(12, 52)),
      _ms(_at(14, 30)),
    ]);
    // Before departure: the boarding platform and the line.
    expect(phases[0]['platform'], '4');
    expect(phases[0]['line'], 'ICE 623 → Hannover Hbf');
    // On board: the next change and the time it leaves.
    expect(phases[1]['next'], 'Umstieg Hannover Hbf · 12 Min');
    expect(phases[1]['nextAtRisk'], isFalse);
    // Changing trains: counts down to the next departure, its platform.
    expect(phases[2]['at'], _ms(_at(12, 52)));
    expect(phases[2]['platform'], '8');
    expect(phases[3]['next'], isNull);
    // No live data: no delay claim at all.
    expect(phases[0]['delay'], isNull);
  });

  test(
    'live run: delay, new platform, and a transfer that no longer holds',
    () {
      final live = Trip(
        id: 'zl-1',
        line: _ice('623'),
        direction: 'Hannover Hbf',
        origin: _koeln,
        destination: _hannover,
        stopovers: [
          Stopover(
            stop: _koeln,
            departure: _at(10, 5),
            plannedDeparture: _at(10, 0),
            departureDelay: 300,
            departurePlatform: '6',
            plannedDeparturePlatform: '4',
          ),
          Stopover(
            stop: _hannover,
            arrival: _at(12, 55),
            plannedArrival: _at(12, 40),
            arrivalDelay: 15 * 60,
            arrivalPlatform: '7',
            plannedArrivalPlatform: '7',
          ),
        ],
      );
      final saved = _saved(_journey());
      final snap = TripWidgetSnapshot.build(
        journeys: [saved],
        now: _at(9, 50),
        activeKey: saved.key,
        liveTrips: {'zl-1': live},
      );
      final trips = snap['trips'] as List;
      final phases = (trips.single as Map)['phases'] as List;
      final before = phases[0] as Map;
      expect(before['until'], _ms(_at(10, 5)));
      expect(before['delay'], 5);
      expect(before['platform'], '6');
      expect(before['platformChanged'], isTrue);
      final onBoard = phases[1] as Map;
      expect(onBoard['delay'], 15);
      expect(onBoard['nextAtRisk'], isTrue);
      expect(
        onBoard['next'],
        'Anschluss in Hannover Hbf gefährdet · 3 Min zu spät',
      );
    },
  );

  test('finished trips drop out, the active one goes first, at most three', () {
    final past = _saved(_journey(day: 9));
    final tomorrow = _saved(_journey(day: 11));
    final today = _saved(_journey());
    final later = [for (var d = 12; d < 16; d++) _saved(_journey(day: d))];
    final snap = TripWidgetSnapshot.build(
      journeys: [past, tomorrow, ...later, today],
      now: _at(9, 0),
      activeKey: tomorrow.key,
    );
    final keys = [for (final t in snap['trips'] as List) (t as Map)['key']];
    expect(keys, [tomorrow.key, today.key, later.first.key]);
    final first = (snap['trips'] as List).first as Map;
    expect(first['title'], 'Köln Hbf → Berlin Hbf');
    expect(first['day'], 'Fr. 11.12.');
  });

  test(
    'no trips: an empty list the widget shows as "Keine anstehende Reise"',
    () {
      final snap = TripWidgetSnapshot.build(journeys: const [], now: _at(9, 0));
      expect(snap['trips'], isEmpty);
      expect(snap['v'], 1);
    },
  );
}
