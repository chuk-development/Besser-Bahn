import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/extensions.dart';
import '../l10n/l10n.dart';
import '../models/journey.dart';
import '../models/library_models.dart';
import '../providers/library_provider.dart';
import '../providers/service_providers.dart';
import '../router/app_router.dart';

enum _ShareAction { save, open }

/// "Reise teilen"-Link → lokale Reise (#61). Resolves the link through the
/// DB Navigator backend (`GET /angebote/verbindung/{vbid}` → recon), shows the
/// connection to check, then saves it to the library — without a ticket.
Future<void> showShareLinkImport(BuildContext context, String input) async {
  Journey? journey;
  final action = await showDialog<_ShareAction>(
    context: context,
    builder: (_) =>
        _ShareLinkImportDialog(input: input, onResolved: (j) => journey = j),
  );
  final j = journey;
  if (action == null || j == null || !context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  if (action == _ShareAction.save) {
    final key = SavedJourney(journey: j, savedAtMs: 0).key;
    final library = container.read(libraryProvider);
    final already = library.hasJourney(key);
    if (!already) container.read(libraryProvider.notifier).toggleJourney(j);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          already ? tr('Reise war schon gespeichert') : tr('Reise gespeichert'),
        ),
        action: SnackBarAction(
          label: tr('Öffnen'),
          onPressed: () =>
              container.read(appRouterProvider).push('/connection', extra: j),
        ),
      ),
    );
  } else {
    container.read(appRouterProvider).push('/connection', extra: j);
  }
}

class _ShareLinkImportDialog extends ConsumerStatefulWidget {
  const _ShareLinkImportDialog({required this.input, required this.onResolved});

  final String input;
  final ValueChanged<Journey> onResolved;

  @override
  ConsumerState<_ShareLinkImportDialog> createState() =>
      _ShareLinkImportDialogState();
}

class _ShareLinkImportDialogState
    extends ConsumerState<_ShareLinkImportDialog> {
  late final Future<Journey?> _future = ref
      .read(vendoServiceProvider)
      .resolveShareLink(widget.input)
      .then((j) {
        if (j != null) widget.onResolved(j);
        return j;
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<Journey?>(
      future: _future,
      builder: (context, snap) {
        final loading = snap.connectionState != ConnectionState.done;
        final journey = snap.data;
        Widget body;
        if (loading) {
          body = Row(
            children: [
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(tr('Verbindung wird geladen …'))),
            ],
          );
        } else if (journey == null) {
          body = Text(
            tr(
              'Aus dem Link ließ sich keine Verbindung laden. Vielleicht ist er abgelaufen oder die Fahrt liegt in der Vergangenheit.',
            ),
            style: theme.textTheme.bodyMedium,
          );
        } else {
          body = _summary(context, journey);
        }
        return AlertDialog(
          title: Text(tr('Reise importieren')),
          content: SingleChildScrollView(child: body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                journey == null && !loading ? tr('Schließen') : tr('Abbrechen'),
              ),
            ),
            if (journey != null) ...[
              TextButton(
                onPressed: () => Navigator.of(context).pop(_ShareAction.open),
                child: Text(tr('Ansehen')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(_ShareAction.save),
                child: Text(tr('Speichern')),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _summary(BuildContext context, Journey j) {
    final theme = Theme.of(context);
    final dep = j.plannedDeparture ?? j.departure;
    final arr = j.plannedArrival ?? j.arrival;
    final hm = DateFormat('HH:mm');
    final day = DateFormat(
      L10n.isEnglish ? 'EE d MMM yyyy' : 'EE, d.M.yyyy',
      L10n.intlLocale,
    );
    final trains = [
      for (final l in j.legs)
        if (!l.isWalking && l.line != null) l.line!.displayName,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${j.origin?.name ?? '?'} → ${j.destination?.name ?? '?'}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        if (dep != null)
          Text(
            '${day.format(dep.berlin)} · ${hm.format(dep.berlin)}'
            '${arr != null ? ' – ${hm.format(arr.berlin)}' : ''}',
          ),
        if (trains.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(trains.join(' · '), style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: 12),
        Text(
          tr(
            'Die Reise wird ohne Ticket nur auf diesem Gerät gespeichert. Hast du ein Ticket, importiere lieber die Ticket-PDF.',
          ),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
