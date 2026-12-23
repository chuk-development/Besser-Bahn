import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/library_models.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/providers/library_provider.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 23, 18);

SavedJourney _trip(Duration ago) {
  final arrival = _now.subtract(ago);
  final departure = arrival.subtract(const Duration(hours: 1));
  return SavedJourney(
    savedAtMs: 0,
    journey: Journey(
      legs: [
        JourneyLeg(
          origin: const Station(id: 'A', name: 'A'),
          destination: const Station(id: 'B', name: 'B'),
          plannedDeparture: departure,
          departure: departure,
          plannedArrival: arrival,
          arrival: arrival,
        ),
      ],
    ),
  );
}

void main() {
  test('trips of the last weeks stay under Vergangene Reisen (#135)', () {
    final trips = [
      for (var week = 0; week < 10; week++) _trip(Duration(days: 7 * week + 1)),
    ];
    expect(keepRecentJourneys(trips, now: _now), hasLength(10));
  });

  test('a trip older than a year goes, one still ahead always stays', () {
    final ahead = _trip(const Duration(days: -3));
    final old = _trip(const Duration(days: 366));
    expect(keepRecentJourneys([old, ahead], now: _now), [ahead]);
  });

  test('past the cap the oldest go, the order stays', () {
    final trips = [
      for (var i = kMaxPastJourneys + 5; i > 0; i--) _trip(Duration(hours: i)),
    ];
    expect(keepRecentJourneys(trips, now: _now), trips.sublist(5));
  });
}
