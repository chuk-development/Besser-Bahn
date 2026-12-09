import 'dart:convert';

import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/providers/service_providers.dart';
import 'package:besser_bahn/screens/connection_search/best_price_calendar_screen.dart';
import 'package:besser_bahn/services/vendo_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One priced slot per day; price = 20 + day of month, part price 1 €.
http.Response _answer(http.Request req) {
  final body = json.decode(req.body) as Map<String, dynamic>;
  final iso = body['reiseHin']['wunsch']['zeitWunsch']['reiseDatum'] as String;
  final day = DateTime.parse(iso.substring(0, 10)).day;
  Map<String, dynamic> iv(double p, {bool teil = false}) => {
    'intervallAb': '${iso.substring(0, 10)}T00:00:00+01:00',
    'intervallBis': '${iso.substring(0, 10)}T07:00:00+01:00',
    'istBestpreis': teil,
    'istTeilpreis': teil,
    'angebotsPreis': {'waehrung': 'EUR', 'betrag': p},
    'verbindungen': const [],
  };
  return http.Response.bytes(
    utf8.encode(
      json.encode({
        'tagesbestPreisIntervalle': [iv(20.0 + day), iv(1, teil: true)],
      }),
    ),
    200,
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows the cheapest full price per day, loaded in order', (
    tester,
  ) async {
    // Phone width: seven cells must fit without overflow.
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var calls = 0;
    final svc = VendoService(
      client: MockClient((req) async {
        calls++;
        return _answer(req);
      }),
    );
    final start = DateTime.now().add(const Duration(days: 3));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vendoServiceProvider.overrideWithValue(svc)],
        child: MaterialApp(
          home: BestPriceCalendarScreen(
            from: const Station(id: '8000207', name: 'Köln Hbf'),
            to: const Station(id: '8011160', name: 'Berlin Hbf'),
            date: start,
          ),
        ),
      ),
    );
    // 28 days, 300 ms apart.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 350));
    }
    expect(calls, 28);
    final first = DateTime(start.year, start.month, start.day);
    // Part price (1 €) never wins.
    expect(find.text('1 €'), findsNothing);
    expect(find.text(formatEuro(20.0 + first.day)), findsWidgets);
    expect(find.textContaining('Günstigster Tag'), findsOneWidget);
  });
}
