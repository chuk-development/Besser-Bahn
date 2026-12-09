import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../models/station.dart';
import '../../providers/best_price_calendar.dart';
import '../../providers/best_price_provider.dart';
import '../../providers/journey_search_provider.dart';
import '../../providers/service_providers.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/app_nav_bar.dart';
import 'best_price_screen.dart' show BestPriceArgs;

/// All texts of the calendar in one place (an English pass comes later).
abstract final class _T {
  static String get title => tr('Bestpreis-Kalender');
  static List<String> get weekdays => [
    tr('Mo'),
    tr('Di'),
    tr('Mi'),
    tr('Do'),
    tr('Fr'),
    tr('Sa'),
    tr('So'),
  ];
  static String get cheap => tr('günstig');
  static String get dear => tr('teuer');
  static String get more => tr('Weitere 4 Wochen');
  static String get retry => tr('Nochmal');
  static String get rateLimited => tr(
    'Die Bahn bremst gerade (zu viele Anfragen). Gezeigt ist, was schon geladen ist. In ein paar Minuten nochmal versuchen.',
  );
  static String get noPrice => tr('Tage ohne Preis zeigen „–“.');
  static String loading(int done, int total) =>
      tr('Lade Preise … {done}/{total}', {'done': done, 'total': total});
  static String failed(int n) => n == 1
      ? tr('1 Tag ohne Antwort.')
      : tr('{n} Tage ohne Antwort.', {'n': n});
  static String cheapestDay(String day, String price) =>
      tr('Günstigster Tag: {day} · {price}', {'day': day, 'price': price});
}

/// "Bestpreis-Kalender" (#122): the cheapest full-trip price per day over
/// weeks, like bahn.guru did. One `tagesbestpreis` call per day, loaded one
/// after another (see [BestPriceCalendarLoader]); tap a day for its slots.
class BestPriceCalendarScreen extends ConsumerStatefulWidget {
  final Station from;
  final Station to;
  final DateTime date;

  const BestPriceCalendarScreen({
    super.key,
    required this.from,
    required this.to,
    required this.date,
  });

  @override
  ConsumerState<BestPriceCalendarScreen> createState() =>
      _BestPriceCalendarScreenState();
}

class _BestPriceCalendarScreenState
    extends ConsumerState<BestPriceCalendarScreen> {
  /// Default range. 35 calls in a row went through without a 429 (probe
  /// 2026-12-09), so four weeks is safe; more is one tap away.
  static const _rangeDays = 28;

  /// DB sells about six months out.
  static const _horizonDays = 180;

  late final BestPriceQuery _query;
  late final BestPriceCalendarLoader _loader;
  late final DateTime _start;
  int _count = _rangeDays;

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  List<DateTime> get _days => calendarDays(_start, _count);

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    final search = ref.read(journeySearchProvider);
    _query = BestPriceQuery.of(
      from: widget.from,
      to: widget.to,
      party: settings.searchParty,
      products: search.products,
      onlyDeutschlandTicket: search.onlyDeutschlandTicket,
    );
    final d = DateTime(widget.date.year, widget.date.month, widget.date.day);
    _start = d.isBefore(_today) ? _today : d;
    final vendo = ref.read(vendoServiceProvider);
    _loader = BestPriceCalendarLoader(
      fetch: (day) => _query.fetch(vendo, day),
      cache: ref.read(bestPriceCacheProvider),
      cacheKey: _query.dayKey,
    )..addListener(_changed);
    _loader.load(_days);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _loader.removeListener(_changed);
    _loader.dispose();
    super.dispose();
  }

  bool get _canExtend => _start
      .add(Duration(days: _count))
      .isBefore(_today.add(const Duration(days: _horizonDays)));

  void _extend() {
    setState(() => _count += _rangeDays);
    _loader.load(_days);
  }

  void _openDay(DateTime day) {
    context.push(
      '/best-price',
      extra: BestPriceArgs(
        from: widget.from,
        to: widget.to,
        date: day,
        fromCalendar: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final party = ref.watch(settingsProvider).searchParty;
    final days = _days;

    final mins = <DateTime, double>{};
    var done = 0, failed = 0;
    for (final d in days) {
      final day = _loader.dayOf(d);
      if (day != null) {
        done++;
        final m = dayMinimum(day);
        if (m != null) mins[d] = m;
      } else if (_loader.failed(d)) {
        failed++;
      }
    }
    final lo = mins.isEmpty
        ? null
        : mins.values.reduce((a, b) => a < b ? a : b);
    final hi = mins.isEmpty
        ? null
        : mins.values.reduce((a, b) => a > b ? a : b);
    final cheapestDay = lo == null
        ? null
        : mins.entries.firstWhere((e) => e.value == lo).key;

    return Scaffold(
      appBar: AppBar(
        title: Text(_T.title),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(40),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                Text(
                  '${widget.from.name} → ${widget.to.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  party.summary,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          12,
          8,
          12,
          32 + AppNavBar.insetOf(context),
        ),
        children: [
          if (_loader.loading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _T.loading(done, days.length),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: done / days.length),
                ],
              ),
            ),
          if (_loader.rateLimited || (failed > 0 && !_loader.loading))
            _Notice(
              text: _loader.rateLimited ? _T.rateLimited : _T.failed(failed),
              onRetry: () => _loader.retry(_days),
            ),
          if (cheapestDay != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: InkWell(
                onTap: () => _openDay(cheapestDay),
                child: Text(
                  _T.cheapestDay(
                    DateFormat(
                      L10n.isEnglish ? 'E d MMM' : 'E d.M.',
                      L10n.intlLocale,
                    ).format(cheapestDay),
                    formatEuro(lo!),
                  ),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          _WeekdayHeader(),
          for (final (i, week) in _weeks(days).indexed)
            _WeekRow(
              week: week,
              isFirst: i == 0,
              inRange: (d) =>
                  !d.isBefore(_start) && days.last.compareTo(d) >= 0,
              cell: (d) => _DayCell(
                date: d,
                price: mins[d],
                loaded: _loader.dayOf(d) != null,
                pending: _loader.pending(d),
                failed: _loader.failed(d),
                rank: (mins[d] != null && lo != null && hi != null)
                    ? priceRank(mins[d]!, lo, hi)
                    : null,
                cheapest: d == cheapestDay,
                onTap: () => _openDay(d),
              ),
            ),
          const SizedBox(height: 12),
          _Legend(lo: lo, hi: hi),
          const SizedBox(height: 4),
          Text(
            _T.noPrice,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (_canExtend) ...[
            const SizedBox(height: 12),
            Center(
              child: OutlinedButton.icon(
                onPressed: _loader.rateLimited ? null : _extend,
                icon: const Icon(Icons.add),
                label: Text(_T.more),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Monday-first weeks covering [days].
  static List<List<DateTime>> _weeks(List<DateTime> days) {
    if (days.isEmpty) return const [];
    final first = days.first;
    var monday = DateTime(
      first.year,
      first.month,
      first.day - (first.weekday - 1),
    );
    final out = <List<DateTime>>[];
    while (!monday.isAfter(days.last)) {
      out.add([
        for (var i = 0; i < 7; i++)
          DateTime(monday.year, monday.month, monday.day + i),
      ]);
      monday = DateTime(monday.year, monday.month, monday.day + 7);
    }
    return out;
  }
}

/// "39,99 €", or "40 €" for whole euros — the cells are narrow.
/// English: "€39.99" / "€40" (#125).
String formatEuro(double p) {
  final whole = p == p.roundToDouble();
  return _euro(NumberFormat(whole ? '0' : '0.00', L10n.intlLocale).format(p));
}

/// "12,00 €" / "€12.00" — always with cents.
String formatEuroCents(double p) =>
    _euro(NumberFormat('0.00', L10n.intlLocale).format(p));

String _euro(String n) => L10n.isEnglish ? '€$n' : '$n €';

/// Cell colour: green (cheap) → amber → red (dear). Tinted, so the text on
/// it keeps its contrast in light and dark mode.
Color priceColor(double rank, Brightness b) {
  final hue = 130.0 * (1 - rank);
  return HSLColor.fromAHSL(
    1,
    hue,
    b == Brightness.dark ? 0.45 : 0.6,
    b == Brightness.dark ? 0.28 : 0.82,
  ).toColor();
}

class _Notice extends StatelessWidget {
  final String text;
  final VoidCallback onRetry;
  const _Notice({required this.text, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
            TextButton(onPressed: onRetry, child: Text(_T.retry)),
          ],
        ),
      ),
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Row(
      children: [
        for (final w in _T.weekdays)
          Expanded(
            child: Center(child: Text(w, style: style)),
          ),
      ],
    );
  }
}

class _WeekRow extends StatelessWidget {
  final List<DateTime> week;
  final bool Function(DateTime) inRange;
  final Widget Function(DateTime) cell;
  final bool isFirst;

  const _WeekRow({
    required this.week,
    required this.isFirst,
    required this.inRange,
    required this.cell,
  });

  @override
  Widget build(BuildContext context) {
    // Month name above the week where a month starts, so long ranges stay
    // readable without a pager.
    final inWeek = week.where(inRange).toList();
    final monthStart = inWeek.where((d) => d.day == 1).firstOrNull;
    // First week: label its month even when the range starts mid-month.
    final label = monthStart ?? (isFirst ? inWeek.firstOrNull : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
            child: Text(
              DateFormat('MMMM yyyy', L10n.intlLocale).format(label),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        Row(
          children: [
            for (final d in week)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: AspectRatio(
                    aspectRatio: 0.85,
                    child: inRange(d) ? cell(d) : const SizedBox.shrink(),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  final DateTime date;
  final double? price;
  final bool loaded;
  final bool pending;
  final bool failed;
  final double? rank;
  final bool cheapest;
  final VoidCallback onTap;

  const _DayCell({
    required this.date,
    required this.price,
    required this.loaded,
    required this.pending,
    required this.failed,
    required this.rank,
    required this.cheapest,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = rank != null
        ? priceColor(rank!, theme.brightness)
        : scheme.surfaceContainerHighest;
    final Widget priceText;
    if (price != null) {
      priceText = Text(
        formatEuro(price!),
        maxLines: 1,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: cheapest ? FontWeight.w800 : FontWeight.w600,
          color: scheme.onSurface,
        ),
      );
    } else if (pending && !loaded) {
      priceText = const SizedBox(
        width: 10,
        height: 10,
        child: CircularProgressIndicator(strokeWidth: 1.5),
      );
    } else {
      priceText = Text(
        '–',
        style: theme.textTheme.labelSmall?.copyWith(
          color: failed ? scheme.error : scheme.onSurfaceVariant,
        ),
      );
    }
    return Semantics(
      button: true,
      label:
          '${DateFormat(L10n.isEnglish ? 'EEEE d MMMM' : 'EEEE d. MMMM', L10n.intlLocale).format(date)}, '
          '${price != null ? formatEuro(price!) : tr('kein Preis')}',
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: cheapest
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(fit: BoxFit.scaleDown, child: priceText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final double? lo;
  final double? hi;
  const _Legend({required this.lo, required this.hi});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    return Row(
      children: [
        Text(
          lo == null ? _T.cheap : '${_T.cheap} ${formatEuro(lo!)}',
          style: style,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 8,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              gradient: LinearGradient(
                colors: [
                  for (final r in const [0.0, 0.5, 1.0])
                    priceColor(r, theme.brightness),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          hi == null ? _T.dear : '${_T.dear} ${formatEuro(hi!)}',
          style: style,
        ),
      ],
    );
  }
}
