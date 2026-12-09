import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/db_account.dart';
import '../../models/purchased_split.dart';
import '../../models/travel_stats.dart';
import '../../providers/account_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/purchased_splits_provider.dart';
import '../../providers/travel_stats_provider.dart';
import '../../services/db_account_service.dart';
import '../../utils/data_export.dart';
import '../../l10n/l10n.dart';

/// "Reise­statistik" — lifetime, on-device totals derived from completed saved
/// trips plus the official current-year CO₂ balance from BahnBonus.
class TravelStatsScreen extends ConsumerWidget {
  const TravelStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(travelStatsProvider);
    final auth = ref.watch(dbAuthProvider);
    final co2 = ref.watch(bahnbonusCo2Provider);
    final splits = ref.watch(purchasedSplitsProvider);
    final theme = Theme.of(context);
    final hasStatsContent =
        !stats.isEmpty || auth.isLoggedIn || splits.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Reisestatistik')),
        actions: [
          if (!stats.isEmpty || splits.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: tr('Exportieren'),
              icon: const Icon(Icons.ios_share),
              onSelected: (v) => _export(context, ref, v),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'csv',
                  child: Text(tr('Statistik als CSV')),
                ),
                PopupMenuItem(
                  value: 'gpx',
                  child: Text(tr('Strecken als GPX')),
                ),
                PopupMenuItem(
                  value: 'geojson',
                  child: Text(tr('Strecken als GeoJSON')),
                ),
              ],
            ),
          if (!stats.isEmpty)
            IconButton(
              tooltip: tr('Zurücksetzen'),
              icon: const Icon(Icons.restart_alt),
              onPressed: () => _confirmReset(context, ref),
            ),
        ],
      ),
      body: !hasStatsContent
          ? _empty(context)
          : RefreshIndicator(
              onRefresh: () =>
                  ref.read(bahnbonusCo2Provider.notifier).refresh(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (stats.isEmpty)
                    _localStatsEmptyCard(context)
                  else ...[
                    _hero(context, stats),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: _punctualityCard(context, stats)),
                        const SizedBox(width: 12),
                        Expanded(child: _avgDelayCard(context, stats)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _miniStat(
                            context,
                            icon: Icons.straighten,
                            label: tr('Längste Fahrt'),
                            value: '${_km(stats.longestTripKm)} km',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _miniStat(
                            context,
                            icon: Icons.running_with_errors,
                            label: tr('Schlimmste Verspätung'),
                            value: stats.worstDelayMinutes > 0
                                ? tr('+{min} Min', {
                                    'min': stats.worstDelayMinutes,
                                  })
                                : '—',
                          ),
                        ),
                      ],
                    ),
                    if (stats.connectionsTotal > 0) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _miniStat(
                              context,
                              icon: Icons.check_circle_outline,
                              label: tr('Anschlüsse erreicht'),
                              value: '${stats.connectionsMade}',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _miniStat(
                              context,
                              icon: Icons.cancel_outlined,
                              label: tr('Anschlüsse verpasst'),
                              value: '${stats.connectionsMissed}',
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (stats.topRoutes().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _rankCard(
                        context,
                        icon: Icons.route,
                        title: tr('Häufigste Strecken'),
                        entries: stats.topRoutes(),
                      ),
                    ],
                    if (stats.topLines().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _rankCard(
                        context,
                        icon: Icons.directions_transit,
                        title: tr('Meistgenutzte Linien'),
                        entries: stats.topLines(),
                      ),
                    ],
                  ],
                  if (splits.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _savedCard(context, ref, splits),
                  ],
                  const SizedBox(height: 12),
                  _co2Card(context, auth.isLoggedIn, co2, ref),
                  if (!stats.isEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      tr(
                        'Die Reise- und Pünktlichkeitswerte werden aus deinen gespeicherten Reisen geschätzt; die Strecke ist eine Näherung (Luftlinie × 1,2). Die CO₂-Bilanz kommt offiziell aus BahnBonus.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  /// Top-N ranking card (häufigste Strecken / meistgenutzte Linien, #71).
  Widget _rankCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<MapEntry<String, int>> entries,
  }) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(title, style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            for (final e in entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${e.value}× ',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// "Gespart"-Zähler (#70): the money the user actually pocketed via bought
  /// split-tickets. Only confirmed purchases land here.
  Widget _savedCard(
    BuildContext context,
    WidgetRef ref,
    List<PurchasedSplit> splits,
  ) {
    final theme = Theme.of(context);
    final total = splits.fold<double>(0, (sum, s) => sum + s.savings);
    return Card(
      color: theme.colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.savings,
                  color: theme.colorScheme.onTertiaryContainer,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  tr('Mit Split-Tickets gespart'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onTertiaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${total.toStringAsFixed(2)} €',
              style: theme.textTheme.displaySmall?.copyWith(
                color: theme.colorScheme.onTertiaryContainer,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              splits.length == 1
                  ? tr('aus 1 gekauften Split-Ticket')
                  : tr('aus {n} gekauften Split-Tickets', {'n': splits.length}),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onTertiaryContainer,
              ),
            ),
            const Divider(height: 24),
            for (int i = 0; i < splits.length && i < 5; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        splits[i].routeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                    Text(
                      '+${splits[i].savings.toStringAsFixed(2)} €',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            if (splits.length > 5)
              Text(
                tr('… und {n} weitere', {'n': splits.length - 5}),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onTertiaryContainer,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _hero(BuildContext context, TravelStats s) {
    final theme = Theme.of(context);
    final since = s.firstTripMs > 0
        ? DateFormat(
            'MMMM yyyy',
            L10n.intlLocale,
          ).format(DateTime.fromMillisecondsSinceEpoch(s.firstTripMs))
        : null;
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.train,
                  color: theme.colorScheme.onPrimaryContainer,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  tr('Insgesamt gereist'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${_km(s.totalKm)} km',
              style: theme.textTheme.displaySmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              (s.tripCount == 1
                      ? tr('auf 1 Fahrt')
                      : tr('auf {n} Fahrten', {'n': s.tripCount})) +
                  (since != null
                      ? tr(' · seit {since}', {'since': since})
                      : ''),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer.withValues(
                  alpha: 0.8,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _punctualityCard(BuildContext context, TravelStats s) {
    final theme = Theme.of(context);
    final pct = (s.onTimeRate * 100).round();
    final good = s.onTimeRate >= 0.8;
    final color = good
        ? Colors.green
        : (pct >= 60 ? Colors.orange : theme.colorScheme.error);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.schedule, color: color, size: 20),
            const SizedBox(height: 10),
            Text(
              '$pct %',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              tr('pünktlich ({n}/{total})', {
                'n': s.onTimeCount,
                'total': s.tripCount,
              }),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: s.onTimeRate,
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _avgDelayCard(BuildContext context, TravelStats s) {
    final theme = Theme.of(context);
    final avg = s.avgDelayMinutes;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.timelapse, color: theme.colorScheme.primary, size: 20),
            const SizedBox(height: 10),
            Text(
              tr('+{min} Min', {'min': avg.toStringAsFixed(avg < 10 ? 1 : 0)}),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(tr('Ø Verspätung'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(
              tr('{min} Min insgesamt', {'min': s.totalDelayMinutes}),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniStat(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.primary, size: 20),
            const SizedBox(height: 10),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _co2Card(
    BuildContext context,
    bool loggedIn,
    AsyncValue<DbBahnBonusCo2Balance?> co2,
    WidgetRef ref,
  ) {
    final theme = Theme.of(context);
    if (!loggedIn) {
      return Card(
        child: ListTile(
          leading: Icon(
            Icons.eco_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          title: Text(tr('CO₂-Ersparnis')),
          subtitle: Text(
            tr(
              'DB-Konto verbinden, um deine offizielle BahnBonus-Bilanz zu sehen.',
            ),
          ),
        ),
      );
    }
    final balance = co2.value;
    if (balance != null) return _officialCo2Card(context, balance);
    final needsAuthorization =
        ref.read(bahnbonusCo2Provider.notifier).needsAuthorization ||
        (co2.hasError && co2.error is DbBahnBonusAuthorizationRequired);
    if (co2.isLoading) {
      return Card(
        child: ListTile(
          leading: const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          title: Text(tr('CO₂-Bilanz wird geladen')),
          subtitle: Text(tr('Offizielle Daten aus BahnBonus')),
        ),
      );
    }
    if (needsAuthorization) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.eco_outlined, color: theme.colorScheme.error),
          title: Text(tr('BahnBonus verknüpfen')),
          subtitle: Text(
            tr(
              'Einmalig freigeben. Eine bestehende DB-Websitzung wird verwendet; nur falls sie abgelaufen ist, zeigt DB die Anmeldung.',
            ),
          ),
          trailing: IconButton(
            tooltip: tr('BahnBonus verknüpfen'),
            icon: const Icon(Icons.link),
            onPressed: () => ref.read(bahnbonusCo2Provider.notifier).connect(),
          ),
        ),
      );
    }
    if (co2.hasError) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.eco_outlined, color: theme.colorScheme.error),
          title: Text(tr('CO₂-Bilanz nicht verfügbar')),
          subtitle: Text(tr('BahnBonus konnte gerade nicht geladen werden.')),
          trailing: IconButton(
            tooltip: tr('Erneut versuchen'),
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(bahnbonusCo2Provider.notifier).refresh(),
          ),
        ),
      );
    }
    return Card(
      child: ListTile(
        leading: Icon(
          Icons.eco_outlined,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        title: Text(tr('CO₂-Ersparnis')),
        subtitle: Text(
          tr('Für dieses Jahr liegen bei BahnBonus noch keine Daten vor.'),
        ),
      ),
    );
  }

  Widget _officialCo2Card(BuildContext context, DbBahnBonusCo2Balance balance) {
    final theme = Theme.of(context);
    final green = Colors.green.shade700;
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.eco, color: green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Offizielle CO₂-Bilanz {year}', {'year': balance.year}),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Chip(
                  label: Text('BahnBonus'),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide.none,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              tr('{weight} gespart', {
                'weight': _co2Weight(balance.reductionKg),
              }),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: green,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tr('gegenüber derselben Strecke mit dem Pkw'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _co2Detail(
                  context,
                  tr('Bahn'),
                  _co2Weight(balance.trainEmissionKg),
                ),
                _co2Detail(
                  context,
                  tr('Pkw'),
                  _co2Weight(balance.carEmissionKg),
                ),
                _co2Detail(
                  context,
                  trIn('Distanz', 'Strecke'),
                  '${_km(balance.travelDistanceKm)} km',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _co2Detail(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _localStatsEmptyCard(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Icon(
              Icons.insights,
              color: theme.colorScheme.onSurfaceVariant,
              size: 32,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Noch keine lokale Reisestatistik'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'Kilometer und Pünktlichkeit erscheinen nach deiner ersten abgeschlossenen gespeicherten Reise.',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _co2Weight(double kg) {
    if (kg >= 10000) {
      return '${NumberFormat('#,##0.0', L10n.intlLocale).format(kg / 1000)} t';
    }
    if (kg >= 100) {
      return '${NumberFormat('#,##0', L10n.intlLocale).format(kg.round())} kg';
    }
    return '${NumberFormat('#,##0.0', L10n.intlLocale).format(kg)} kg';
  }

  Widget _empty(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insights,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              tr('Noch keine Statistik'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Sobald eine deiner gespeicherten Reisen abgeschlossen ist, zählen wir hier Kilometer und Pünktlichkeit zusammen — lokal.',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _km(double km) {
    if (km >= 100) {
      return NumberFormat('#,##0', L10n.intlLocale).format(km.round());
    }
    return NumberFormat('#,##0.0', L10n.intlLocale).format(km);
  }

  /// Write the chosen export to a temp file and hand it to the system share
  /// sheet (#72). Purely local data — CSV of the stats or GeoJSON of the routes.
  Future<void> _export(BuildContext context, WidgetRef ref, String kind) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final stats = ref.read(travelStatsProvider);
      final splits = ref.read(purchasedSplitsProvider);
      final String content, name, subject;
      if (kind == 'geojson' || kind == 'gpx') {
        final journeys = [
          ...ref.read(libraryProvider).pastJourneys,
          ...ref.read(libraryProvider).upcomingJourneys,
        ].map((s) => s.journey).toList();
        final gpx = kind == 'gpx';
        content = gpx ? journeysToGpx(journeys) : journeysToGeoJson(journeys);
        name = 'besser-bahn-strecken.${gpx ? 'gpx' : 'geojson'}';
        subject = tr('Gefahrene Strecken ({format})', {
          'format': gpx ? 'GPX' : 'GeoJSON',
        });
      } else {
        content = statsToCsv(stats, splits);
        name = 'besser-bahn-statistik.csv';
        subject = tr('Reisestatistik (CSV)');
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsString(content);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], subject: subject),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(tr('Export fehlgeschlagen: {error}', {'error': e})),
        ),
      );
    }
  }

  Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Statistik zurücksetzen?')),
        content: Text(
          tr(
            'Alle gezählten Kilometer und Verspätungen werden gelöscht. Noch gespeicherte vergangene Reisen werden neu gezählt.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Abbrechen')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Zurücksetzen')),
          ),
        ],
      ),
    );
    if (ok == true) ref.read(travelStatsProvider.notifier).reset();
  }
}
