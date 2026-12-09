import 'dart:io';

import 'package:besser_bahn/l10n/en.dart';
import 'package:besser_bahn/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every `tr('…')` literal in lib/, as written in the source (escapes kept as
/// Dart would read them for the simple cases we allow).
Map<String, String> _trLiterals() {
  final found = <String, String>{};
  final call = RegExp(
    r'''\btr\(\s*(?:'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)")\s*[,)]''',
  );
  // trIn('kurz', 'an') → key "kurz|an" (simple literals only).
  final callIn = RegExp(r"\btrIn\(\s*'([^'\\\n]*)',\s*'([^'\\\n]*)'\s*[,)]");
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    if (f.path.contains(
      '${Platform.pathSeparator}l10n${Platform.pathSeparator}',
    )) {
      continue;
    }
    final src = f.readAsStringSync();
    for (final m in callIn.allMatches(src)) {
      found['${m.group(1)}|${m.group(2)}'] = f.path;
    }
    for (final m in call.allMatches(src)) {
      final raw = m.group(1) ?? m.group(2)!;
      final key = raw
          .replaceAll(r"\'", "'")
          .replaceAll(r'\"', '"')
          .replaceAll(r'\$', r'$')
          .replaceAll(r'\n', '\n')
          .replaceAll(r'\\', r'\');
      found[key] = f.path;
    }
  }
  return found;
}

Set<String> _placeholders(String s) =>
    RegExp(r'\{(\w+)\}').allMatches(s).map((m) => m.group(1)!).toSet();

void main() {
  tearDown(() => L10n.apply(AppLanguage.de));

  test('German is the key, English comes from the catalog (#125)', () {
    L10n.apply(AppLanguage.de);
    expect(tr('Sprache'), 'Sprache');
    L10n.apply(AppLanguage.en);
    expect(tr('Sprache'), 'Language');
    expect(
      tr('Gibt es nicht'),
      'Gibt es nicht',
      reason: 'falls back to German',
    );
  });

  test('placeholders are filled after the lookup', () {
    L10n.apply(AppLanguage.de);
    expect(tr('In {min} Min', {'min': 5}), 'In 5 Min');
  });

  test('system: German phones get German, all others English', () {
    L10n.apply(AppLanguage.system, systemLanguage: 'de');
    expect(L10n.code, 'de');
    L10n.apply(AppLanguage.system, systemLanguage: 'fr');
    expect(L10n.code, 'en');
    expect(L10n.intlLocale, 'en_GB');
  });

  test('every tr() string in lib/ has an English translation', () {
    final missing = [
      for (final e in _trLiterals().entries)
        if (!en.containsKey(e.key)) '${e.value}: ${e.key}',
    ];
    expect(missing, isEmpty, reason: 'add these to lib/l10n/en/*.dart');
  });

  test('English keeps the same {placeholders} as the German key', () {
    final broken = [
      for (final e in en.entries)
        if (!_placeholders(e.value).containsAll(_placeholders(e.key)) ||
            !_placeholders(e.key).containsAll(_placeholders(e.value)))
          '${e.key} → ${e.value}',
    ];
    expect(broken, isEmpty);
  });

  test('a key in two part files has the same English in both', () {
    final seen = <String, String>{};
    final clash = <String>[];
    for (final part in enParts) {
      for (final e in part.entries) {
        final prev = seen[e.key];
        if (prev != null && prev != e.value) {
          clash.add('${e.key}: "$prev" vs "${e.value}"');
        }
        seen[e.key] = e.value;
      }
    }
    expect(clash, isEmpty);
  });
}
