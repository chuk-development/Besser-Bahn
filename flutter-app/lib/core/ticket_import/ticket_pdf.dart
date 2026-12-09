import 'dart:isolate';
import 'dart:typed_data';

import 'pdf_text.dart';
import 'ticket_text_parser.dart';

export 'pdf_text.dart' show PdfTextException;
export 'ticket_text_parser.dart';

/// Reads a DB ticket / booking confirmation PDF on a background isolate and
/// parses it (#61). Everything happens on the device.
///
/// Throws [PdfTextException] with a message for the user.
Future<TicketImportData> readTicketPdf(Uint8List bytes) async {
  final text = await Isolate.run(() => extractPdfText(bytes));
  if (text.trim().isEmpty) {
    throw const PdfTextException(
      'Die PDF enthält keinen lesbaren Text (vielleicht ein Scan oder Foto).',
    );
  }
  return parseTicketText(text);
}
