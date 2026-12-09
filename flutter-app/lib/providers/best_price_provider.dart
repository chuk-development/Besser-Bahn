import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_log.dart';
import '../models/best_price.dart';
import '../models/reisende.dart';
import '../models/station.dart';
import '../services/vendo_service.dart';
import 'journey_search_provider.dart';
import 'service_providers.dart';
import 'settings_provider.dart';

/// Everything a `tagesbestpreis` request depends on EXCEPT the day: route,
/// party, class and mode filter (#21, #122). The party and mode filter ride
/// along so the price is what the rider would actually pay — a BahnCard 50
/// holder comparing full fares would be shopping someone else's trip.
class BestPriceQuery {
  final String fromLocationId;
  final String toLocationId;
  final bool firstClass;
  final List<Map<String, dynamic>> reisende;
  final bool deutschlandTicket;
  final List<String> verkehrsmittel;
  final bool onlyDeutschlandTicket;

  BestPriceQuery({
    required this.fromLocationId,
    required this.toLocationId,
    this.firstClass = false,
    this.reisende = const [],
    this.deutschlandTicket = false,
    this.verkehrsmittel = const ['ALL'],
    this.onlyDeutschlandTicket = false,
  });

  factory BestPriceQuery.of({
    required Station from,
    required Station to,
    required SearchParty party,
    required Set<ProductCategory> products,
    required bool onlyDeutschlandTicket,
  }) => BestPriceQuery(
    fromLocationId: from.vendoLocationId,
    toLocationId: to.vendoLocationId,
    firstClass: party.firstClass,
    reisende: party.toReisendeJson(),
    deutschlandTicket: party.deutschlandTicket,
    verkehrsmittel: ProductCategory.codesFor(products),
    onlyDeutschlandTicket: onlyDeutschlandTicket,
  );

  /// Stable string for the cache: two queries with the same key get the same
  /// prices from DB.
  late final String key = json.encode([
    fromLocationId,
    toLocationId,
    firstClass,
    reisende,
    deutschlandTicket,
    verkehrsmittel,
    onlyDeutschlandTicket,
  ]);

  /// Cache key for one day of this query. Only the calendar day counts — the
  /// endpoint prices the whole day.
  String dayKey(DateTime day) => '$key|${day.year}-${day.month}-${day.day}';

  Future<BestPriceDay> fetch(VendoService vendo, DateTime day) =>
      vendo.fetchBestPrices(
        fromLocationId: fromLocationId,
        toLocationId: toLocationId,
        date: day,
        firstClass: firstClass,
        reisende: reisende,
        deutschlandTicket: deutschlandTicket,
        verkehrsmittel: verkehrsmittel,
        nurDeutschlandTicketVerbindungen: onlyDeutschlandTicket,
      );
}

/// Bestpreis days already loaded in this app session, keyed by
/// [BestPriceQuery.dayKey] (#122). Shared by the day view and the calendar, so
/// tapping a calendar day opens without a second request and paging back to
/// a day costs nothing. Memory only: prices change, a stale disk copy would
/// lie.
final bestPriceCacheProvider = Provider<Map<String, BestPriceDay>>(
  (ref) => <String, BestPriceDay>{},
);

/// What day, and for whom, to price (#21).
class BestPriceRequest {
  final Station from;
  final Station to;
  final DateTime date;

  const BestPriceRequest({
    required this.from,
    required this.to,
    required this.date,
  });

  /// Only the day matters — the endpoint prices the whole day, so two requests
  /// differing by the hour must not be two cache entries.
  DateTime get _day => DateTime(date.year, date.month, date.day);

  @override
  bool operator ==(Object other) =>
      other is BestPriceRequest &&
      other.from.vendoLocationId == from.vendoLocationId &&
      other.to.vendoLocationId == to.vendoLocationId &&
      other._day == _day;

  @override
  int get hashCode =>
      Object.hash(from.vendoLocationId, to.vendoLocationId, _day);
}

/// The [BestPriceQuery] the current settings and search filters ask for.
BestPriceQuery bestPriceQueryFor(Ref ref, Station from, Station to) {
  final settings = ref.watch(settingsProvider);
  final search = ref.watch(journeySearchProvider);
  return BestPriceQuery.of(
    from: from,
    to: to,
    party: settings.searchParty,
    products: search.products,
    onlyDeutschlandTicket: search.onlyDeutschlandTicket,
  );
}

/// The day's Bestpreis calendar. One request per day; answered from
/// [bestPriceCacheProvider] when the calendar (or an earlier visit) already
/// has it — the backend rate-limits hard.
final bestPriceProvider = FutureProvider.autoDispose
    .family<BestPriceDay, BestPriceRequest>((ref, req) async {
      final query = bestPriceQueryFor(ref, req.from, req.to);
      final cache = ref.read(bestPriceCacheProvider);
      final cached = cache[query.dayKey(req._day)];
      if (cached != null) return cached;

      final link = ref.keepAlive();
      ref.onDispose(link.close);

      AppLog.log(
        'best price ${AppLog.pii(req.from.name)} → ${AppLog.pii(req.to.name)} '
        'on ${AppLog.pii(req._day, 'Zeit')}',
        tag: 'bestprice',
      );
      final day = await query.fetch(ref.read(vendoServiceProvider), req._day);
      cache[query.dayKey(req._day)] = day;
      return day;
    });
