import 'package:besser_bahn/models/departure.dart' show TransitLine;
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/providers/journey_search_provider.dart';
import 'package:besser_bahn/screens/connection_search/bike_filter_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Nur geeignete Verbindungen anzeigen" with a bike in the party (#68).
/// Shapes from a live probe (2026-12-09, Frankfurt→Berlin with FAHRRAD):
/// `angebote.fahrradmitnahmeMoeglich` = MOEGLICH / NICHT_MOEGLICH /
/// NICHT_BEWERTBAR; NICHT_MOEGLICH comes without price and with the leg note
/// MDA-REMO-MSG-3006 "Stellplätze nicht reservierbar".

JourneyLeg _leg(BikeCarriage bike) => JourneyLeg(
  origin: Station(id: 'a', name: 'A'),
  destination: Station(id: 'b', name: 'B'),
  line: TransitLine(
    name: 'ICE 1',
    fahrtNr: '1',
    productName: 'ICE',
    product: 'nationalExpress',
  ),
  bike: bike,
);

Journey _j(BikeVerdict v, {BikeCarriage bike = BikeCarriage.none, int h = 9}) =>
    Journey(
      legs: [
        JourneyLeg(
          origin: Station(id: 'a', name: 'A'),
          destination: Station(id: 'b', name: 'B'),
          departure: DateTime(2026, 12, 10, h),
          arrival: DateTime(2026, 12, 10, h + 1),
          line: TransitLine(
            name: 'ICE $h',
            fahrtNr: '$h',
            productName: 'ICE',
            product: 'nationalExpress',
          ),
          bike: bike,
        ),
      ],
      bikeVerdict: v,
    );

void main() {
  group('BikeVerdict.fromVendo', () {
    test('maps the three DB values, anything else is unknown', () {
      expect(BikeVerdict.fromVendo('MOEGLICH'), BikeVerdict.possible);
      expect(BikeVerdict.fromVendo('NICHT_MOEGLICH'), BikeVerdict.notPossible);
      expect(BikeVerdict.fromVendo('NICHT_BEWERTBAR'), BikeVerdict.unknown);
      expect(BikeVerdict.fromVendo(null), BikeVerdict.unknown);
    });
  });

  group('Journey.bikeRefused', () {
    test('only a clear NICHT_MOEGLICH refuses', () {
      expect(_j(BikeVerdict.notPossible).bikeRefused, isTrue);
      expect(_j(BikeVerdict.possible).bikeRefused, isFalse);
      expect(
        _j(BikeVerdict.unknown).bikeRefused,
        isFalse,
        reason: 'no statement must count as allowed',
      );
    });

    test('falls back to the "no spaces" leg note without a verdict', () {
      final bike = BikeCarriage.fromKeys(['FR', BikeCarriage.noSpacesKey]);
      expect(bike.noSpaces, isTrue);
      expect(bike.label, 'Rad: keine Stellplätze');
      expect(Journey(legs: [_leg(bike)]).bikeRefused, isTrue);
      // An explicit MOEGLICH wins over the note.
      expect(_j(BikeVerdict.possible, bike: bike).bikeRefused, isFalse);
    });

    test('survives toJson/fromJson', () {
      final back = Journey.fromJson(_j(BikeVerdict.notPossible).toJson());
      expect(back.bikeVerdict, BikeVerdict.notPossible);
    });
  });

  group('JourneySearchState bike filter', () {
    final result = JourneyResult(
      journeys: [
        _j(BikeVerdict.notPossible, h: 9),
        _j(BikeVerdict.possible, h: 10),
        _j(BikeVerdict.unknown, h: 11),
        _j(BikeVerdict.notPossible, h: 12),
      ],
    );

    test('hides refused connections when a bike is in the party', () {
      final s = JourneySearchState(result: result, bikeInParty: true);
      expect(s.hideBikeRefused, isTrue, reason: 'default on');
      expect(s.sortedJourneys, hasLength(2));
      expect(s.hiddenByBikeCount, 2);
      expect(s.hiddenByBufferCount, 0, reason: 'bike-hidden is not buffer');
    });

    test('does nothing without a bike', () {
      final s = JourneySearchState(result: result);
      expect(s.sortedJourneys, hasLength(4));
      expect(s.hiddenByBikeCount, 0);
      expect(s.bikeRefusedCount, 0);
    });

    test('toggle off shows everything again', () {
      final s = JourneySearchState(
        result: result,
        bikeInParty: true,
      ).copyWith(hideBikeRefused: false);
      expect(s.sortedJourneys, hasLength(4));
      expect(s.hiddenByBikeCount, 0);
      expect(s.bikeRefusedCount, 2);
    });
  });

  test('wording', () {
    expect(
      BikeFilterText.hidden(2),
      '2 Verbindungen ohne Radmitnahme ausgeblendet',
    );
    expect(
      BikeFilterText.hidden(1),
      '1 Verbindung ohne Radmitnahme ausgeblendet',
    );
  });
}
