/// German strings of the bike filter on the result list (#68), in one place
/// for the later i18n pass.
abstract final class BikeFilterText {
  static const chip = 'Nur mit Rad';

  static String hidden(int n) => n == 1
      ? '1 Verbindung ohne Radmitnahme ausgeblendet'
      : '$n Verbindungen ohne Radmitnahme ausgeblendet';

  static const show = 'Anzeigen';

  static String allHidden(int n) =>
      'Keine Verbindung nimmt dein Fahrrad mit — '
      '${n == 1 ? '1 Verbindung ohne' : '$n Verbindungen ohne'} '
      'Radmitnahme ausgeblendet.';

  static const showAnyway = 'Trotzdem anzeigen';
}
