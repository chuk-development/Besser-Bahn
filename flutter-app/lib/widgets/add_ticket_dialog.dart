import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_log.dart';
import '../core/ticket_import/ticket_pdf.dart';
import '../providers/account_provider.dart';
import '../services/db_account_service.dart';
import 'share_link_import_dialog.dart';

/// "Ticket hinzufügen": load a ticket someone else bought for you (or one
/// booked without an account) by its order number and the traveller's surname
/// — the same lookup as DB Navigator's function of that name.
///
/// Like in Navigator, the ticket is stored on this device only. DB does not
/// attach it to the signed-in account, which is why adding it in Navigator
/// never made it show up here.
///
/// Both fields can also come from a ticket PDF, a booking e-mail or a shared
/// text (#61): [prefill] fills them, the rider checks them and only then is
/// anything sent to DB. [source] names where they came from ("der PDF").
Future<void> showAddTicketDialog(
  BuildContext context, {
  TicketImportData? prefill,
  String? source,
}) async {
  final result = await showDialog<Object>(
    context: context,
    builder: (_) => _AddTicketDialog(prefill: prefill, source: source),
  );
  if (result == null || !context.mounted) return;
  if (result is _OpenShareLink) {
    await showShareLinkImport(context, result.input);
    return;
  }
  final count = result as int;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        count == 1 ? 'Ticket hinzugefügt' : '$count Tickets hinzugefügt',
      ),
    ),
  );
}

/// The text held no order, only a "Reise teilen" link: import that instead.
class _OpenShareLink {
  const _OpenShareLink(this.input);
  final String input;
}

class _AddTicketDialog extends ConsumerStatefulWidget {
  const _AddTicketDialog({this.prefill, this.source});

  final TicketImportData? prefill;
  final String? source;

  @override
  ConsumerState<_AddTicketDialog> createState() => _AddTicketDialogState();
}

class _AddTicketDialogState extends ConsumerState<_AddTicketDialog> {
  final _nr = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  bool _reading = false;
  String? _error;

  /// Shown above the fields after an import: where they came from and what
  /// to check.
  String? _note;

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    if (p != null) _apply(p, widget.source ?? 'dem Text');
  }

  /// Fills the fields from [d] and says what was found.
  void _apply(TicketImportData d, String source) {
    if (d.auftragsnummer != null) _nr.text = d.auftragsnummer!;
    if (d.nachname != null) _name.text = d.nachname!;
    final missing = [
      if (d.auftragsnummer == null) 'die Auftragsnummer',
      if (d.nachname == null) 'den Nachnamen',
    ];
    final who = d.fullName != null && d.fullName != d.nachname
        ? ' Reisende Person laut Ticket: ${d.fullName}.'
        : '';
    _note = missing.isEmpty
        ? 'Aus $source erkannt. Bitte prüfe beide Felder.$who'
        : 'In $source habe ich ${missing.join(' und ')} nicht gefunden. '
              'Bitte ergänze ${missing.length == 1 ? 'das Feld' : 'die Felder'}.$who';
    _error = null;
  }

  /// "PDF wählen": a DB ticket or booking confirmation, read on the device.
  Future<void> _pickPdf() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null || !mounted) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final data = await readTicketPdf(await file.readAsBytes());
      AppLog.log(
        'ticket pdf read: order ${data.hasOrder ? 'found' : 'missing'}, '
        'name ${data.nachname != null ? 'found' : 'missing'}',
        tag: 'ticket-import',
      );
      if (!mounted) return;
      if (!data.hasOrder && data.nachname == null && data.vbid != null) {
        Navigator.of(context).pop(_OpenShareLink(data.vbid!));
        return;
      }
      setState(() => _apply(data, 'der PDF'));
    } on PdfTextException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      AppLog.log(
        'ticket pdf read failed: ${e.runtimeType}',
        tag: 'ticket-import',
      );
      if (mounted) {
        setState(() => _error = 'Die PDF konnte nicht gelesen werden.');
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  /// "Text einfügen": a booking e-mail or a shared message from the clipboard.
  Future<void> _pasteText() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clip?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      setState(() => _error = 'Die Zwischenablage ist leer.');
      return;
    }
    final data = parseTicketText(text);
    if (!data.hasOrder && data.nachname == null && data.vbid != null) {
      Navigator.of(context).pop(_OpenShareLink(text));
      return;
    }
    if (data.isEmpty) {
      setState(
        () => _error =
            'Im kopierten Text steht keine Auftragsnummer und kein DB-Link.',
      );
      return;
    }
    setState(() => _apply(data, 'dem kopierten Text'));
  }

  @override
  void dispose() {
    _nr.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _valid =>
      _nr.text.replaceAll(RegExp(r'\s'), '').length >= 6 &&
      _name.text.trim().isNotEmpty;

  Future<void> _submit() async {
    if (!_valid || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final count = await ref
          .read(manualOrdersProvider.notifier)
          .add(_nr.text, _name.text);
      if (mounted) Navigator.of(context).pop(count);
    } on DbManualOrderException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Ticket konnte nicht geladen werden: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Ticket hinzufügen'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Für Tickets ohne DB-Konto oder von jemand anderem. Die '
              'Auftragsnummer steht auf dem Ticket und in der '
              'Buchungsbestätigung.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy || _reading ? null : _pickPdf,
                  icon: _reading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('PDF wählen'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy || _reading ? null : _pasteText,
                  icon: const Icon(Icons.content_paste),
                  label: const Text('Text einfügen'),
                ),
              ],
            ),
            if (_note != null) ...[
              const SizedBox(height: 12),
              Text(
                _note!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _nr,
              enabled: !_busy,
              autofocus: widget.prefill == null,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z ]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Auftragsnummer',
                hintText: '12 Ziffern, steht oben auf dem Ticket',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              enabled: !_busy,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.familyName],
              decoration: const InputDecoration(
                labelText: 'Nachname des Reisenden',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            Text(
              'Das Ticket wird nur auf diesem Gerät gespeichert, nicht in '
              'deinem DB-Konto. Eine PDF wird nur hier gelesen, nicht '
              'hochgeladen und nicht gespeichert.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _valid && !_busy ? _submit : null,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Hinzufügen'),
        ),
      ],
    );
  }
}

/// Asks, then removes an added ticket from this device. Returns true when it
/// was removed.
Future<bool> confirmRemoveManualTicket(
  BuildContext context,
  WidgetRef ref,
  String auftragsnummer,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Ticket entfernen?'),
      content: Text(
        'Auftrag $auftragsnummer wird von diesem Gerät entfernt. Das Ticket '
        'selbst bleibt gültig, du kannst es jederzeit wieder hinzufügen.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Entfernen'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await ref.read(manualOrdersProvider.notifier).remove(auftragsnummer);
  return true;
}
