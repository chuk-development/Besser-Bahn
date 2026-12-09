import 'package:besser_bahn/core/ticket_import/ticket_text_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DB ticket PDF text: order number with spaces, Reisende label', () {
    const text = '''
Online-Ticket
Hinfahrt: Hamburg Hbf → München Hbf, mit ICE
Reisende: Max Mustermann
Erwachsener: 1, BahnCard 25
Auftragsnummer: 5520 1345 0398
''';
    final d = parseTicketText(text);
    expect(d.auftragsnummer, '552013450398');
    expect(d.nachname, 'Mustermann');
    expect(d.fullName, 'Max Mustermann');
    expect(d.vbid, isNull);
  });

  test('label glued to the next word in PDF text', () {
    final d = parseTicketText(
      'Fahrgast: Erika Musterfrau Ausweis: Personalausweis\nAuftrag 123456789012',
    );
    expect(d.auftragsnummer, '123456789012');
    expect(d.nachname, 'Musterfrau');
  });

  test('booking e-mail: greeting gives the surname', () {
    const mail = '''
Sehr geehrter Herr Dr. Müller-Lüdenscheidt,
vielen Dank für Ihre Buchung.
Ihre Auftragsnummer lautet: 987654321098
''';
    final d = parseTicketText(mail);
    expect(d.auftragsnummer, '987654321098');
    expect(d.nachname, 'Müller-Lüdenscheidt');
  });

  test('surname first with comma, particles, honorific', () {
    expect(parseTicketText('Name: Mustermann, Max').nachname, 'Mustermann');
    expect(
      parseTicketText('Reisender: Frau Anna von der Heide').nachname,
      'von der Heide',
    );
    expect(parseTicketText('Passenger: Mr. John Smith').nachname, 'Smith');
  });

  test('old 6-character order code', () {
    final d = parseTicketText('Auftragsnummer: Q7HT3K\nReisende: Max Muster');
    expect(d.auftragsnummer, 'Q7HT3K');
    // A word is not an order code.
    expect(parseTicketText('Auftragsnummer: BAHNEN').auftragsnummer, isNull);
  });

  test('no label: one unique 12-digit number only', () {
    expect(
      parseTicketText('Ihr Ticket 552013450398 gilt').auftragsnummer,
      '552013450398',
    );
    expect(
      parseTicketText('552013450398 und 552013450399').auftragsnummer,
      isNull,
    );
    // Part of a longer number (IBAN, barcode) does not count.
    expect(parseTicketText('DE12 5552013450398123').auftragsnummer, isNull);
  });

  test('share link text yields the vbid', () {
    const shared =
        'Schau mal: Hamburg → Berlin\n'
        'https://www.bahn.de/buchung/start?vbid=1a2b3c4d-1111-2222-3333-444455556666';
    final d = parseTicketText(shared);
    expect(d.vbid, '1a2b3c4d-1111-2222-3333-444455556666');
    expect(d.hasOrder, isFalse);
  });

  test('nothing useful', () {
    final d = parseTicketText('Hallo, wie geht es dir?');
    expect(d.isEmpty, isTrue);
  });
}
