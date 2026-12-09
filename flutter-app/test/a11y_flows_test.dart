import 'package:besser_bahn/models/departure.dart';
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/journey_prediction.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/providers/journey_search_provider.dart';
import 'package:besser_bahn/providers/service_providers.dart';
import 'package:besser_bahn/models/trip.dart';
import 'package:besser_bahn/screens/connection_search/connection_detail_screen.dart';
import 'package:besser_bahn/screens/connection_search/connection_search_screen.dart';
import 'package:besser_bahn/screens/connection_search/widgets/journey_card.dart';
import 'package:besser_bahn/screens/departure_board/departure_board_screen.dart';
import 'package:besser_bahn/services/hafas_service.dart';
import 'package:besser_bahn/services/prediction_service.dart';
import 'package:besser_bahn/theme/app_theme.dart';
import 'package:besser_bahn/widgets/trip_progress_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Screen-reader checks on the main flows (#74): each result row is ONE node
/// with ONE sentence, and the screens pass Flutter's accessibility guidelines
/// (48 dp touch targets, every tappable thing named, readable contrast). A
/// refactor that splits a card back into loose fragments or squeezes a button
/// is invisible on screen; these tests are what notices.

const _kiel = Station(id: '8000199', name: 'Kiel Hbf');
const _hamburg = Station(id: '8002549', name: 'Hamburg Hbf');
const _berlin = Station(id: '8011160', name: 'Berlin Hbf');

/// Tomorrow 10:04 — never in the past, so no progress fill and no
/// "abgefahren" state leaks into the labels.
final _dep = DateTime.now()
    .add(const Duration(days: 1))
    .copyWith(hour: 10, minute: 4, second: 0, millisecond: 0, microsecond: 0);

TransitLine _line(String name, String product) =>
    TransitLine(name: name, fahrtNr: '1', productName: product, product: '');

Journey _journey({bool cancelled = false, DateTime? start}) {
  final dep = start ?? _dep;
  return Journey(
    refreshToken: 'a11y',
    price: const JourneyPrice(amount: 39.99, currency: 'EUR'),
    legs: [
      JourneyLeg(
        tripId: 't1',
        origin: _kiel,
        destination: _hamburg,
        stopovers: [
          LegStopover(stop: _kiel, departure: dep),
          LegStopover(
            stop: _hamburg,
            arrival: dep.add(const Duration(hours: 1, minutes: 16)),
          ),
        ],
        plannedDeparture: dep,
        departure: dep.add(const Duration(minutes: 5)),
        departureDelay: 300,
        departurePlatform: '7',
        plannedDeparturePlatform: '7',
        plannedArrival: dep.add(const Duration(hours: 1, minutes: 16)),
        arrival: dep.add(const Duration(hours: 1, minutes: 16)),
        line: _line('RE 70', 'RE'),
        cancelled: cancelled,
      ),
      JourneyLeg(
        tripId: 't2',
        origin: _hamburg,
        destination: _berlin,
        stopovers: [
          LegStopover(
            stop: _hamburg,
            departure: dep.add(const Duration(hours: 1, minutes: 30)),
          ),
          LegStopover(
            stop: _berlin,
            arrival: dep.add(const Duration(hours: 3, minutes: 26)),
          ),
        ],
        plannedDeparture: dep.add(const Duration(hours: 1, minutes: 30)),
        departure: dep.add(const Duration(hours: 1, minutes: 30)),
        plannedArrival: dep.add(const Duration(hours: 3, minutes: 26)),
        arrival: dep.add(const Duration(hours: 3, minutes: 26)),
        line: _line('ICE 123', 'ICE'),
      ),
    ],
  );
}

class _NoPredictions extends PredictionService {
  @override
  Future<JourneyPrediction?> predict(Journey journey) async => null;
}

class _NoStations extends HafasService {
  @override
  Future<List<Station>> searchStations(
    String query, {
    bool stopsOnly = false,
  }) async => [];
}

/// The leg's live run is "offline": the detail screen falls back to the leg
/// card, with no network in the test.
class _NoTrips extends HafasService {
  @override
  Future<Trip> getTrip(String tripId) async => throw Exception('offline');

  @override
  Future<Map<String, Trip>> liveTripsFor(Journey journey) async => {};
}

class _Seeded extends JourneySearchNotifier {
  _Seeded(this.seed);
  final JourneySearchState seed;
  @override
  JourneySearchState build() => seed;
}

/// [width] above a phone's puts the horizontally scrolling chip rows fully on
/// screen: the tap-target guideline skips nodes that stick out of the view, so
/// at 412 dp it never sees the chips past the edge.
Future<void> _phone(WidgetTester tester, {double width = 412}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _pumpSearch(
  WidgetTester tester,
  List<Journey> journeys, {
  bool isArrival = false,
  double width = 412,
}) async {
  await _phone(tester, width: width);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        journeySearchProvider.overrideWith(
          () => _Seeded(
            JourneySearchState(
              from: _kiel,
              to: _berlin,
              dateTime: _dep,
              isArrival: isArrival,
              result: JourneyResult(journeys: journeys, earlierRef: 'e'),
            ),
          ),
        ),
        predictionServiceProvider.overrideWithValue(_NoPredictions()),
        hafasServiceProvider.overrideWithValue(_NoStations()),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const ConnectionSearchScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Departure _departure({bool cancelled = false, String? plannedPlatform}) =>
    Departure(
      tripId: 't',
      stop: _kiel,
      plannedWhen: _dep,
      when: _dep.add(const Duration(minutes: 5)),
      delay: 300,
      platform: '4',
      plannedPlatform: plannedPlatform ?? '4',
      direction: 'Hamburg Hbf',
      line: _line('RE70', 'RE'),
      cancelled: cancelled,
      remarks: const [],
      via: const ['Bordesholm', 'Neumünster'],
    );

void main() {
  group('Trefferliste', () {
    testWidgets('a result card is one node that reads as a sentence', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpSearch(tester, [_journey()]);

      final label = tester
          .getSemantics(find.byType(JourneyCard))
          .getSemanticsData()
          .label;
      expect(
        label,
        'von Kiel Hbf nach Berlin Hbf, RE 70, dann ICE 123, '
        'ab 10:04, Gleis 7, 5 Minuten Verspätung, '
        'an 13:30, Dauer 3 Stunden 21 Minuten, 1 Umstieg, 39,99 Euro',
      );
      // The "+5" and the bare "RE 70" no longer leak out as nodes of their
      // own — the card speaks for all of them.
      expect(find.bySemanticsLabel('5 Minuten Verspätung'), findsNothing);
      handle.dispose();
    });

    testWidgets('a cancelled connection says so first', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpSearch(tester, [_journey(cancelled: true)]);
      final label = tester
          .getSemantics(find.byType(JourneyCard))
          .getSemanticsData()
          .label;
      expect(label, startsWith('Fällt aus, '));
      handle.dispose();
    });

    testWidgets('tapping and long-press sharing stay reachable', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpSearch(tester, [_journey()]);
      final data = tester
          .getSemantics(find.byType(JourneyCard))
          .getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.hasAction(SemanticsAction.longPress), isTrue);
      handle.dispose();
    });

    testWidgets('search screen with results meets the a11y guidelines', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpSearch(tester, [_journey(), _journey()]);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });

  testWidgets('arrival search (buffer chips, time set) meets them too', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpSearch(tester, [_journey()], isArrival: true, width: 1400);
    expect(find.text('Puffer egal'), findsOneWidget);
    // The Ab/An pill is one switch that says which way the time counts.
    expect(find.bySemanticsLabel('Zeit gilt für Ankunft'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  group('Verbindungsdetails', () {
    Future<void> pumpDetail(WidgetTester tester) async {
      // Wider than a phone: the test font is much wider than Roboto and
      // overflows the time row at 412 dp, which a real phone does not.
      await _phone(tester, width: 600);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            predictionServiceProvider.overrideWithValue(_NoPredictions()),
            hafasServiceProvider.overrideWithValue(_NoTrips()),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ConnectionDetailScreen(journey: _journey()),
          ),
        ),
      );
      // The leg's trip fetch fails, the coach-sequence fetch gets the test
      // binding's HTTP 400: give both a few frames to land.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(seconds: 1));
      }
    }

    testWidgets('the summary reads as one sentence', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpDetail(tester);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^von Kiel Hbf nach Berlin Hbf, RE 70, dann ICE 123, ab '),
        ),
        findsOneWidget,
      );
      // Each train is a heading with its full name, not "RE" + "70 (1)", and
      // it comes before the ride time printed to its left.
      final header = tester.getSemantics(
        find.bySemanticsLabel('RE 70 (1), Richtung Hamburg Hbf'),
      );
      expect(header.getSemanticsData().flagsCollection.isHeader, isTrue);
      final rideTime = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Fahrzeit 1h 16')),
      );
      expect(
        rideTime.sortKey!.compareTo(header.parent!.sortKey!),
        greaterThan(0),
      );
      // "Reise merken" is a named button, not a bare bookmark glyph.
      expect(find.byTooltip('Reise speichern'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('detail screen meets the a11y guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpDetail(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });

  group('Reisen', () {
    testWidgets('a saved trip can be removed without swiping', (tester) async {
      final handle = tester.ensureSemantics();
      await _phone(tester);
      var removed = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            predictionServiceProvider.overrideWithValue(_NoPredictions()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: JourneyCard(
                journey: _journey(),
                onTap: () {},
                onRemove: () => removed++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final data = tester
          .getSemantics(find.byType(JourneyCard))
          .getSemanticsData();
      final remove = data.customSemanticsActionIds!
          .map(CustomSemanticsAction.getAction)
          .whereType<CustomSemanticsAction>()
          .where((a) => a.label == 'Reise entfernen');
      expect(remove, hasLength(1));
      final node = tester.getSemantics(find.byType(JourneyCard));
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(remove.single),
      );
      expect(removed, 1);
      handle.dispose();
    });

    testWidgets('the live trip card reads as one sentence', (tester) async {
      final handle = tester.ensureSemantics();
      await _phone(tester);
      final soon = DateTime.now().add(const Duration(minutes: 10, seconds: 30));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripProgressCard(journey: _journey(start: soon)),
          ),
        ),
      );
      expect(
        tester
            .getSemantics(find.byType(TripProgressCard))
            .getSemanticsData()
            .label,
        matches(
          RegExp(r'^Abfahrt in 1\d Minuten, von Kiel Hbf nach Berlin Hbf$'),
        ),
      );
      handle.dispose();
    });
  });

  group('Abfahrtstafel', () {
    Future<void> pumpBoard(WidgetTester tester, List<Widget> rows) async {
      await _phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ListView(children: rows)),
        ),
      );
    }

    testWidgets('a row reads as a sentence, with the platform change', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpBoard(tester, [
        DepartureTile(
          departure: _departure(plannedPlatform: '3'),
          onTap: () {},
        ),
      ]);
      expect(
        tester
            .getSemantics(find.byType(DepartureTile))
            .getSemanticsData()
            .label,
        '10:04, RE 70 nach Hamburg Hbf, 5 Minuten Verspätung, '
        'Gleis 4, geändert von Gleis 3, über Bordesholm, Neumünster',
      );
      handle.dispose();
    });

    testWidgets('on the arrivals board the train comes "aus"', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpBoard(tester, [
        DepartureTile(departure: _departure(), onTap: () {}, arrival: true),
      ]);
      expect(
        tester
            .getSemantics(find.byType(DepartureTile))
            .getSemanticsData()
            .label,
        startsWith('10:04, RE 70 aus Hamburg Hbf'),
      );
      handle.dispose();
    });

    testWidgets('board rows meet the a11y guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpBoard(tester, [
        DepartureTile(departure: _departure(), onTap: () {}),
        DepartureTile(departure: _departure(cancelled: true), onTap: () {}),
      ]);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });
}
