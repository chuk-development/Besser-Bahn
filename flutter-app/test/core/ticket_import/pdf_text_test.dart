import 'dart:convert';
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'package:besser_bahn/core/ticket_import/pdf_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds a small PDF from numbered objects. A `String` is written as-is, a
/// `(dict, content)` record becomes a FlateDecode stream.
Uint8List buildPdf(Map<int, Object> objects, {String trailer = ''}) {
  final out = BytesBuilder();
  out.add(latin1.encode('%PDF-1.7\n%\xe2\xe3\xcf\xd3\n'));
  for (final e in objects.entries) {
    out.add(latin1.encode('${e.key} 0 obj\n'));
    final v = e.value;
    if (v is (String, List<int>)) {
      final z = ZLibEncoder().convert(v.$2);
      out.add(
        latin1.encode(
          '<< ${v.$1} /Filter /FlateDecode /Length ${z.length} >>\nstream\n',
        ),
      );
      out.add(z);
      out.add(latin1.encode('\nendstream'));
    } else {
      out.add(latin1.encode(v as String));
    }
    out.add(latin1.encode('\nendobj\n'));
  }
  out.add(latin1.encode('trailer\n<< /Root 1 0 R $trailer >>\n%%EOF\n'));
  return out.toBytes();
}

void main() {
  test('reads WinAnsi text, Type0 text via ToUnicode and an object stream', () {
    // Type0 font: glyph id = code point + 0x100, mapped back by ToUnicode.
    const name = 'Reisende: Max Müller';
    final codes = name.codeUnits.map((c) => c + 0x100).toList();
    final bfchar = StringBuffer();
    for (final c in codes.toSet()) {
      bfchar.writeln(
        '<${c.toRadixString(16).padLeft(4, '0')}> <${(c - 0x100).toRadixString(16).padLeft(4, '0')}>',
      );
    }
    final cmap =
        '''
/CIDInit /ProcSet findresource begin 12 dict begin begincmap
1 begincodespacerange <0000> <FFFF> endcodespacerange
${codes.toSet().length} beginbfchar
$bfchar endbfchar
endcmap end end''';
    final glyphHex = codes
        .map((c) => c.toRadixString(16).padLeft(4, '0'))
        .join();

    final content =
        '''
BT /F1 10 Tf 50 800 Td (Online-Ticket) Tj
0 -14 Td (Auftragsnummer: 5520 1345 0398) Tj
/F2 10 Tf 0 -14 Td <$glyphHex> Tj
/F1 10 Tf 0 -14 Td [(Gro) 20 (\\337e) -600 (Fahrt)] TJ
ET
BT /F1 10 Tf 1 0 0 1 50 700 Tm (A) Tj 1 0 0 1 55.6 700 Tm (B) Tj
1 0 0 1 61.2 700 Tm (C) Tj ET''';

    // Font 6 lives inside the object stream 20.
    const font6 =
        '<< /Type /Font /Subtype /Type0 /BaseFont /X /Encoding /Identity-H '
        '/DescendantFonts [8 0 R] /ToUnicode 7 0 R >>';
    final objStm = '6 0 $font6';
    final pdf = buildPdf({
      1: '<< /Type /Catalog /Pages 2 0 R >>',
      2: '<< /Type /Pages /Kids [3 0 R] /Count 1 /Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>',
      3: '<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>',
      4: ('', utf8.encode(content)),
      5: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
      7: ('', latin1.encode(cmap)),
      8: '<< /Type /Font /Subtype /CIDFontType2 /DW 500 >>',
      20: ('/Type /ObjStm /N 1 /First ${'6 0 '.length}', latin1.encode(objStm)),
    });
    final text = extractPdfText(pdf);
    expect(text, contains('Online-Ticket'));
    expect(text, contains('Auftragsnummer: 5520 1345 0398'));
    expect(text, contains(name));
    expect(text, contains('Große Fahrt'));
    // Letters placed one by one at their advance width stay one word.
    expect(text, contains('ABC'));
    expect(text.split('\n'), hasLength(5));
  });

  test('refuses encrypted and non-PDF input with a message', () {
    final enc = buildPdf({
      1: '<< /Type /Catalog /Pages 2 0 R >>',
      2: '<< /Type /Pages /Kids [] /Count 0 >>',
      9: '<< /Filter /Standard /V 2 >>',
    }, trailer: '/Encrypt 9 0 R');
    expect(() => extractPdfText(enc), throwsA(isA<PdfTextException>()));
    expect(
      () => extractPdfText(Uint8List.fromList(utf8.encode('hello world'))),
      throwsA(isA<PdfTextException>()),
    );
  });

  test('simple font with a 2-byte codespace CMap stays single-byte', () {
    // InDesign writes <0000> <FFFF> for simple fonts.
    const cmap = '''
begincmap 1 begincodespacerange <0000> <FFFF> endcodespacerange
2 beginbfchar <41> <0058> <42> <0059> endbfchar endcmap''';
    final pdf = buildPdf({
      1: '<< /Type /Catalog /Pages 2 0 R >>',
      2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      3: '<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
      4: ('', latin1.encode('BT /F1 12 Tf 10 10 Td (AB) Tj ET')),
      5: '<< /Type /Font /Subtype /Type1 /ToUnicode 6 0 R >>',
      6: ('', latin1.encode(cmap)),
    });
    expect(extractPdfText(pdf), 'XY');
  });
}
