import '../../l10n/l10n.dart';

/// Strings of the bike filter on the result list (#68), in one place.
/// German is the key for `tr()` (#125).
abstract final class BikeFilterText {
  static String get chip => tr('Nur mit Rad');

  static String hidden(int n) => n == 1
      ? tr('1 Verbindung ohne Radmitnahme ausgeblendet')
      : tr('{n} Verbindungen ohne Radmitnahme ausgeblendet', {'n': n});

  static String get show => tr('Anzeigen');

  static String allHidden(int n) => n == 1
      ? tr(
          'Keine Verbindung nimmt dein Fahrrad mit — 1 Verbindung ohne Radmitnahme ausgeblendet.',
        )
      : tr(
          'Keine Verbindung nimmt dein Fahrrad mit — {n} Verbindungen ohne Radmitnahme ausgeblendet.',
          {'n': n},
        );

  static String get showAnyway => tr('Trotzdem anzeigen');
}
