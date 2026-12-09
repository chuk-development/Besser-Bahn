import 'package:besser_bahn/l10n/l10n.dart';
import 'package:besser_bahn/models/departure.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/models/trip.dart';
import 'package:besser_bahn/screens/train_lookup/widgets/rerouted_banner.dart';
import 'package:besser_bahn/screens/train_lookup/widgets/stop_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// English for the journeys / train / station map / split / stats screens
/// (#125): the screens read `tr()`, so the switch flips what they draw.

Stopover _stop(String name, String id, int min, {bool additional = false}) {
  final at = DateTime(2026, 8, 1, 10, min);
  return Stopover(
    stop: Station(id: id, name: name),
    plannedArrival: at,
    arrival: at,
    plannedDeparture: at,
    departure: at,
    additional: additional,
  );
}

final _stops = [
  _stop('Kiel Hbf', '1', 0),
  _stop('Neumünster', '2', 20),
  _stop('Elmshorn', '3', 40),
  _stop('Pinneberg', '4', 50),
  _stop('Hamburg Hbf', '5', 70),
];

Widget _app(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  // L10n.apply sets Intl.defaultLocale, and the rows format times with it.
  setUpAll(initializeDateFormatting);
  tearDown(() => L10n.apply(AppLanguage.de));

  testWidgets('stop timeline speaks English', (tester) async {
    L10n.apply(AppLanguage.en);
    await tester.pumpWidget(
      _app(StopTimeline(stopovers: _stops, boardingId: '1', alightingId: '5')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show 3 stops'), findsOneWidget);
    expect(find.textContaining('Zwischenhalte'), findsNothing);
  });

  testWidgets('stop timeline stays German by default', (tester) async {
    L10n.apply(AppLanguage.de);
    await tester.pumpWidget(
      _app(StopTimeline(stopovers: _stops, boardingId: '1', alightingId: '5')),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 Zwischenhalte anzeigen'), findsOneWidget);
  });

  testWidgets('diversion banner speaks English, DB data stays as is', (
    tester,
  ) async {
    L10n.apply(AppLanguage.en);
    final trip = Trip(
      id: 't',
      line: const TransitLine(
        name: 'RE 7',
        fahrtNr: '21000',
        productName: 'RE',
        product: 'regionalExpress',
      ),
      direction: 'Hamburg Hbf',
      origin: _stops.first.stop,
      destination: _stops.last.stop,
      stopovers: [
        ..._stops.take(2),
        _stop('Bad Bramstedt', '9', 30, additional: true),
        ..._stops.skip(2),
      ],
    );
    await tester.pumpWidget(_app(ReroutedBanner(trip: trip)));
    expect(find.text('Diversion / changed route'), findsOneWidget);
    expect(find.text('Extra stops: Bad Bramstedt'), findsOneWidget);
  });
}
