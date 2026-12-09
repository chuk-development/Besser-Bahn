import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';
import '../../l10n/l10n.dart';

/// Minimal on-device PDF text extraction, pure Dart (#61).
///
/// Enough to read a DB ticket or a booking confirmation: it finds every
/// object (also inside object streams), inflates FlateDecode streams, walks
/// the pages and replays the text operators of their content streams. Text
/// is mapped to Unicode through the fonts' ToUnicode CMaps, `/Differences`
/// glyph names or WinAnsi.
///
/// No PDFium, no platform channel, no network: the file never leaves the
/// device. Layout is not reconstructed beyond "new line when the text line
/// moves" — the ticket parser only needs labels and values in order.
///
/// Throws [PdfTextException] on encrypted or unreadable files.
String extractPdfText(Uint8List bytes) => _PdfDoc(bytes).text();

class PdfTextException implements Exception {
  /// [_de] is the German text. It is translated when read, not when thrown:
  /// the PDF is parsed on a background isolate, which has no language set.
  const PdfTextException(this._de);
  final String _de;

  /// The message in the app's language. The keys are in `l10n/en/core.dart`.
  String get message => tr(_de);
  @override
  String toString() => message;
}

// --- objects -----------------------------------------------------------------

class _Name {
  const _Name(this.v);
  final String v;
  @override
  bool operator ==(Object o) => o is _Name && o.v == v;
  @override
  int get hashCode => v.hashCode;
  @override
  String toString() => '/$v';
}

class _Ref {
  const _Ref(this.n, this.g);
  final int n;
  final int g;
}

class _Str {
  const _Str(this.bytes);
  final Uint8List bytes;
}

class _Op {
  const _Op(this.v);
  final String v;
}

class _Stream {
  _Stream(this.dict, this.raw);
  final Map<String, Object?> dict;
  final Uint8List raw;
  Uint8List? _decoded;
}

const _dictEnd = _Op('>>');
const _arrEnd = _Op(']');

// --- lexer -------------------------------------------------------------------

bool _isWs(int c) =>
    c == 0x20 || c == 0x0a || c == 0x0d || c == 0x09 || c == 0x0c || c == 0;

bool _isDelim(int c) =>
    c == 0x28 || // (
    c == 0x29 || // )
    c == 0x3c || // <
    c == 0x3e || // >
    c == 0x5b || // [
    c == 0x5d || // ]
    c == 0x7b || // {
    c == 0x7d || // }
    c == 0x2f || // /
    c == 0x25; // %

class _Lexer {
  _Lexer(this.b, [this.pos = 0]);
  final Uint8List b;
  int pos;

  bool get atEnd => pos >= b.length;

  void skipWs() {
    while (pos < b.length) {
      final c = b[pos];
      if (_isWs(c)) {
        pos++;
      } else if (c == 0x25) {
        while (pos < b.length && b[pos] != 0x0a && b[pos] != 0x0d) {
          pos++;
        }
      } else {
        break;
      }
    }
  }

  /// One object, or an [_Op] for a bare keyword / closing delimiter. Null at
  /// the end of the input.
  Object? next() {
    skipWs();
    if (pos >= b.length) return null;
    final c = b[pos];
    if (c == 0x2f) return _name();
    if (c == 0x28) return _literal();
    if (c == 0x3c) {
      if (pos + 1 < b.length && b[pos + 1] == 0x3c) {
        pos += 2;
        return _dict();
      }
      return _hex();
    }
    if (c == 0x3e) {
      pos += (pos + 1 < b.length && b[pos + 1] == 0x3e) ? 2 : 1;
      return _dictEnd;
    }
    if (c == 0x5b) {
      pos++;
      return _array();
    }
    if (c == 0x5d) {
      pos++;
      return _arrEnd;
    }
    if (c == 0x7b || c == 0x7d) {
      pos++;
      return _Op(String.fromCharCode(c));
    }
    final start = pos;
    while (pos < b.length && !_isWs(b[pos]) && !_isDelim(b[pos])) {
      pos++;
    }
    if (pos == start) {
      pos++;
      return const _Op('');
    }
    final word = latin1.decode(b.sublist(start, pos));
    final n = num.tryParse(word);
    if (n != null) return _maybeRef(n);
    switch (word) {
      case 'true':
        return true;
      case 'false':
        return false;
      case 'null':
        return null;
    }
    return _Op(word);
  }

  /// `n g R` is a reference; anything else leaves the lexer after [n].
  Object _maybeRef(num n) {
    if (n is! int || n < 0) return n;
    final save = pos;
    skipWs();
    final s2 = pos;
    while (pos < b.length && b[pos] >= 0x30 && b[pos] <= 0x39) {
      pos++;
    }
    if (pos > s2) {
      final g = int.parse(latin1.decode(b.sublist(s2, pos)));
      skipWs();
      if (pos < b.length &&
          b[pos] == 0x52 && // R
          (pos + 1 >= b.length || _isWs(b[pos + 1]) || _isDelim(b[pos + 1]))) {
        pos++;
        return _Ref(n, g);
      }
    }
    pos = save;
    return n;
  }

  _Name _name() {
    pos++;
    final out = <int>[];
    while (pos < b.length && !_isWs(b[pos]) && !_isDelim(b[pos])) {
      final c = b[pos];
      if (c == 0x23 && pos + 2 < b.length) {
        final h = int.tryParse(
          latin1.decode(b.sublist(pos + 1, pos + 3)),
          radix: 16,
        );
        if (h != null) {
          out.add(h);
          pos += 3;
          continue;
        }
      }
      out.add(c);
      pos++;
    }
    return _Name(latin1.decode(out));
  }

  _Str _literal() {
    pos++;
    final out = BytesBuilder(copy: false);
    var depth = 1;
    while (pos < b.length) {
      final c = b[pos++];
      if (c == 0x5c) {
        if (pos >= b.length) break;
        final e = b[pos++];
        switch (e) {
          case 0x6e:
            out.addByte(0x0a);
          case 0x72:
            out.addByte(0x0d);
          case 0x74:
            out.addByte(0x09);
          case 0x62:
            out.addByte(0x08);
          case 0x66:
            out.addByte(0x0c);
          case 0x0d:
            if (pos < b.length && b[pos] == 0x0a) pos++;
          case 0x0a:
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              var v = e - 0x30;
              for (var i = 0; i < 2; i++) {
                if (pos < b.length && b[pos] >= 0x30 && b[pos] <= 0x37) {
                  v = v * 8 + (b[pos++] - 0x30);
                }
              }
              out.addByte(v & 0xff);
            } else {
              out.addByte(e);
            }
        }
      } else if (c == 0x28) {
        depth++;
        out.addByte(c);
      } else if (c == 0x29) {
        if (--depth == 0) break;
        out.addByte(c);
      } else {
        out.addByte(c);
      }
    }
    return _Str(out.toBytes());
  }

  _Str _hex() {
    pos++;
    final digits = <int>[];
    while (pos < b.length && b[pos] != 0x3e) {
      final c = b[pos++];
      final v = _hexVal(c);
      if (v >= 0) digits.add(v);
    }
    pos++;
    if (digits.length.isOdd) digits.add(0);
    final out = Uint8List(digits.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = digits[2 * i] * 16 + digits[2 * i + 1];
    }
    return _Str(out);
  }

  Map<String, Object?> _dict() {
    final m = <String, Object?>{};
    while (true) {
      final k = next();
      if (k == null || identical(k, _dictEnd)) break;
      if (k is! _Name) continue;
      final v = next();
      if (identical(v, _dictEnd)) break;
      m[k.v] = v;
    }
    return m;
  }

  List<Object?> _array() {
    final l = <Object?>[];
    while (true) {
      if (atEnd) break;
      final v = next();
      if (identical(v, _arrEnd)) break;
      if (v == null && atEnd) break;
      l.add(v);
    }
    return l;
  }
}

int _hexVal(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x37;
  if (c >= 0x61 && c <= 0x66) return c - 0x57;
  return -1;
}

int _indexOf(Uint8List b, List<int> needle, int from) {
  outer:
  for (var i = from; i <= b.length - needle.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (b[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}

// --- document ----------------------------------------------------------------

final _endstream = ascii.encode('endstream');

class _PdfDoc {
  _PdfDoc(this.bytes) {
    if (bytes.length < 8 || latin1.decode(bytes.sublist(0, 5)) != '%PDF-') {
      // Some generators put junk before the header; accept it if it is near.
      final head = latin1.decode(
        bytes.sublist(0, bytes.length < 1024 ? bytes.length : 1024),
      );
      if (!head.contains('%PDF-')) {
        throw const PdfTextException('Das ist keine PDF-Datei.');
      }
    }
    _scan();
  }

  final Uint8List bytes;
  final _objs = <int, Object?>{};
  final _fonts = <Object, _Font>{};

  void _scan() {
    final s = latin1.decode(bytes);
    if (RegExp(r'/Encrypt\s+\d+\s+\d+\s+R').hasMatch(s) ||
        RegExp(r'/Encrypt\s*<<').hasMatch(s)) {
      throw const PdfTextException(
        'Die PDF ist verschlüsselt und kann nicht gelesen werden.',
      );
    }
    var skipUntil = 0;
    for (final m in _objHeaders(s)) {
      if (m.start < skipUntil) continue;
      final n = m.num;
      final lx = _Lexer(bytes, m.end);
      Object? v;
      try {
        v = lx.next();
      } catch (_) {
        continue;
      }
      lx.skipWs();
      if (v is Map<String, Object?> && _startsWith(lx.pos, 'stream')) {
        var start = lx.pos + 6;
        if (start < bytes.length && bytes[start] == 0x0d) start++;
        if (start < bytes.length && bytes[start] == 0x0a) start++;
        var end = -1;
        final len = v['Length'];
        if (len is int && start + len <= bytes.length) {
          var p = start + len;
          while (p < bytes.length && _isWs(bytes[p])) {
            p++;
          }
          if (_startsWith(p, 'endstream')) end = start + len;
        }
        if (end < 0) {
          end = _indexOf(bytes, _endstream, start);
          if (end < 0) continue;
          var e = end;
          if (e > start && bytes[e - 1] == 0x0a) e--;
          if (e > start && bytes[e - 1] == 0x0d) e--;
          skipUntil = end;
          end = e;
        } else {
          skipUntil = end;
        }
        v = _Stream(v, Uint8List.sublistView(bytes, start, end));
      } else {
        skipUntil = lx.pos;
      }
      _objs[n] = v; // later definitions (incremental updates) win
    }
    // Objects packed into object streams.
    for (final o in _objs.values.toList()) {
      if (o is! _Stream) continue;
      if ((o.dict['Type'] as _Name?)?.v != 'ObjStm') continue;
      _unpackObjStm(o);
    }
  }

  /// Every `<num> <gen> obj` header in [s], found by searching for "obj"
  /// and reading the numbers backwards. (A regex with `\d+\s+\d+` takes
  /// seconds on binary streams.)
  Iterable<({int start, int end, int num})> _objHeaders(String s) sync* {
    bool digit(int c) => c >= 0x30 && c <= 0x39;
    var i = s.indexOf('obj');
    while (i >= 0) {
      final after = i + 3;
      final endOk =
          after >= s.length ||
          _isWs(s.codeUnitAt(after)) ||
          _isDelim(s.codeUnitAt(after));
      var p = i - 1;
      if (endOk && p >= 0 && _isWs(s.codeUnitAt(p))) {
        while (p >= 0 && _isWs(s.codeUnitAt(p))) {
          p--;
        }
        final genEnd = p;
        while (p >= 0 && digit(s.codeUnitAt(p))) {
          p--;
        }
        if (p < genEnd && p >= 0 && _isWs(s.codeUnitAt(p))) {
          while (p >= 0 && _isWs(s.codeUnitAt(p))) {
            p--;
          }
          final numEnd = p;
          while (p >= 0 && digit(s.codeUnitAt(p)) && numEnd - p < 10) {
            p--;
          }
          if (p < numEnd &&
              (p < 0 || _isWs(s.codeUnitAt(p)) || _isDelim(s.codeUnitAt(p)))) {
            yield (
              start: p + 1,
              end: after,
              num: int.parse(s.substring(p + 1, numEnd + 1)),
            );
          }
        }
      }
      i = s.indexOf('obj', after);
    }
  }

  bool _startsWith(int p, String word) {
    if (p + word.length > bytes.length) return false;
    for (var i = 0; i < word.length; i++) {
      if (bytes[p + i] != word.codeUnitAt(i)) return false;
    }
    return true;
  }

  void _unpackObjStm(_Stream st) {
    final data = _decode(st);
    if (data == null) return;
    final count = _resolve(st.dict['N']);
    final first = _resolve(st.dict['First']);
    if (count is! int || first is! int) return;
    final head = _Lexer(data);
    final pairs = <(int, int)>[];
    for (var i = 0; i < count; i++) {
      final num = head.next();
      final off = head.next();
      if (num is! int || off is! int) break;
      pairs.add((num, off));
    }
    for (final (num, off) in pairs) {
      if (_objs.containsKey(num) && _objs[num] != null) continue;
      if (first + off >= data.length) continue;
      try {
        _objs[num] = _Lexer(data, first + off).next();
      } catch (_) {}
    }
  }

  Object? _resolve(Object? o, [int depth = 0]) {
    while (o is _Ref && depth++ < 32) {
      o = _objs[o.n];
    }
    return o;
  }

  Map<String, Object?>? _dictOf(Object? o) {
    final r = _resolve(o);
    if (r is Map<String, Object?>) return r;
    if (r is _Stream) return r.dict;
    return null;
  }

  Uint8List? _decode(_Stream st) {
    if (st._decoded != null) return st._decoded;
    final f = _resolve(st.dict['Filter']);
    final filters = <String>[
      if (f is _Name) f.v,
      if (f is List) ...f.map(_resolve).whereType<_Name>().map((n) => n.v),
    ];
    Uint8List data = st.raw;
    for (final name in filters) {
      if (name == 'FlateDecode' || name == 'Fl') {
        final out = _inflate(data);
        if (out == null) return null;
        data = out;
      } else if (name == 'ASCIIHexDecode' || name == 'AHx') {
        data = _Lexer(Uint8List.fromList([0x3c, ...data, 0x3e]))._hex().bytes;
      } else if (name == 'ASCII85Decode' || name == 'A85') {
        data = _ascii85(data);
      } else {
        return null; // images (DCT, CCITT, JBIG2 …) carry no text
      }
    }
    return st._decoded = data;
  }

  static Uint8List? _inflate(Uint8List data) {
    try {
      return Uint8List.fromList(ZLibDecoder().convert(data));
    } catch (_) {}
    if (data.length > 2) {
      try {
        return Uint8List.fromList(
          ZLibDecoder(raw: true).convert(Uint8List.sublistView(data, 2)),
        );
      } catch (_) {}
    }
    return null;
  }

  static Uint8List _ascii85(Uint8List data) {
    final out = BytesBuilder(copy: false);
    final group = <int>[];
    for (var i = 0; i < data.length; i++) {
      final c = data[i];
      if (c == 0x7e) break; // ~>
      if (_isWs(c)) continue;
      if (c == 0x7a && group.isEmpty) {
        out.add(const [0, 0, 0, 0]);
        continue;
      }
      if (c < 0x21 || c > 0x75) continue;
      group.add(c - 0x21);
      if (group.length == 5) {
        var v = 0;
        for (final g in group) {
          v = v * 85 + g;
        }
        out.add([
          (v >> 24) & 0xff,
          (v >> 16) & 0xff,
          (v >> 8) & 0xff,
          v & 0xff,
        ]);
        group.clear();
      }
    }
    if (group.isNotEmpty) {
      final n = group.length;
      while (group.length < 5) {
        group.add(84);
      }
      var v = 0;
      for (final g in group) {
        v = v * 85 + g;
      }
      final four = [
        (v >> 24) & 0xff,
        (v >> 16) & 0xff,
        (v >> 8) & 0xff,
        v & 0xff,
      ];
      out.add(four.sublist(0, n - 1));
    }
    return out.toBytes();
  }

  // --- pages ---------------------------------------------------------------

  String text() {
    final pages = <Map<String, Object?>>[];
    final root = _rootPages();
    if (root != null) _collectPages(root, pages, {}, 0);
    if (pages.isEmpty) {
      // No usable page tree: take every /Type /Page in file order.
      for (final o in _objs.values) {
        final d = o is Map<String, Object?> ? o : null;
        if ((d?['Type'] as _Name?)?.v == 'Page') pages.add(d!);
      }
    }
    final out = StringBuffer();
    for (final p in pages) {
      final res = _inherited(p, 'Resources');
      final contents = _resolve(p['Contents']);
      final streams = <_Stream>[
        if (contents is _Stream) contents,
        if (contents is List) ...contents.map(_resolve).whereType<_Stream>(),
      ];
      // Content may be split across streams at any token boundary: join them.
      final joined = BytesBuilder(copy: false);
      for (final st in streams) {
        final d = _decode(st);
        if (d == null) continue;
        joined.add(d);
        joined.addByte(0x0a);
      }
      final page = _TextSink();
      _run(joined.toBytes(), _dictOf(res), page, 0);
      final t = page.toString().trim();
      if (t.isNotEmpty) {
        if (out.isNotEmpty) out.write('\n\n');
        out.write(t);
      }
    }
    return out.toString();
  }

  Map<String, Object?>? _rootPages() {
    for (final o in _objs.values) {
      final d = o is Map<String, Object?> ? o : null;
      if ((d?['Type'] as _Name?)?.v == 'Catalog') {
        return _dictOf(d!['Pages']);
      }
    }
    return null;
  }

  void _collectPages(
    Map<String, Object?> node,
    List<Map<String, Object?>> out,
    Set<Map<String, Object?>> seen,
    int depth,
  ) {
    if (depth > 64 || !seen.add(node)) return;
    final type = (node['Type'] as _Name?)?.v;
    if (type == 'Page' || (type == null && node.containsKey('Contents'))) {
      out.add(node);
      return;
    }
    final kids = _resolve(node['Kids']);
    if (kids is! List) return;
    for (final k in kids) {
      final d = _dictOf(k);
      if (d != null) _collectPages(d, out, seen, depth + 1);
    }
  }

  Object? _inherited(Map<String, Object?> page, String key) {
    Map<String, Object?>? n = page;
    for (var i = 0; n != null && i < 64; i++) {
      if (n.containsKey(key)) return n[key];
      n = _dictOf(n['Parent']);
    }
    return null;
  }

  // --- content stream ------------------------------------------------------

  void _run(
    Uint8List data,
    Map<String, Object?>? res,
    _TextSink sink,
    int depth,
  ) {
    if (depth > 8) return;
    final fontRes = _dictOf(res?['Font']);
    final xobjRes = _dictOf(res?['XObject']);
    final lx = _Lexer(data);
    final operands = <Object?>[];
    double n(int i) => i < operands.length && operands[i] is num
        ? (operands[i] as num).toDouble()
        : 0;
    while (!lx.atEnd) {
      final t = lx.next();
      if (t is! _Op) {
        if (t == null && lx.atEnd) break;
        operands.add(t);
        continue;
      }
      switch (t.v) {
        case 'BT':
          sink.beginText();
        case 'Tf':
          if (operands.length >= 2 && operands[0] is _Name) {
            sink.font = _font(fontRes?[(operands[0] as _Name).v]);
            sink.fontSize = n(1);
          }
        case 'TL':
          sink.leading = n(0);
        case 'Tc':
          sink.charSpace = n(0);
        case 'Tw':
          sink.wordSpace = n(0);
        case 'Tz':
          sink.hScale = n(0) / 100;
        case 'Td':
          sink.translate(n(0), n(1));
        case 'TD':
          sink.leading = -n(1);
          sink.translate(n(0), n(1));
        case 'Tm':
          sink.setMatrix([for (var i = 0; i < 6; i++) n(i)]);
        case 'T*':
          sink.translate(0, -sink.leading);
        case 'Tj':
          if (operands.isNotEmpty && operands.last is _Str) {
            sink.show(operands.last as _Str);
          }
        case "'":
        case '"':
          if (t.v == '"' && operands.length >= 3) {
            sink.wordSpace = n(0);
            sink.charSpace = n(1);
          }
          sink.translate(0, -sink.leading);
          if (operands.isNotEmpty && operands.last is _Str) {
            sink.show(operands.last as _Str);
          }
        case 'TJ':
          if (operands.isNotEmpty && operands.last is List) {
            for (final e in operands.last as List) {
              if (e is _Str) {
                sink.show(e);
              } else if (e is num) {
                sink.kern(e.toDouble());
              }
            }
          }
        case 'Do':
          if (operands.isNotEmpty && operands.last is _Name) {
            final x = _resolve(xobjRes?[(operands.last as _Name).v]);
            if (x is _Stream && (x.dict['Subtype'] as _Name?)?.v == 'Form') {
              final d = _decode(x);
              if (d != null) {
                sink.newLine();
                final saved = sink.save();
                _run(d, _dictOf(x.dict['Resources']) ?? res, sink, depth + 1);
                sink.restore(saved);
              }
            }
          }
        case 'BI':
          // Inline image: skip its binary data up to " EI".
          final id = _indexOf(data, ascii.encode('ID'), lx.pos);
          if (id < 0) return;
          var p = id + 2;
          while (p < data.length - 2) {
            if (_isWs(data[p]) &&
                data[p + 1] == 0x45 &&
                data[p + 2] == 0x49 &&
                (p + 3 >= data.length || _isWs(data[p + 3]))) {
              break;
            }
            p++;
          }
          lx.pos = p + 3;
      }
      operands.clear();
    }
  }

  _Font? _font(Object? ref) {
    if (ref == null) return null;
    final key = ref is _Ref ? ref.n : ref;
    final cached = _fonts[key];
    if (cached != null) return cached;
    final d = _dictOf(ref);
    if (d == null) return null;
    return _fonts[key] = _Font.build(d, this);
  }
}

// --- fonts -------------------------------------------------------------------

class _Font {
  _Font(this.codeLen, this.map, this.simple, this.widths, this.defaultWidth);

  /// Glyph widths in 1/1000 text space units, by character code.
  final Map<int, double> widths;
  final double defaultWidth;

  double width(int code) => widths[code] ?? defaultWidth;

  /// The character codes in [b].
  List<int> codes(Uint8List b) => [
    for (var i = 0; i + codeLen <= b.length; i += codeLen)
      codeLen == 1 ? b[i] : (b[i] << 8) | b[i + 1],
  ];

  /// Bytes per character code (1 for simple fonts, mostly 2 for Type0).
  final int codeLen;
  final Map<int, String> map;

  /// No usable map: fall back to WinAnsi bytes.
  final bool simple;

  static _Font build(Map<String, Object?> d, _PdfDoc doc) {
    final subtype = (doc._resolve(d['Subtype']) as _Name?)?.v;
    final type0 = subtype == 'Type0';
    final map = <int, String>{};
    var codeLen = type0 ? 2 : 1;

    // Simple fonts: /Encoding with /Differences names glyphs per code.
    if (!type0) {
      final enc = doc._resolve(d['Encoding']);
      final encDict = enc is Map<String, Object?> ? enc : null;
      final diffs = doc._resolve(encDict?['Differences']);
      if (diffs is List) {
        var code = 0;
        for (final e in diffs) {
          final v = doc._resolve(e);
          if (v is int) {
            code = v;
          } else if (v is _Name) {
            final u = _glyphToUnicode(v.v);
            if (u != null) map[code] = u;
            code++;
          }
        }
      }
    }

    final tu = doc._resolve(d['ToUnicode']);
    if (tu is _Stream) {
      final data = doc._decode(tu);
      if (data != null) {
        final len = _parseCMap(data, map);
        // Simple fonts are single-byte by spec, whatever the CMap claims
        // (InDesign writes <0000> <FFFF> for them).
        if (len != null && type0) codeLen = len;
      }
    }
    // Widths: /FirstChar + /Widths (simple) or the descendant's /W (Type0).
    final widths = <int, double>{};
    var dw = type0 ? 1000.0 : 500.0;
    if (type0) {
      final desc = doc._resolve(d['DescendantFonts']);
      final cid = doc._dictOf(
        desc is List && desc.isNotEmpty ? desc.first : null,
      );
      final dwv = doc._resolve(cid?['DW']);
      if (dwv is num) dw = dwv.toDouble();
      final w = doc._resolve(cid?['W']);
      if (w is List) {
        var i = 0;
        while (i < w.length) {
          final first = doc._resolve(w[i]);
          final second = i + 1 < w.length ? doc._resolve(w[i + 1]) : null;
          if (first is! int) break;
          if (second is List) {
            for (var k = 0; k < second.length; k++) {
              final v = doc._resolve(second[k]);
              if (v is num) widths[first + k] = v.toDouble();
            }
            i += 2;
          } else if (second is int && i + 2 < w.length) {
            final v = doc._resolve(w[i + 2]);
            if (v is num && second - first < 0x10000) {
              for (var c = first; c <= second; c++) {
                widths[c] = v.toDouble();
              }
            }
            i += 3;
          } else {
            break;
          }
        }
      }
    } else {
      final fc = doc._resolve(d['FirstChar']);
      final ws = doc._resolve(d['Widths']);
      if (fc is int && ws is List) {
        for (var k = 0; k < ws.length; k++) {
          final v = doc._resolve(ws[k]);
          if (v is num) widths[fc + k] = v.toDouble();
        }
      }
      final avg = widths.values.where((v) => v > 0);
      if (avg.isNotEmpty) {
        dw = avg.reduce((a, b) => a + b) / avg.length;
      }
    }
    return _Font(codeLen, map, map.isEmpty && !type0, widths, dw);
  }

  String decode(Uint8List b) {
    if (simple) return _winAnsi(b);
    final out = StringBuffer();
    for (var i = 0; i + codeLen <= b.length; i += codeLen) {
      var code = 0;
      for (var j = 0; j < codeLen; j++) {
        code = (code << 8) | b[i + j];
      }
      final m = map[code];
      if (m != null) {
        out.write(m);
      } else if (codeLen == 1) {
        out.write(_winAnsi(Uint8List.fromList([code])));
      }
    }
    return out.toString();
  }
}

/// Fills [map] from a ToUnicode CMap. Returns the code length in bytes from
/// its codespace range, if it has one.
int? _parseCMap(Uint8List data, Map<int, String> map) {
  final lx = _Lexer(data);
  int? codeLen;
  final ops = <Object?>[];
  String? mode;
  int code(_Str s) {
    var v = 0;
    for (final x in s.bytes) {
      v = (v << 8) | x;
    }
    return v;
  }

  while (!lx.atEnd) {
    final t = lx.next();
    if (t is _Op) {
      switch (t.v) {
        case 'begincodespacerange':
        case 'beginbfchar':
        case 'beginbfrange':
          mode = t.v;
          ops.clear();
        case 'endcodespacerange':
          if (ops.isNotEmpty && ops.first is _Str) {
            codeLen ??= (ops.first as _Str).bytes.length;
          }
          mode = null;
        case 'endbfchar':
          for (var i = 0; i + 1 < ops.length; i += 2) {
            final src = ops[i], dst = ops[i + 1];
            if (src is _Str && dst is _Str) {
              map[code(src)] = _utf16(dst.bytes);
              codeLen ??= src.bytes.length;
            }
          }
          mode = null;
        case 'endbfrange':
          for (var i = 0; i + 2 < ops.length; i += 3) {
            final lo = ops[i], hi = ops[i + 1], dst = ops[i + 2];
            if (lo is! _Str || hi is! _Str) continue;
            codeLen ??= lo.bytes.length;
            final a = code(lo), z = code(hi);
            if (z < a || z - a > 0xffff) continue;
            if (dst is _Str) {
              final base = dst.bytes;
              for (var c = a; c <= z; c++) {
                final bytes = Uint8List.fromList(base);
                // Increment the last byte(s) by the offset.
                var carry = c - a;
                for (var k = bytes.length - 1; k >= 0 && carry > 0; k--) {
                  final s = bytes[k] + carry;
                  bytes[k] = s & 0xff;
                  carry = s >> 8;
                }
                map[c] = _utf16(bytes);
              }
            } else if (dst is List) {
              for (var c = a; c <= z && c - a < dst.length; c++) {
                final e = dst[c - a];
                if (e is _Str) map[c] = _utf16(e.bytes);
              }
            }
          }
          mode = null;
      }
      continue;
    }
    if (mode != null) ops.add(t);
  }
  return codeLen;
}

String _utf16(Uint8List b) {
  final units = <int>[];
  for (var i = 0; i + 1 < b.length; i += 2) {
    units.add((b[i] << 8) | b[i + 1]);
  }
  if (b.length.isOdd) units.add(b.last);
  return String.fromCharCodes(units);
}

const _cp1252 = <int, int>{
  0x80: 0x20ac,
  0x82: 0x201a,
  0x84: 0x201e,
  0x85: 0x2026,
  0x86: 0x2020,
  0x87: 0x2021,
  0x89: 0x2030,
  0x8a: 0x0160,
  0x8b: 0x2039,
  0x8c: 0x0152,
  0x8e: 0x017d,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201c,
  0x94: 0x201d,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0x99: 0x2122,
  0x9a: 0x0161,
  0x9b: 0x203a,
  0x9c: 0x0153,
  0x9e: 0x017e,
  0x9f: 0x0178,
};

String _winAnsi(Uint8List b) =>
    String.fromCharCodes([for (final c in b) _cp1252[c] ?? c]);

const _glyphs = <String, String>{
  'space': ' ',
  'period': '.',
  'comma': ',',
  'colon': ':',
  'semicolon': ';',
  'hyphen': '-',
  'minus': '-',
  'endash': '–',
  'emdash': '—',
  'slash': '/',
  'parenleft': '(',
  'parenright': ')',
  'at': '@',
  'plus': '+',
  'equal': '=',
  'quotesingle': "'",
  'quotedbl': '"',
  'underscore': '_',
  'numbersign': '#',
  'percent': '%',
  'ampersand': '&',
  'asterisk': '*',
  'exclam': '!',
  'question': '?',
  'zero': '0',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
  'adieresis': 'ä',
  'odieresis': 'ö',
  'udieresis': 'ü',
  'Adieresis': 'Ä',
  'Odieresis': 'Ö',
  'Udieresis': 'Ü',
  'germandbls': 'ß',
  'Euro': '€',
  'eacute': 'é',
  'egrave': 'è',
  'quoteright': '’',
  'quoteleft': '‘',
  'arrowright': '→',
  'bullet': '•',
};

String? _glyphToUnicode(String name) {
  if (name.length == 1) return name;
  final g = _glyphs[name];
  if (g != null) return g;
  final uni = RegExp(r'^uni([0-9A-Fa-f]{4})$').firstMatch(name);
  if (uni != null) return String.fromCharCode(int.parse(uni[1]!, radix: 16));
  final u = RegExp(r'^u([0-9A-Fa-f]{4,6})$').firstMatch(name);
  if (u != null) return String.fromCharCode(int.parse(u[1]!, radix: 16));
  return null;
}

// --- text layout -------------------------------------------------------------

/// Replays text positioning and turns gaps into spaces and line changes into
/// newlines. Positions are in text space (the CTM is ignored: only relative
/// distances matter here).
class _TextSink {
  final _out = StringBuffer();
  final _line = StringBuffer();

  _Font? font;
  double fontSize = 10;
  double leading = 0;
  double charSpace = 0;
  double wordSpace = 0;
  double hScale = 1;

  // Text matrix and text line matrix: [a b c d e f].
  var _tm = <double>[1, 0, 0, 1, 0, 0];
  var _tlm = <double>[1, 0, 0, 1, 0, 0];

  /// Where the last shown text ended, on which baseline.
  double? _endX;
  double? _lineY;
  bool _endsWithSpace = false;

  double get _scale {
    final s = _tm[3].abs() > 0 ? _tm[3].abs() : _tm[0].abs();
    return s == 0 ? 1 : s;
  }

  double get _size => (fontSize.abs() * _scale).clamp(1, 1000).toDouble();

  void beginText() {
    _tm = [1, 0, 0, 1, 0, 0];
    _tlm = [1, 0, 0, 1, 0, 0];
  }

  void translate(double tx, double ty) {
    final m = _tlm;
    _tlm = [
      m[0],
      m[1],
      m[2],
      m[3],
      tx * m[0] + ty * m[2] + m[4],
      tx * m[1] + ty * m[3] + m[5],
    ];
    _tm = List.of(_tlm);
  }

  void setMatrix(List<double> m) {
    _tlm = m;
    _tm = List.of(m);
  }

  /// Before drawing at the current point: newline when the baseline moved,
  /// space when there is a visible gap from the previous text.
  void _place() {
    final x = _tm[4], y = _tm[5];
    final size = _size;
    if (_lineY != null && (y - _lineY!).abs() > size * 0.4) {
      newLine();
    } else if (_endX != null && _line.isNotEmpty) {
      final gap = x - _endX!;
      if (gap > size * 0.18 || gap < -size * 1.5) space();
    }
    _lineY = y;
  }

  void show(_Str s) {
    final f = font;
    final text = f == null ? _winAnsi(s.bytes) : f.decode(s.bytes);
    _place();
    if (text.isNotEmpty) {
      _line.write(text);
      _endsWithSpace = text.endsWith(' ');
    }
    // Advance by the glyph widths.
    var adv = 0.0;
    final codes = f?.codes(s.bytes) ?? s.bytes;
    final cl = f?.codeLen ?? 1;
    for (final c in codes) {
      final w = (f?.width(c) ?? 500) / 1000 * fontSize;
      adv += (w + charSpace + (cl == 1 && c == 32 ? wordSpace : 0)) * hScale;
    }
    _tm[4] += adv * _tm[0];
    _tm[5] += adv * _tm[1];
    _endX = _tm[4];
  }

  void kern(double k) {
    final adv = -k / 1000 * fontSize * hScale;
    _tm[4] += adv * _tm[0];
    _tm[5] += adv * _tm[1];
  }

  void space() {
    if (_line.isNotEmpty && !_endsWithSpace) {
      _line.write(' ');
      _endsWithSpace = true;
    }
  }

  void newLine() {
    final l = _line.toString().replaceAll(RegExp(r'[ \t]+'), ' ').trim();
    if (l.isNotEmpty) _out.writeln(l);
    _line.clear();
    _endX = null;
  }

  (List<double>, List<double>, _Font?, double) save() =>
      (List.of(_tm), List.of(_tlm), font, fontSize);

  void restore((List<double>, List<double>, _Font?, double) s) {
    _tm = s.$1;
    _tlm = s.$2;
    font = s.$3;
    fontSize = s.$4;
  }

  @override
  String toString() {
    newLine();
    return _out.toString();
  }
}
