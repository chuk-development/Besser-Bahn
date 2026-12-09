import 'dart:ui' show PlatformDispatcher;

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'en.dart';

/// Which language the rider picked in the settings (#125).
enum AppLanguage {
  /// Follow the phone: German phones get German, every other language gets
  /// English — the app has no third language, and English is the better guess
  /// for a rider who does not read German.
  system,
  de,
  en;

  static AppLanguage fromName(String? name) =>
      values.where((l) => l.name == name).firstOrNull ?? system;
}

/// The app's one translation switch (#125).
///
/// The German text stays in the code: `tr('Abfahrt {time}', {'time': t})`.
/// German is the key, so the code still reads like the screen, and a string
/// without an English entry falls back to German instead of a blank. The
/// English catalog is [en] (see `en.dart`, one part file per area).
///
/// It is a plain global, not an `InheritedWidget`: notifications, the Live
/// Update and the headless background isolate need text too, and they have no
/// `BuildContext`. A language change rebuilds the whole widget tree (see
/// `app.dart`), so screens never hold an old string.
class L10n {
  L10n._();

  static const prefsKey = 'appLanguage';

  /// Effective language code: `de` or `en`.
  static String code = 'de';

  static bool get isEnglish => code == 'en';

  /// `de_DE` / `en_GB` for `intl` (dates, numbers). en_GB: 24-hour clock and
  /// day-month order, which is what a rail timetable reader expects.
  static String get intlLocale => isEnglish ? 'en_GB' : 'de_DE';

  /// Resolve [pref] against the phone language and make it current.
  static void apply(AppLanguage pref, {String? systemLanguage}) {
    final sys =
        systemLanguage ?? PlatformDispatcher.instance.locale.languageCode;
    code = switch (pref) {
      AppLanguage.de => 'de',
      AppLanguage.en => 'en',
      AppLanguage.system => sys == 'de' ? 'de' : 'en',
    };
    Intl.defaultLocale = intlLocale;
  }

  /// Load the stored choice — for `main()` and for the headless isolates that
  /// post notifications without the UI.
  static Future<void> loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      apply(AppLanguage.fromName(prefs.getString(prefsKey)));
    } catch (_) {
      apply(AppLanguage.system);
    }
  }
}

/// [de] in the current language, with `{name}` placeholders filled from
/// [args]. Placeholders are filled after the lookup, so the catalog key keeps
/// them: `'In {min} Min: {line}'` → `'In {min} min: {line}'`.
String tr(String de, [Map<String, Object?> args = const {}]) =>
    _fill(L10n.isEnglish ? (en[de] ?? de) : de, args);

/// [tr] for a German word that needs a different English text in one place:
/// `trIn('kurz', 'an')` → "arr" in a tight timetable column, while `tr('an')`
/// stays "arrives" for the screen reader. The catalog key is `kurz|an`; German
/// shows [de] unchanged.
String trIn(
  String context,
  String de, [
  Map<String, Object?> args = const {},
]) => _fill(L10n.isEnglish ? (en['$context|$de'] ?? en[de] ?? de) : de, args);

String _fill(String s, Map<String, Object?> args) {
  if (args.isEmpty) return s;
  args.forEach((k, v) => s = s.replaceAll('{$k}', '${v ?? ''}'));
  return s;
}
