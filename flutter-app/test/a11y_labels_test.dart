import 'package:besser_bahn/core/a11y_labels.dart';
import 'package:flutter_test/flutter_test.dart';

/// The words behind the screen-reader sentences (#74): units spelled out,
/// singular and plural right, nothing TalkBack reads as a symbol name.
void main() {
  test('durations are spoken in words, singular and plural', () {
    expect(spokenDuration(1), '1 Minute');
    expect(spokenDuration(5), '5 Minuten');
    expect(spokenDuration(60), '1 Stunde');
    expect(spokenDuration(61), '1 Stunde 1 Minute');
    expect(spokenDuration(146), '2 Stunden 26 Minuten');
  });

  test('a delay under a minute is not worth saying', () {
    expect(spokenDelay(null), isNull);
    expect(spokenDelay(0), isNull);
    expect(spokenDelay(45), isNull);
    expect(spokenDelay(300), '5 Minuten Verspätung');
  });

  test('a platform change names both tracks', () {
    expect(spokenPlatform('5', null), 'Gleis 5');
    expect(spokenPlatform('5', '5'), 'Gleis 5');
    expect(spokenPlatform('5', '7'), 'Gleis 5, geändert von Gleis 7');
  });

  test('prices are spoken with a comma and the word Euro', () {
    expect(spokenEuro(39.99), '39,99 Euro');
    expect(spokenEuro(9), '9,00 Euro');
  });
}
