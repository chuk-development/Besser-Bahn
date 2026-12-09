import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';

/// The rider's language choice (#125). Kept out of `AppSettings` on purpose:
/// it is read before the first frame (`main()`), and by background isolates.
class LanguageNotifier extends Notifier<AppLanguage> {
  @override
  AppLanguage build() {
    _load();
    return AppLanguage.system;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = AppLanguage.fromName(prefs.getString(L10n.prefsKey));
    L10n.apply(stored);
    state = stored;
  }

  Future<void> set(AppLanguage lang) async {
    L10n.apply(lang);
    state = lang;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(L10n.prefsKey, lang.name);
  }
}

final languageProvider = NotifierProvider<LanguageNotifier, AppLanguage>(
  LanguageNotifier.new,
);
