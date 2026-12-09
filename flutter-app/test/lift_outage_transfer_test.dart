import 'package:besser_bahn/core/lift_outage_transfer.dart';
import 'package:besser_bahn/models/departure.dart' show TransitLine;
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/models/transfer_profile.dart';
import 'package:besser_bahn/providers/journey_search_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Broken lift at a transfer (#73): more slack, or another station.

Station _s(String id, String name) => Station(id: id, name: name);

final _kiel = _s('8000199', 'Kiel Hbf');
final _hh = _s('8002549', 'Hamburg Hbf');
final _hhS = _s('', 'Hamburg Hbf (S)');
final _h = _s('8000152', 'Hannover Hbf');
final _b = _s('8011160', 'Berlin Hbf');

JourneyLeg _train(Station a, Station b, int h) => JourneyLeg(
  origin: a,
  destination: b,
  departure: DateTime(2026, 12, 10, h),
  arrival: DateTime(2026, 12, 10, h, 50),
  line: TransitLine(
    name: 'RE $h',
    fahrtNr: '$h',
    productName: 'RE',
    product: 'regional',
  ),
);

JourneyLeg _walk(Station a, Station b) =>
    JourneyLeg(origin: a, destination: b, isWalking: true);

/// search() and loadLater() without the network: the first window only
/// changes at Hamburg, the "Später" page has one via Hannover.
class _FakeSearch extends JourneySearchNotifier {
  int searches = 0;
  int laters = 0;

  @override
  Future<void> search({String? fromText, String? toText}) async {
    searches++;
    state = state.copyWith(
      result: JourneyResult(
        journeys: [
          Journey(legs: [_train(_kiel, _hh, 9), _train(_hh, _b, 10)]),
        ],
        laterRef: 'later',
      ),
    );
  }

  @override
  Future<void> loadLater() async {
    laters++;
    state = state.copyWith(
      result: JourneyResult(
        journeys: [
          ...state.result!.journeys,
          Journey(legs: [_train(_kiel, _h, 10), _train(_h, _b, 12)]),
        ],
      ),
    );
  }
}

void main() {
  group('researchForLiftOutage', () {
    test('more time: raises minUmstiegsdauer, keeps the route', () async {
      final fake = _FakeSearch();
      final c = ProviderContainer(
        overrides: [journeySearchProvider.overrideWith(() => fake)],
      );
      addTearDown(c.dispose);
      c.read(journeySearchProvider);
      await fake.researchForLiftOutage(
        from: _kiel,
        to: _b,
        at: DateTime(2026, 12, 10, 9),
        minTransferMinutes: 25,
      );
      final s = c.read(journeySearchProvider);
      expect(s.options.minTransferMinutes, 25);
      expect(s.from, _kiel);
      expect(s.isArrival, isFalse);
      expect(s.avoidTransferAt, isNull);
      expect(fake.laters, 0);
    });

    test('other station: filters and pages later once when empty', () async {
      final fake = _FakeSearch();
      final c = ProviderContainer(
        overrides: [journeySearchProvider.overrideWith(() => fake)],
      );
      addTearDown(c.dispose);
      c.read(journeySearchProvider);
      await fake.researchForLiftOutage(
        from: _kiel,
        to: _b,
        avoidTransferAt: _hh,
      );
      final s = c.read(journeySearchProvider);
      expect(fake.laters, 1);
      expect(s.sortedJourneys, hasLength(1));
      expect(s.hiddenByAvoidCount, 1);
      expect(s.options.minTransferMinutes, isNull);
    });

    test('a new start drops the filter', () {
      final fake = _FakeSearch();
      final c = ProviderContainer(
        overrides: [journeySearchProvider.overrideWith(() => fake)],
      );
      addTearDown(c.dispose);
      c.read(journeySearchProvider);
      fake.state = fake.state.copyWith(avoidTransferAt: _hh);
      fake.setFrom(_h);
      expect(c.read(journeySearchProvider).avoidTransferAt, isNull);
    });
  });

  group('profiles and thresholds', () {
    test('only lift-dependent profiles count', () {
      expect(dependsOnLift(TransferProfile.accessible), isTrue);
      expect(dependsOnLift(TransferProfile.child), isTrue);
      expect(dependsOnLift(TransferProfile.bike), isTrue);
      expect(dependsOnLift(TransferProfile.normal), isFalse);
      expect(dependsOnLift(TransferProfile.luggage), isFalse);
    });

    test('a broken lift adds 10 min to the profile minimum', () {
      expect(liftOutageTransferMinutes(TransferProfile.accessible), 25);
      expect(liftOutageTransferMinutes(TransferProfile.child), 22);
      expect(liftOutageTransferMinutes(TransferProfile.bike), 22);
    });

    test('risky below the raised threshold, never on the same platform', () {
      const p = TransferProfile.accessible;
      expect(liftOutageRisky(gapMinutes: 18, profile: p), isTrue);
      expect(liftOutageRisky(gapMinutes: 25, profile: p), isFalse);
      expect(
        liftOutageRisky(gapMinutes: 5, profile: p, samePlatform: true),
        isFalse,
      );
      expect(liftOutageRisky(gapMinutes: null, profile: p), isFalse);
      expect(
        liftOutageRisky(gapMinutes: 3, profile: TransferProfile.normal),
        isFalse,
        reason: 'no lift needed, no extra request, no warning',
      );
    });
  });

  group('changesAt', () {
    final viaHh = Journey(
      legs: [_train(_kiel, _hh, 9), _walk(_hh, _hhS), _train(_hhS, _b, 10)],
    );
    final viaH = Journey(legs: [_train(_kiel, _h, 9), _train(_h, _b, 11)]);
    final direct = Journey(legs: [_train(_kiel, _b, 9)]);

    test('a change there counts, by id or by base name', () {
      expect(changesAt(viaHh, _hh), isTrue);
      expect(changesAt(viaHh, _s('', 'Hamburg Hbf')), isTrue);
      expect(changesAt(viaH, _hh), isFalse);
    });

    test('start, end and passing through are not a change', () {
      expect(changesAt(direct, _kiel), isFalse);
      expect(changesAt(direct, _b), isFalse);
      expect(changesAt(viaH, _kiel), isFalse);
    });
  });

  group('JourneySearchState avoid filter', () {
    final result = JourneyResult(
      journeys: [
        Journey(legs: [_train(_kiel, _hh, 9), _train(_hh, _b, 10)]),
        Journey(legs: [_train(_kiel, _h, 10), _train(_h, _b, 12)]),
        Journey(legs: [_train(_kiel, _b, 11)]),
      ],
    );

    test('hides connections that change at the station', () {
      final s = JourneySearchState(result: result, avoidTransferAt: _hh);
      expect(s.sortedJourneys, hasLength(2));
      expect(s.hiddenByAvoidCount, 1);
      expect(s.hiddenByBufferCount, 0);
    });

    test('clearing brings them back', () {
      final s = JourneySearchState(
        result: result,
        avoidTransferAt: _hh,
      ).copyWith(clearAvoidTransferAt: true);
      expect(s.sortedJourneys, hasLength(3));
      expect(s.hiddenByAvoidCount, 0);
    });
  });

  test('wording', () {
    expect(
      LiftOutageText.avoidNotice('Hamburg Hbf', 2),
      'Ohne Umstieg in Hamburg Hbf · 2 ausgeblendet',
    );
    expect(LiftOutageText.risky(25), 'mit Aufzugsausfall unter 25 min knapp');
  });
}
