import 'package:flutter/material.dart';

import '../core/app_log.dart';
import '../core/ticket_import/ticket_pdf.dart';
import '../l10n/l10n.dart';
import '../services/share_import_service.dart';
import 'add_ticket_dialog.dart';
import 'share_link_import_dialog.dart';

/// A PDF or text another app shared with Besser Bahn (#61): read it on the
/// device and open the matching check step — "Ticket hinzufügen" with the
/// fields filled in, or the share-link import. Nothing is sent before the
/// rider confirms.
Future<void> handleSharedImport(BuildContext context, SharedImport s) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void tell(String msg) =>
      messenger?.showSnackBar(SnackBar(content: Text(msg)));

  if (s.error != null) {
    tell(
      s.error == 'too_large'
          ? tr('Die Datei ist zu groß für ein Ticket.')
          : tr('Die Datei konnte nicht geöffnet werden.'),
    );
    return;
  }

  final TicketImportData data;
  final String source;
  if (s.pdf != null) {
    try {
      data = await readTicketPdf(s.pdf!);
    } on PdfTextException catch (e) {
      tell(e.message);
      return;
    } catch (e) {
      AppLog.log('shared pdf failed: ${e.runtimeType}', tag: 'ticket-import');
      tell(tr('Die PDF konnte nicht gelesen werden.'));
      return;
    }
    source = 'der PDF';
  } else {
    data = parseTicketText(s.text ?? '');
    source = 'dem geteilten Text';
  }
  AppLog.log(
    'shared ${s.pdf != null ? 'pdf' : 'text'}: '
    'order ${data.hasOrder ? 'found' : 'missing'}, '
    'link ${data.vbid != null ? 'found' : 'missing'}',
    tag: 'ticket-import',
  );
  if (!context.mounted) return;

  if (data.hasOrder || (data.nachname != null && data.vbid == null)) {
    await showAddTicketDialog(context, prefill: data, source: source);
  } else if (data.vbid != null) {
    await showShareLinkImport(context, s.text ?? data.vbid!);
  } else {
    tell(
      s.pdf != null
          ? tr('In der PDF steht keine Auftragsnummer. Ist es ein DB-Ticket?')
          : tr('Im Text steht keine Auftragsnummer und kein DB-Link.'),
    );
  }
}
