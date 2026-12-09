import 'package:besser_bahn/core/a11y_labels.dart';
import 'package:besser_bahn/models/journey.dart' show OccupancyLevel;
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';

/// The words behind the screen-reader sentences (#74): units spelled out,
/// singular and plural right, nothing TalkBack reads as a symbol name.
void main() {
  test('durations are spoken in words, singular and plural', () {
    expect(spokenDuration(1), '1 Minute');
    expect(spokenDuration(5), '5 Minuten');
    expect(spokenDuration(60), '1 Stunde');
    expect(spokenDuration(61), '1 Stunde 1 Minute');
    expect(spokenDuration(146), '2 Stunden 26 Minuten');
  });

  test('a delay under a minute is not worth saying', () {
    expect(spokenDelay(null), isNull);
    expect(spokenDelay(0), isNull);
    expect(spokenDelay(45), isNull);
    expect(spokenDelay(300), '5 Minuten Verspätung');
  });

  test('a platform change names both tracks', () {
    expect(spokenPlatform('5', null), 'Gleis 5');
    expect(spokenPlatform('5', '5'), 'Gleis 5');
    expect(spokenPlatform('5', '7'), 'Gleis 5, geändert von Gleis 7');
  });

  test('prices are spoken with a comma and the word Euro', () {
    expect(spokenEuro(39.99), '39,99 Euro');
    expect(spokenEuro(9), '9,00 Euro');
  });

  group('stop row', () {
    const hh = Station(id: '8002549', name: 'Hamburg Hbf');
    // A UTC stamp: hhmm prints Berlin time (UTC+1 in December), whatever
    // zone the test machine runs in.
    final t = DateTime.utc(2026, 12, 10, 10, 20);

    test('alighting stop says arrival, delay and the moved platform', () {
      final s = Stopover(
        stop: hh,
        plannedArrival: t,
        arrivalDelay: 180,
        arrivalPlatform: '5',
        plannedArrivalPlatform: '7',
      );
      expect(
        stopRowLabel(s, arrivalPrimary: true),
        'Hamburg Hbf, an 11:20, 3 Minuten Verspätung, '
        'Gleis 5, geändert von Gleis 7',
      );
    });

    test('a dwelling stop says both times', () {
      final s = Stopover(
        stop: hh,
        plannedArrival: t,
        plannedDeparture: t.add(const Duration(minutes: 2)),
      );
      expect(
        stopRowLabel(s, showAnAb: true),
        'Hamburg Hbf, an 11:20, ab 11:22',
      );
    });

    test('a cancelled stop and the stop rules are spoken', () {
      expect(
        stopRowLabel(Stopover(stop: hh, plannedDeparture: t, cancelled: true)),
        'Hamburg Hbf, Halt fällt aus, ab 11:20',
      );
      expect(
        stopRowLabel(
          Stopover(
            stop: hh,
            plannedDeparture: t,
            noBoarding: true,
            occupancy: OccupancyLevel.high,
          ),
        ),
        'Hamburg Hbf, ab 11:20, Hält nur zum Aussteigen, Auslastung hoch',
      );
    });
  });
}
