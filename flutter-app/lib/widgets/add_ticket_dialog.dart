import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_log.dart';
import '../core/ticket_import/ticket_pdf.dart';
import '../l10n/l10n.dart';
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
        count == 1
            ? tr('Ticket hinzugefügt')
            : tr('{n} Tickets hinzugefügt', {'n': count}),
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
    // [source] is a German phrase ("der PDF"); tr() maps it like any key.
    final src = {'source': tr(source)};
    final who = d.fullName != null && d.fullName != d.nachname
        ? ' ${tr('Reisende Person laut Ticket: {name}.', {'name': d.fullName})}'
        : '';
    final note = switch ((d.auftragsnummer == null, d.nachname == null)) {
      (false, false) => tr(
        'Aus {source} erkannt. Bitte prüfe beide Felder.',
        src,
      ),
      (true, false) => tr(
        'In {source} habe ich die Auftragsnummer nicht gefunden. Bitte ergänze das Feld.',
        src,
      ),
      (false, true) => tr(
        'In {source} habe ich den Nachnamen nicht gefunden. Bitte ergänze das Feld.',
        src,
      ),
      (true, true) => tr(
        'In {source} habe ich die Auftragsnummer und den Nachnamen nicht gefunden. Bitte ergänze die Felder.',
        src,
      ),
    };
    _note = '$note$who';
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
        setState(() => _error = tr('Die PDF konnte nicht gelesen werden.'));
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
      setState(() => _error = tr('Die Zwischenablage ist leer.'));
      return;
    }
    final data = parseTicketText(text);
    if (!data.hasOrder && data.nachname == null && data.vbid != null) {
      Navigator.of(context).pop(_OpenShareLink(text));
      return;
    }
    if (data.isEmpty) {
      setState(
        () => _error = tr(
          'Im kopierten Text steht keine Auftragsnummer und kein DB-Link.',
        ),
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
        setState(
          () => _error = tr('Ticket konnte nicht geladen werden: {error}', {
            'error': e,
          }),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(tr('Ticket hinzufügen')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Für Tickets ohne DB-Konto oder von jemand anderem. Die Auftragsnummer steht auf dem Ticket und in der Buchungsbestätigung.',
              ),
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
                  label: Text(tr('PDF wählen')),
                ),
                OutlinedButton.icon(
                  onPressed: _busy || _reading ? null : _pasteText,
                  icon: const Icon(Icons.content_paste),
                  label: Text(tr('Text einfügen')),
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
              decoration: InputDecoration(
                labelText: tr('Auftragsnummer'),
                hintText: tr('12 Ziffern, steht oben auf dem Ticket'),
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
              decoration: InputDecoration(
                labelText: tr('Nachname des Reisenden'),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'Das Ticket wird nur auf diesem Gerät gespeichert, nicht in deinem DB-Konto. Eine PDF wird nur hier gelesen, nicht hochgeladen und nicht gespeichert.',
              ),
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
          child: Text(tr('Abbrechen')),
        ),
        FilledButton(
          onPressed: _valid && !_busy ? _submit : null,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(tr('Hinzufügen')),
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
      title: Text(tr('Ticket entfernen?')),
      content: Text(
        tr(
          'Auftrag {order} wird von diesem Gerät entfernt. Das Ticket selbst bleibt gültig, du kannst es jederzeit wieder hinzufügen.',
          {'order': auftragsnummer},
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(tr('Abbrechen')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(tr('Entfernen')),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await ref.read(manualOrdersProvider.notifier).remove(auftragsnummer);
  return true;
}
