import 'package:flutter/foundation.dart';

import '../models/best_price.dart';
import '../services/vendo_service.dart';

/// Loads the Bestpreis calendar (#122): one `tagesbestpreis` request per day,
/// one after another.
///
/// Measured 2026-12-09 (`api-tests/healthcheck/tool/bestpreis_ratelimit_probe
/// .dart`): 35 days in a row with 300 ms pause → no 429, each call 2–10 s.
/// So four weeks take about 1.5 min and the default range is four weeks.
/// Still: strictly sequential, a small pause, and on the first 429 it stops
/// for good — /mob then blocks the client for ~4 min, and every further
/// request would only stretch that. What is loaded stays on screen.
class BestPriceCalendarLoader extends ChangeNotifier {
  BestPriceCalendarLoader({
    required this.fetch,
    required this.cache,
    required this.cacheKey,
    this.pause = const Duration(milliseconds: 300),
  });

  /// Fetches one day. Throws [VendoException] with status 429 when limited.
  final Future<BestPriceDay> Function(DateTime day) fetch;

  /// Shared in-memory cache (see `bestPriceCacheProvider`).
  final Map<String, BestPriceDay> cache;
  final String Function(DateTime day) cacheKey;
  final Duration pause;

  final Set<DateTime> _failed = {};
  final List<DateTime> _queue = [];
  DateTime? _current;
  bool _running = false;
  bool _rateLimited = false;
  bool _disposed = false;

  /// True after a 429: loading stopped, [retry] starts it again.
  bool get rateLimited => _rateLimited;
  bool get loading => _running;

  /// The day being fetched right now.
  DateTime? get current => _current;

  BestPriceDay? dayOf(DateTime d) => cache[cacheKey(_norm(d))];
  bool failed(DateTime d) => _failed.contains(_norm(d));
  bool pending(DateTime d) => _norm(d) == _current || _queue.contains(_norm(d));

  /// Queue [days] (in order) and load what isn't cached yet.
  void load(Iterable<DateTime> days) {
    for (final d in days.map(_norm)) {
      if (cache.containsKey(cacheKey(d)) || _queue.contains(d)) continue;
      _failed.remove(d);
      _queue.add(d);
    }
    _notify();
    _run();
  }

  /// After a 429 or errors: try the missing days again.
  void retry(Iterable<DateTime> days) {
    _rateLimited = false;
    _failed.clear();
    load(days);
  }

  Future<void> _run() async {
    if (_running || _rateLimited) return;
    _running = true;
    _notify();
    try {
      var first = true;
      while (_queue.isNotEmpty && !_disposed && !_rateLimited) {
        if (!first) await Future<void>.delayed(pause);
        first = false;
        if (_disposed || _queue.isEmpty) break;
        final d = _current = _queue.removeAt(0);
        _notify();
        try {
          cache[cacheKey(d)] = await fetch(d);
        } on VendoException catch (e) {
          if (e.isRateLimited) {
            _rateLimited = true;
            _queue.insert(0, d);
          } else {
            _failed.add(d);
          }
        } catch (_) {
          _failed.add(d);
        }
        _current = null;
        _notify();
      }
    } finally {
      _running = false;
      _current = null;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _queue.clear();
    super.dispose();
  }

  static DateTime _norm(DateTime d) => DateTime(d.year, d.month, d.day);
}

/// Cheapest full-trip price of a day — part prices (`istTeilpreis`) don't
/// count, they cover only a piece of the trip. Computed from the prices, not
/// from DB's `istBestpreis` flag (DB sets that on part prices too).
double? dayMinimum(BestPriceDay day) {
  double? min;
  for (final i in day.intervals) {
    final p = i.price;
    if (p == null || i.isPartialPrice) continue;
    if (min == null || p < min) min = p;
  }
  return min;
}

/// Where [price] sits between [min] and [max]: 0 = cheapest, 1 = dearest.
/// 0 when all prices are equal.
double priceRank(double price, double min, double max) {
  if (max <= min) return 0;
  return ((price - min) / (max - min)).clamp(0.0, 1.0);
}

/// The days of a calendar range: [start] (a day) and [count] days on.
List<DateTime> calendarDays(DateTime start, int count) => [
  for (var i = 0; i < count; i++)
    DateTime(start.year, start.month, start.day + i),
];
