import 'dart:async';
import 'dart:convert';

import 'package:besser_bahn/models/best_price.dart';
import 'package:besser_bahn/providers/best_price_calendar.dart';
import 'package:besser_bahn/providers/best_price_provider.dart';
import 'package:besser_bahn/screens/connection_search/best_price_calendar_screen.dart';
import 'package:besser_bahn/services/vendo_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

BestPriceInterval _iv(
  double? price, {
  bool partial = false,
  bool best = false,
}) => BestPriceInterval(
  from: DateTime(2026, 12, 10),
  to: DateTime(2026, 12, 10, 7),
  price: price,
  isPartialPrice: partial,
  isBest: best,
);

BestPriceDay _day(DateTime d, List<BestPriceInterval> ivs) =>
    BestPriceDay(date: d, intervals: ivs);

String _key(DateTime d) => '${d.year}-${d.month}-${d.day}';

void main() {
  group('dayMinimum (#122)', () {
    test('ignores part prices, even when DB flags them as Bestpreis', () {
      final d = _day(DateTime(2026, 12, 10), [
        _iv(49.99),
        _iv(9.99, partial: true, best: true),
        _iv(39.99),
        _iv(null),
      ]);
      expect(dayMinimum(d), 39.99);
    });

    test('null when the day has only part prices or none', () {
      expect(dayMinimum(_day(DateTime(2026), [_iv(5, partial: true)])), isNull);
      expect(dayMinimum(_day(DateTime(2026), [_iv(null)])), isNull);
      expect(dayMinimum(_day(DateTime(2026), const [])), isNull);
    });
  });

  test('priceRank maps min→0, max→1, flat range→0', () {
    expect(priceRank(20, 20, 60), 0);
    expect(priceRank(60, 20, 60), 1);
    expect(priceRank(40, 20, 60), 0.5);
    expect(priceRank(30, 30, 30), 0);
  });

  test('calendarDays crosses month and year ends', () {
    final days = calendarDays(DateTime(2026, 12, 30, 15), 4);
    expect(days, [
      DateTime(2026, 12, 30),
      DateTime(2026, 12, 31),
      DateTime(2027, 1, 1),
      DateTime(2027, 1, 2),
    ]);
  });

  test('formatEuro drops ,00 only for whole euros', () {
    expect(formatEuro(40), '40 €');
    expect(formatEuro(39.9), '39,90 €');
    expect(formatEuro(27.69), '27,69 €');
  });

  group('BestPriceCalendarLoader', () {
    BestPriceCalendarLoader loader(
      Future<BestPriceDay> Function(DateTime) fetch,
      Map<String, BestPriceDay> cache,
    ) => BestPriceCalendarLoader(
      fetch: fetch,
      cache: cache,
      cacheKey: _key,
      pause: Duration.zero,
    );

    Future<void> settle(BestPriceCalendarLoader l) async {
      while (l.loading) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('loads days one after another, in order, never in parallel', () async {
      final asked = <DateTime>[];
      var inFlight = 0, maxInFlight = 0;
      final l = loader((d) async {
        inFlight++;
        maxInFlight = inFlight > maxInFlight ? inFlight : maxInFlight;
        asked.add(d);
        await Future<void>.delayed(const Duration(milliseconds: 1));
        inFlight--;
        return _day(d, [_iv(30.0 + d.day)]);
      }, {});
      final days = calendarDays(DateTime(2026, 12, 10), 5);
      l.load(days);
      await settle(l);
      expect(asked, days);
      expect(maxInFlight, 1);
      expect(dayMinimum(l.dayOf(DateTime(2026, 12, 12))!), 42);
    });

    test('cached days cost no request', () async {
      final cache = {
        _key(DateTime(2026, 12, 10)): _day(DateTime(2026, 12, 10), [_iv(1)]),
      };
      final asked = <DateTime>[];
      final l = loader((d) async {
        asked.add(d);
        return _day(d, [_iv(2)]);
      }, cache);
      l.load(calendarDays(DateTime(2026, 12, 10), 2));
      await settle(l);
      expect(asked, [DateTime(2026, 12, 11)]);
      expect(cache.length, 2);
    });

    test(
      'a 429 stops loading; retry continues with the missing days',
      () async {
        final asked = <DateTime>[];
        var limited = true;
        final l = loader((d) async {
          asked.add(d);
          if (d.day == 12 && limited) {
            throw const VendoException('zu viele', statusCode: 429);
          }
          return _day(d, [_iv(10)]);
        }, {});
        final days = calendarDays(DateTime(2026, 12, 10), 5);
        l.load(days);
        await settle(l);
        expect(l.rateLimited, isTrue);
        expect(asked.length, 3, reason: 'nothing after the 429');
        expect(l.dayOf(DateTime(2026, 12, 11)), isNotNull);
        expect(l.dayOf(DateTime(2026, 12, 12)), isNull);

        // Asking for more while limited queues but does not fetch.
        l.load(days);
        await Future<void>.delayed(Duration.zero);
        expect(asked.length, 3);

        limited = false;
        asked.clear();
        l.retry(days);
        await settle(l);
        expect(l.rateLimited, isFalse);
        expect(asked, days.sublist(2));
      },
    );

    test('other errors mark the day and go on', () async {
      final l = loader((d) async {
        if (d.day == 11) throw TimeoutException('slow');
        return _day(d, [_iv(10)]);
      }, {});
      l.load(calendarDays(DateTime(2026, 12, 10), 3));
      await settle(l);
      expect(l.failed(DateTime(2026, 12, 11)), isTrue);
      expect(l.dayOf(DateTime(2026, 12, 12)), isNotNull);
      expect(l.rateLimited, isFalse);
    });

    test('dispose stops the queue', () async {
      final asked = <DateTime>[];
      final gate = Completer<void>();
      final l = loader((d) async {
        asked.add(d);
        await gate.future;
        return _day(d, const []);
      }, {});
      l.load(calendarDays(DateTime(2026, 12, 10), 4));
      await Future<void>.delayed(Duration.zero);
      l.dispose();
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(asked.length, 1);
    });
  });

  test('fetchBestPrices reports a 429 as rate limit', () async {
    final svc = VendoService(
      client: MockClient(
        (_) async => http.Response.bytes(utf8.encode('{}'), 429),
      ),
    );
    final e = await svc
        .fetchBestPrices(
          fromLocationId: 'A=1@L=8000207@',
          toLocationId: 'A=1@L=8011160@',
          date: DateTime(2026, 12, 10),
        )
        .then<Object?>((_) => null, onError: (Object e) => e);
    expect(e, isA<VendoException>());
    expect((e as VendoException).isRateLimited, isTrue);
  });

  test(
    'BestPriceQuery: party and class change the cache key, the hour not',
    () {
      final a = BestPriceQuery(fromLocationId: 'a', toLocationId: 'b');
      final b = BestPriceQuery(
        fromLocationId: 'a',
        toLocationId: 'b',
        firstClass: true,
      );
      final c = BestPriceQuery(
        fromLocationId: 'a',
        toLocationId: 'b',
        reisende: const [
          {
            'reisendenTyp': 'ERWACHSENER',
            'ermaessigungen': ['BAHNCARD50'],
          },
        ],
      );
      final d = DateTime(2026, 12, 10, 8);
      expect(a.dayKey(d), a.dayKey(DateTime(2026, 12, 10, 22)));
      expect({a.dayKey(d), b.dayKey(d), c.dayKey(d)}.length, 3);
    },
  );

  testWidgets('priceColor stays readable in both modes', (tester) async {
    for (final b in Brightness.values) {
      final cheap = priceColor(0, b);
      final dear = priceColor(1, b);
      expect(cheap, isNot(dear));
      expect(cheap.computeLuminance() > 0.4, b == Brightness.light);
    }
  });
}
