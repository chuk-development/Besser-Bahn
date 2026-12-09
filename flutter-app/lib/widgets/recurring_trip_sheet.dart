import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/extensions.dart';
import '../core/recurring_trips.dart';
import '../models/journey.dart';
import '../models/recurring_trip.dart';
import '../providers/recurring_trips_provider.dart';
import '../services/notification_service.dart';

/// German strings of the recurring-trip feature (#123), in one place for the
/// later i18n pass.
class RecurringTexts {
  RecurringTexts._();
  static const repeat = 'Wiederholen …';
  static const repeatSub = 'Täglich, werktags oder an festen Tagen';
  static const sheetTitle = 'Reise wiederholen';
  static const days = 'Wann';
  static const weekdays = 'Werktags';
  static const daily = 'Täglich';
  static const custom = 'Eigene Tage';
  static const lead = 'Benachrichtigen vor Abfahrt';
  static const mode = 'Benachrichtigung';
  static const modeDisruption = 'Nur bei Störung';
  static const modeDisruptionSub =
      'Verspätung, Ausfall, Gleiswechsel oder nicht im Fahrplan';
  static const modeAlways = 'Immer, mit Gleis';
  static const modeAlwaysSub = 'Jeden Tag, mit Gleis und Live-Verspätung';
  static const save = 'Speichern';
  static const remove = 'Nicht mehr wiederholen';
  static const saved = 'Wiederholung gespeichert';
  static const removed = 'Wiederholung entfernt';
  static const noDays = 'Wähle mindestens einen Tag.';
  static const section = 'Wiederholende Reisen';
  static const paused = 'pausiert';
  static const how =
      'Die App sucht die Fahrt jeden Tag kurz vor Abfahrt einmal und merkt sie '
      'sich. Das geht, wenn die App in den Stunden davor einmal offen war. '
      'Sonst kommt die Erinnerung aus dem Fahrplan.';

  static String minutes(int m) => '$m Min';
  static String summary(RecurringTrip t) =>
      '${RecurringTrips.patternLabel(t.weekdays)} · '
      '${t.leadMinutes} Min vorher · '
      '${t.mode == RecurringNotifyMode.always ? 'immer' : 'nur bei Störung'}';
}

const _leadChoices = [5, 10, 15, 20, 30, 45, 60];

/// Opens the settings sheet to make [journey] recurring (or edit/remove it).
Future<void> showRecurringTripSheet(
  BuildContext context,
  Journey journey, {
  RecurringTrip? existing,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _RecurringTripSheet(journey: journey, existing: existing),
);

class _RecurringTripSheet extends ConsumerStatefulWidget {
  final Journey journey;
  final RecurringTrip? existing;
  const _RecurringTripSheet({required this.journey, this.existing});

  @override
  ConsumerState<_RecurringTripSheet> createState() =>
      _RecurringTripSheetState();
}

class _RecurringTripSheetState extends ConsumerState<_RecurringTripSheet> {
  late Set<int> _days;
  late int _lead;
  late RecurringNotifyMode _mode;
  late RecurringPattern _pattern;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _days = {...(e?.weekdays ?? RecurringTrip.weekdaySet)};
    _lead = e?.leadMinutes ?? 15;
    _mode = e?.mode ?? RecurringNotifyMode.always;
    _pattern = e?.pattern ?? RecurringPattern.weekdays;
  }

  void _setPattern(RecurringPattern p) => setState(() {
    _pattern = p;
    if (p == RecurringPattern.weekdays) _days = {...RecurringTrip.weekdaySet};
    if (p == RecurringPattern.daily) _days = {...RecurringTrip.everyDay};
  });

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_days.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text(RecurringTexts.noDays)),
      );
      return;
    }
    Navigator.of(context).pop();
    await ref
        .read(recurringTripsProvider.notifier)
        .upsert(
          widget.existing?.template ?? widget.journey,
          weekdays: _days,
          leadMinutes: _lead,
          mode: _mode,
        );
    messenger.showSnackBar(const SnackBar(content: Text(RecurringTexts.saved)));
    NotificationService.requestPermissions();
  }

  Future<void> _remove() async {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    await ref.read(recurringTripsProvider.notifier).remove(widget.existing!.id);
    messenger.showSnackBar(
      const SnackBar(content: Text(RecurringTexts.removed)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final j = widget.existing?.template ?? widget.journey;
    final dep = j.plannedDeparture ?? j.departure;
    final leads = {..._leadChoices, _lead}.toList()..sort();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(RecurringTexts.sheetTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '${j.origin?.name ?? ''} → ${j.destination?.name ?? ''}'
              '${dep != null ? ' · ${dep.hhmm}' : ''}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text(RecurringTexts.days, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<RecurringPattern>(
              segments: const [
                ButtonSegment(
                  value: RecurringPattern.weekdays,
                  label: Text(RecurringTexts.weekdays),
                ),
                ButtonSegment(
                  value: RecurringPattern.daily,
                  label: Text(RecurringTexts.daily),
                ),
                ButtonSegment(
                  value: RecurringPattern.custom,
                  label: Text(RecurringTexts.custom),
                ),
              ],
              selected: {_pattern},
              showSelectedIcon: false,
              onSelectionChanged: (s) => _setPattern(s.first),
            ),
            if (_pattern == RecurringPattern.custom) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(RecurringTrips.weekdayShort[d]!),
                      tooltip: RecurringTrips.weekdayLong[d],
                      selected: _days.contains(d),
                      onSelected: (on) => setState(() {
                        on ? _days.add(d) : _days.remove(d);
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(RecurringTexts.lead, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in leads)
                  ChoiceChip(
                    label: Text(RecurringTexts.minutes(m)),
                    selected: _lead == m,
                    onSelected: (_) => setState(() => _lead = m),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(RecurringTexts.mode, style: theme.textTheme.titleSmall),
            RadioGroup<RecurringNotifyMode>(
              groupValue: _mode,
              onChanged: (m) => setState(() => _mode = m ?? _mode),
              child: const Column(
                children: [
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: RecurringNotifyMode.always,
                    title: Text(RecurringTexts.modeAlways),
                    subtitle: Text(RecurringTexts.modeAlwaysSub),
                  ),
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: RecurringNotifyMode.disruptionsOnly,
                    title: Text(RecurringTexts.modeDisruption),
                    subtitle: Text(RecurringTexts.modeDisruptionSub),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              RecurringTexts.how,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _save,
                child: const Text(RecurringTexts.save),
              ),
            ),
            if (widget.existing != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: _remove,
                  child: const Text(RecurringTexts.remove),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Row in the Reiseplan: "Wiederholen …", or the current pattern when the
/// trip already repeats. Tap opens the settings sheet.
class RecurringTripTile extends ConsumerWidget {
  final Journey journey;
  const RecurringTripTile({super.key, required this.journey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(recurringTripsProvider).trips;
    final existing = RecurringTrips.forJourney(trips, journey);
    return ListTile(
      leading: Icon(existing != null ? Icons.event_repeat : Icons.repeat),
      title: Text(
        existing != null ? RecurringTexts.section : RecurringTexts.repeat,
      ),
      subtitle: Text(
        existing != null
            ? RecurringTexts.summary(existing)
            : RecurringTexts.repeatSub,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showRecurringTripSheet(context, journey, existing: existing),
    );
  }
}

/// The "Wiederholende Reisen" block in the Reisen tab: one row per recurring
/// trip, with a pause switch; tap edits.
class RecurringTripsSection extends ConsumerWidget {
  final Widget Function(String title, int count) header;
  const RecurringTripsSection({super.key, required this.header});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(recurringTripsProvider).trips;
    if (trips.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header(RecurringTexts.section, trips.length),
        for (final t in trips) _RecurringRow(trip: t),
      ],
    );
  }
}

class _RecurringRow extends ConsumerWidget {
  final RecurringTrip trip;
  const _RecurringRow({required this.trip});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final j = trip.template;
    final dep = RecurringTrips.templateDeparture(trip);
    final time = dep != null ? '${dep.hhmm} ' : '';
    return ListTile(
      leading: const Icon(Icons.event_repeat),
      title: Text(
        '$time${RecurringTrips.lineLabel(trip)} · '
        '${j.origin?.name ?? ''} → ${j.destination?.name ?? ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        trip.enabled
            ? RecurringTexts.summary(trip)
            : '${RecurringTexts.summary(trip)} · ${RecurringTexts.paused}',
      ),
      trailing: Switch(
        value: trip.enabled,
        onChanged: (on) =>
            ref.read(recurringTripsProvider.notifier).setEnabled(trip.id, on),
      ),
      onTap: () => showRecurringTripSheet(context, j, existing: trip),
    );
  }
}
