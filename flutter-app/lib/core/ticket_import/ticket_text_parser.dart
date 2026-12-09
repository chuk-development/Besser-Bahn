import '../../services/vendo_service.dart';

/// What a DB ticket PDF, a booking confirmation or a pasted e-mail tells us
/// (#61). Only what "Ticket hinzufügen" needs (order number + surname) and a
/// share link; the ticket itself is then loaded from DB, which has the rest
/// (connection, seats, price, BahnCard, validity).
class TicketImportData {
  const TicketImportData({
    this.auftragsnummer,
    this.fullName,
    this.nachname,
    this.vbid,
  });

  /// 12 digits (Vendo orders) or a 6-character code (older orders).
  final String? auftragsnummer;

  /// The traveller as printed ("Max Mustermann"), for the check step.
  final String? fullName;

  /// The surname DB matches the order against.
  final String? nachname;

  /// The id of a "Reise teilen" link in the text.
  final String? vbid;

  bool get hasOrder => auftragsnummer != null;
  bool get isEmpty =>
      auftragsnummer == null && nachname == null && vbid == null;
}

/// Reads [TicketImportData] from plain text: PDF text, a booking e-mail, a
/// shared message.
///
/// Kept tolerant on purpose: labels vary between ticket, confirmation and
/// English version, and PDF text can glue a label to the next line. The user
/// checks and edits both fields before anything is sent to DB.
TicketImportData parseTicketText(String input) {
  final text = input
      .replaceAll(' ', ' ')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final nr = _orderNumber(text);
  final name = _travellerName(text);
  return TicketImportData(
    auftragsnummer: nr,
    fullName: name?.full,
    nachname: name?.surname,
    vbid: VendoService.extractVbid(text),
  );
}

// --- order number ------------------------------------------------------------

final _orderLabel = RegExp(
  r'(Auftragsnummer|Auftrags-?\s?Nr\.?|Auftragsnr\.?|Auftrag|'
  r'Order\s+number|Order\s+no\.?|Booking\s+number|Buchungsnummer)'
  r'\s*[:.#]?\s*',
  caseSensitive: false,
);

String? _orderNumber(String text) {
  // 1. After a label: "Auftragsnummer: 5520 1345 0398" / "Auftrag 552013450398".
  for (final m in _orderLabel.allMatches(text)) {
    final rest = text.substring(m.end, (m.end + 40).clamp(0, text.length));
    final digits = RegExp(r'^(\d[\d ]{10,16}\d)').firstMatch(rest);
    if (digits != null) {
      final d = digits[1]!.replaceAll(' ', '');
      if (d.length == 12) return d;
      final head = d.length > 12 ? d.substring(0, 12) : null;
      if (head != null && RegExp(r'^\d{12} ').hasMatch(digits[1]!)) {
        return head;
      }
    }
    // Older orders: six letters/digits with at least one digit and one
    // letter ("Auftragsnummer: Q7HT3K").
    final code = RegExp(r'^([A-Z0-9]{6})\b').firstMatch(rest);
    if (code != null &&
        RegExp(r'\d').hasMatch(code[1]!) &&
        RegExp(r'[A-Z]').hasMatch(code[1]!)) {
      return code[1];
    }
  }
  // 2. No label: one unique standalone 12-digit number.
  final found = <String>{
    for (final m in RegExp(r'(?<![\d.,/-])\d{12}(?![\d.,/-])').allMatches(text))
      m[0]!,
  };
  return found.length == 1 ? found.first : null;
}

// --- traveller name ----------------------------------------------------------

typedef _Name = ({String full, String surname});

const _nameChars = r"A-Za-zÀ-ÖØ-öø-ÿĀ-žẞ'’\-";

final _nameLabel = RegExp(
  r'(?:^|\n|\s)'
  r'(Reisende[r]?|Reisender\s*\d*|Fahrgast|Fahrgäste|Ticketinhaber(?:in)?|'
  r'Inhaber(?:in)?|Karteninhaber(?:in)?|Name\s+des\s+Reisenden|'
  r'Name\s+der\s+reisenden\s+Person|Traveller|Traveler|Passenger|Name)'
  r'\s*:\s*',
  caseSensitive: false,
);

final _honorific = RegExp(
  r'^(Herrn?|Frau|Mr\.?|Mrs\.?|Ms\.?|Divers)\s+',
  caseSensitive: false,
);
final _title = RegExp(r'^((Prof|Dr)\.\s*)+', caseSensitive: false);

/// Words that follow the name in PDF text glued onto one line.
final _stopWords = RegExp(
  r'\s+(Auftrag|Auftragsnummer|Ausweis|Geburtsdatum|Erwachsene|Erw\.?|'
  r'Kind|BahnCard|Klasse|Hinfahrt|Rückfahrt|Gültig|Fahrkarte|Ticket|'
  r'Personalausweis|Reisepass|Sitzplatz|Platz|Wagen|Preis|Summe)\b.*$',
  caseSensitive: false,
);

_Name? _travellerName(String text) {
  for (final m in _nameLabel.allMatches(text)) {
    final line = text.substring(m.end).split('\n').first;
    final n = _cleanName(line);
    if (n != null) return n;
  }
  // "Sehr geehrter Herr Mustermann," / "Sehr geehrte Frau Dr. Muster,"
  final dear = RegExp(
    r'Sehr\s+geehrte[r]?\s+(?:Herr|Frau)\s+((?:(?:Prof|Dr)\.\s*)*'
    '[$_nameChars]+(?:\\s+[$_nameChars]+)?)\\s*,',
  ).firstMatch(text);
  if (dear != null) {
    final n = _cleanName(dear[1]!);
    if (n != null) return n;
  }
  // "Hallo Max Mustermann," / "Dear Max Mustermann,"
  final hello = RegExp(
    '(?:Hallo|Guten Tag|Dear)\\s+([$_nameChars]+(?:\\s+[$_nameChars]+){1,3})\\s*,',
  ).firstMatch(text);
  if (hello != null) return _cleanName(hello[1]!);
  return null;
}

_Name? _cleanName(String raw) {
  var s = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  s = s.replaceFirst(_stopWords, '');
  s = s.replaceFirst(_honorific, '');
  s = s.replaceFirst(_title, '').trim();
  s = s.replaceFirst(RegExp(r'[,;.]+$'), '').trim();
  if (s.isEmpty || s.length > 60) return null;
  // "Mustermann, Max" → surname first.
  if (s.contains(',')) {
    final parts = s.split(',');
    final last = parts.first.trim();
    final first = parts.skip(1).join(' ').trim();
    if (!_validName(last)) return null;
    return (full: first.isEmpty ? last : '$first $last', surname: last);
  }
  if (!_validName(s)) return null;
  final words = s.split(' ');
  if (words.length > 5) return null;
  // Lower-case particles belong to the surname: "Anna von der Heide".
  var i = words.length - 1;
  while (i > 1 && _particles.contains(words[i - 1].toLowerCase())) {
    i--;
  }
  return (full: s, surname: words.sublist(i).join(' '));
}

const _particles = {'von', 'van', 'de', 'der', 'den', 'zu', 'zum', 'del', 'di'};

bool _validName(String s) =>
    s.length >= 2 &&
    RegExp('^[$_nameChars]+(?: [$_nameChars]+)*\$').hasMatch(s) &&
    RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(s) &&
    // A whole word in capitals is fine ("MUSTERMANN"), a lone label is not.
    !RegExp(
      r'^(Name|Reisende[r]?|Fahrgast|Inhaber|Ticket|Erwachsener?|Kind)$',
      caseSensitive: false,
    ).hasMatch(s);
