import 'dart:convert';

import 'package:besser_bahn/l10n/l10n.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/providers/service_providers.dart';
import 'package:besser_bahn/screens/connection_search/best_price_calendar_screen.dart';
import 'package:besser_bahn/screens/connection_search/bike_filter_text.dart';
import 'package:besser_bahn/services/vendo_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// English for the connection search area (#125).
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE');
    await initializeDateFormatting('en_GB');
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => L10n.apply(AppLanguage.de));

  test('bike filter and prices read English', () {
    L10n.apply(AppLanguage.en);
    expect(BikeFilterText.chip, 'Bike only');
    expect(
      BikeFilterText.hidden(3),
      '3 connections without bike space hidden',
    );
    expect(formatEuro(39.99), '€39.99');
    expect(formatEuro(40), '€40');
    expect(formatEuroCents(12), '€12.00');

    L10n.apply(AppLanguage.de);
    expect(BikeFilterText.chip, 'Nur mit Rad');
    expect(formatEuro(39.99), '39,99 €');
    expect(formatEuroCents(12), '12,00 €');
  });

  testWidgets('best price calendar shows English texts', (tester) async {
    L10n.apply(AppLanguage.en);
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final svc = VendoService(
      client: MockClient((req) async {
        final body = json.decode(req.body) as Map<String, dynamic>;
        final iso =
            body['reiseHin']['wunsch']['zeitWunsch']['reiseDatum'] as String;
        return http.Response.bytes(
          utf8.encode(
            json.encode({
              'tagesbestPreisIntervalle': [
                {
                  'intervallAb': '${iso.substring(0, 10)}T00:00:00+01:00',
                  'intervallBis': '${iso.substring(0, 10)}T07:00:00+01:00',
                  'istBestpreis': true,
                  'istTeilpreis': false,
                  'angebotsPreis': {'waehrung': 'EUR', 'betrag': 25.5},
                  'verbindungen': const [],
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vendoServiceProvider.overrideWithValue(svc)],
        child: MaterialApp(
          home: BestPriceCalendarScreen(
            from: const Station(id: '8000207', name: 'Köln Hbf'),
            to: const Station(id: '8011160', name: 'Berlin Hbf'),
            date: DateTime.now().add(const Duration(days: 3)),
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 350));
    }
    expect(find.text('Best price calendar'), findsOneWidget);
    expect(find.text('Mon'), findsOneWidget);
    expect(find.textContaining('Cheapest day'), findsOneWidget);
    expect(find.textContaining('€25.50'), findsWidgets);
    expect(find.textContaining('Günstigster'), findsNothing);
  });
}
