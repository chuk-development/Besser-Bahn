import 'dart:convert';
import 'dart:typed_data';

import '../l10n/l10n.dart';
import '../core/berlin_time.dart';

/// One entry of `reisenuebersicht.auftragsIndizes` — a paid order with one or
/// more `kundenwunschIds`. The full ticket is fetched lazily per id.
class DbReiseIndex {
  final String auftragsnummer;
  final List<String> kundenwunschIds;
  final DateTime? aenderungsDatum;

  /// Added by order number + surname ("Ticket hinzufügen"), not part of the
  /// DB account. Lives only on this device; see [DbManualOrder].
  final bool manual;

  const DbReiseIndex({
    required this.auftragsnummer,
    required this.kundenwunschIds,
    this.aenderungsDatum,
    this.manual = false,
  });

  factory DbReiseIndex.fromJson(Map<String, dynamic> j) => DbReiseIndex(
    auftragsnummer: (j['auftragsnummer'] ?? '').toString(),
    kundenwunschIds: (j['kundenwunschIds'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
    aenderungsDatum: parseDbTimestamp((j['aenderungsDatum'] ?? '').toString()),
  );
}

/// A ticket order added by order number + surname ("Ticket hinzufügen"). DB
/// keeps no link to the account for it — DB Navigator stores the same data only
/// on the device — so this record is what lets the app reload the ticket.
class DbManualOrder {
  final String auftragsnummer;
  final String nachname;
  final List<String> kundenwunschIds;
  final DateTime addedAt;

  /// `anonymerZugriff.accessToken` from the last lookup. Opens the order's
  /// Komfort-Check-in without a login, exactly like DB Navigator uses it.
  /// Renewed by loading the order again when DB says `TOKEN`.
  final String? accessToken;

  const DbManualOrder({
    required this.auftragsnummer,
    required this.nachname,
    required this.kundenwunschIds,
    required this.addedAt,
    this.accessToken,
  });

  factory DbManualOrder.fromJson(Map<String, dynamic> j) => DbManualOrder(
    auftragsnummer: (j['auftragsnummer'] ?? '').toString(),
    nachname: (j['nachname'] ?? '').toString(),
    kundenwunschIds: (j['kundenwunschIds'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
    addedAt:
        DateTime.tryParse((j['addedAt'] ?? '').toString()) ?? DateTime(2000),
    accessToken: j['accessToken'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'auftragsnummer': auftragsnummer,
    'nachname': nachname,
    'kundenwunschIds': kundenwunschIds,
    'addedAt': addedAt.toIso8601String(),
    if (accessToken != null) 'accessToken': accessToken,
  };

  DbReiseIndex toIndex() => DbReiseIndex(
    auftragsnummer: auftragsnummer,
    kundenwunschIds: kundenwunschIds,
    aenderungsDatum: addedAt,
    manual: true,
  );
}

/// One entry of `reisenuebersicht.reiseIndizes` — a *tracked* but unpaid trip
/// (the user hit "Reise merken" on a search result; the official Meine-Reisen
/// equivalent of a local bookmark). Different shape than an order: identified
/// by `rkUuid` and carries the planned start date directly.
class DbSavedReiseIndex {
  final String rkUuid;
  final int? reisekettenId;
  final DateTime? aenderungsDatum;
  final DateTime? startDatum;

  const DbSavedReiseIndex({
    required this.rkUuid,
    this.reisekettenId,
    this.aenderungsDatum,
    this.startDatum,
  });

  factory DbSavedReiseIndex.fromJson(Map<String, dynamic> j) =>
      DbSavedReiseIndex(
        rkUuid: (j['rkUuid'] ?? '').toString(),
        reisekettenId: (j['reisekettenId'] as num?)?.toInt(),
        aenderungsDatum: parseDbTimestamp(
          (j['aenderungsDatum'] ?? '').toString(),
        ),
        startDatum: parseDbTimestamp((j['startDatum'] ?? '').toString()),
      );
}

/// The combined "Meine Reisen" overview: paid orders and tracked (unpaid)
/// trips arrive together from `GET /mob/reisenuebersicht`.
class DbReisenUebersicht {
  final List<DbReiseIndex> orders;
  final List<DbSavedReiseIndex> saved;

  const DbReisenUebersicht({this.orders = const [], this.saved = const []});

  bool get isEmpty => orders.isEmpty && saved.isEmpty;
}

/// A fully-loaded booked ticket — from
/// `GET /mob/auftrag/{auftragsnummer}/kundenwunsch/{kundenwunschId}`.
class DbTicket {
  final String auftragsnummer;
  final String kundenwunschId;
  final String? angebotsname; // "Flexpreis Europa", "Super Sparpreis" …
  final String status; // GUELTIG / …
  final String? ticketStatus;

  /// KLASSE_1 / KLASSE_2, or null when the order does not state a class —
  /// which is not the same as 2. Klasse and must not be shown as one (#99).
  final String? klasse;
  final String? fahrtrichtung; // einfacheFahrt / hin_und_rueckfahrt
  final String? cityInfotext;

  /// Spatial validity (the named from→to of the ticket).
  final String? vonName;
  final String? nachName;

  /// Temporal validity.
  final DateTime? gueltigAb;
  final DateTime? gueltigBis;
  final DateTime? buchungsdatum;

  /// "1 Erwachsener", "1 Jugendlicher, BahnCard 50" … assembled from
  /// `reisendenInformation` / `reisendenProfil`.
  final String reisendeText;

  /// The scannable barcode (Aztec/Apt), extracted from the embedded ticket
  /// HTML as a PNG.
  final Uint8List? barcode;

  /// Raw decoded ticket HTML (`mediaTyp` text/html), for a full-fidelity view.
  final String? ticketHtml;

  /// Check-in linkage.
  final String? kciTicketRefId;
  final String? tripUUID;

  /// Seat/bike reservations on this ticket (train, coach, seat).
  final List<DbReservierung> reservierungen;

  /// Raw `reise.reiseInfos.verbindung` map — same shape as a search result's
  /// verbindung wrapper, so [VendoService.parseConnection] turns it into a
  /// [Journey] for the Reiseplan tab and the Reisen tile.
  final Map<String, dynamic>? verbindungJson;

  /// A seat reservation booked on its own, without a ticket
  /// (`autonomeReservierung`). It has a Reiseplan but never a barcode (#105).
  final bool isReservationOnly;

  /// BahnCard discounts on this order ("BahnCard 25" …), from
  /// `reisendenProfil`. Also folded into [reisendeText]; kept apart so the
  /// trips export can give them their own column (#72).
  final List<String> ermaessigungen;

  /// What the order cost, read from the printed ticket HTML. The order JSON
  /// carries no price at all (DB Navigator's `StandardInfosModel` /
  /// `ReiseInfosModel` have no price field), so this is null whenever the
  /// ticket does not print one.
  double? get paidPrice => priceFromTicketHtml(ticketHtml);

  const DbTicket({
    required this.auftragsnummer,
    required this.kundenwunschId,
    required this.status,
    this.klasse,
    required this.reisendeText,
    this.angebotsname,
    this.ticketStatus,
    this.fahrtrichtung,
    this.cityInfotext,
    this.vonName,
    this.nachName,
    this.gueltigAb,
    this.gueltigBis,
    this.buchungsdatum,
    this.barcode,
    this.ticketHtml,
    this.kciTicketRefId,
    this.tripUUID,
    this.reservierungen = const [],
    this.verbindungJson,
    this.isReservationOnly = false,
    this.ermaessigungen = const [],
  });

  /// The total printed on a DB ticket ("Gesamtpreis 29,99 €", "Summe 29,99€"),
  /// or null when none is found. A total label wins over a bare "Preis", so a
  /// per-position price never stands in for the order sum.
  static double? priceFromTicketHtml(String? html) {
    if (html == null || html.isEmpty) return null;
    // Drop the embedded base64 images first: they are most of the payload and
    // carry no text.
    final text = html
        .replaceAll(RegExp('data:[^"\' ]+'), ' ')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#160;', ' ')
        .replaceAll('&euro;', '€')
        .replaceAll('&#8364;', '€')
        .replaceAll(RegExp(r'\s+'), ' ');
    for (final label in const [
      'Gesamtpreis',
      'Gesamtbetrag',
      'Summe',
      'Preis',
    ]) {
      // "Summe 29,99 €" or "Summe EUR 29,99" — the currency on either side.
      const amount = r'(\d{1,3}(?:\.\d{3})*,\d{2})';
      final m = RegExp(
        '$label\\s*:?\\s*(?:(?:EUR|€)\\s*$amount|$amount\\s*(?:€|EUR))',
      ).firstMatch(text);
      if (m == null) continue;
      final raw = m.group(1) ?? m.group(2)!;
      final v = double.tryParse(raw.replaceAll('.', '').replaceAll(',', '.'));
      if (v != null) return v;
    }
    return null;
  }

  bool get firstClass => klasse == 'KLASSE_1';

  /// Whether the order says anything about the class at all. The ticket view
  /// hides the row rather than guessing when this is false.
  bool get hasClass => klasse == 'KLASSE_1' || klasse == 'KLASSE_2';

  bool get isReturn =>
      (fahrtrichtung ?? '').toLowerCase().contains('rueck') ||
      (fahrtrichtung ?? '').toLowerCase().contains('rück');

  /// Station name + SH-Tarif Haltestellen-Nummer extracted from the ticket
  /// HTML — DB's tariff tickets carry the route as "Von Kiel (4000)" /
  /// "Nach Martensrade (5330)". The JSON `vonName` carries the bare name only,
  /// so the in-app status block falls back to these when present to match
  /// what's printed on the official ticket.
  ({String name, String? id})? get routeFrom => _parseRoute(r'Von');
  ({String name, String? id})? get routeTo => _parseRoute(r'Nach');

  ({String name, String? id})? _parseRoute(String prefix) {
    final html = ticketHtml;
    if (html == null) return null;
    // Match e.g. "Von Kiel (4000)" / "Nach Bad Vilbel (123)" — non-greedy
    // station name, optional bracketed numeric SH-Tarif id.
    final m = RegExp(
      '$prefix\\s+([^<\\n(]{2,80}?)(?:\\s*\\((\\d+)\\))?\\s*<',
      multiLine: true,
    ).firstMatch(html);
    if (m == null) return null;
    final name = m.group(1)?.trim();
    if (name == null || name.isEmpty) return null;
    return (name: name, id: m.group(2));
  }

  /// The order node inside an `auftrag/kundenwunsch` response.
  ///
  /// The payload is a **union**, not one fixed shape: DB Navigator's own model
  /// (`AuftragsbezogeneReiseModel`) has one optional child per kind of order —
  /// `reise` (a booked journey), `reisekette` (several tickets in one order),
  /// `katalog` (a flat-rate ticket: Länder-Tickets, Quer-durchs-Land …),
  /// `streckenzeitkarte` (a season ticket for one route), `vertrag`
  /// (a subscription) and `autonomeReservierung` (a seat reservation booked
  /// without a ticket). Each wraps its own `*Infos` block, and those all carry
  /// the same fields we read: `angebotsname`, `klasse`, `ticket`, `ticketStatus`
  /// and `reisendenInformation`.
  ///
  /// Reading only `reise` is what made a Länder-Ticket ("Mecklenburg-Vorpommern
  /// -Ticket, 1. Kl.") show up as a nameless "Einzelkarte 2.Kl" with no barcode
  /// (#99): its data sits under `katalog`, so every field fell back to its
  /// default — and the default for the class silently claimed 2. Klasse.
  /// A reservation-only order had the same fate: its Verbindung sits under
  /// `autonomeReservierung`, so the Reisen tile got no Reiseplan and the trip
  /// showed up a second time as a "Gemerkte Reise" (#105).
  static ({Map<String, dynamic> std, Map<String, dynamic> info, String node})
  _orderNode(Map<String, dynamic> json) {
    Map<String, dynamic>? m(dynamic v) => v is Map<String, dynamic> ? v : null;

    for (final (node, infoKey) in const [
      ('reise', 'reiseInfos'),
      ('katalog', 'katalogInfos'),
      ('streckenzeitkarte', 'streckenzeitkarteInfos'),
      ('reisekette', 'reiseketteInfos'),
      ('vertrag', 'vertragInfos'),
      ('autonomeReservierung', 'autonomeReservierungInfos'),
    ]) {
      final outer = m(json[node]);
      if (outer == null) continue;
      final std = m(outer['standardInfos']) ?? const {};
      var info = m(outer[infoKey]) ?? const <String, dynamic>{};
      // Two of the five keep the ticket one level deeper, in a list of
      // per-ticket blocks. Take the first: the rest of this model describes
      // ONE ticket, and the order's own standardInfos stay the same either way.
      final nested =
          (info['reisekettenTicketInfos'] as List<dynamic>?) ??
          (info['vertragTicketInfos'] as List<dynamic>?);
      if (nested != null) {
        final first = nested.whereType<Map<String, dynamic>>().firstOrNull;
        if (first != null) {
          // Keep the outer block's own fields (verbindung, reiseDetails,
          // reservierungen) and let the ticket block win where both have one.
          info = {...info, ...first};
        }
      }
      if (std.isNotEmpty || info.isNotEmpty) {
        return (std: std, info: info, node: node);
      }
    }
    return (std: const {}, info: const {}, node: '');
  }

  factory DbTicket.fromJson(Map<String, dynamic> json) {
    final (:std, :info, :node) = _orderNode(json);

    final zeit = std['zeitlicheGueltigkeit'] as Map<String, dynamic>?;
    final raum = info['raeumlicheGueltigkeit'] as Map<String, dynamic>?;
    final von = raum?['abgangsOrt'] as Map<String, dynamic>?;
    final nach = raum?['ankunftsOrt'] as Map<String, dynamic>?;

    final ticketObj = info['ticket'] as Map<String, dynamic>?;
    final html = _decodeTicketHtml(ticketObj?['ticket'] as String?);

    return DbTicket(
      auftragsnummer: (std['auftragsnummer'] ?? '').toString(),
      kundenwunschId: (std['kundenwunschId'] ?? '').toString(),
      angebotsname:
          info['angebotsname'] as String? ??
          info['uebergreifenderAnzeigeName'] as String?,
      status: (std['status'] ?? info['ticketStatus'] ?? '').toString(),
      ticketStatus: info['ticketStatus'] as String?,
      // No default any more: an absent class is unknown, not 2. Klasse (#99).
      klasse: info['klasse']?.toString(),
      fahrtrichtung: info['fahrtrichtung'] as String?,
      cityInfotext: info['cityInfotext'] as String?,
      vonName: von?['name'] as String? ?? info['abgangsort'] as String?,
      nachName: nach?['name'] as String? ?? info['ankunftsort'] as String?,
      gueltigAb: _parse(zeit?['ersterGeltungszeitpunkt']),
      gueltigBis: _parse(zeit?['letzterGeltungszeitpunkt']),
      buchungsdatum: _parse(std['buchungsdatum']),
      reisendeText: _reisende(info),
      barcode: _extractBarcode(html),
      ticketHtml: html,
      kciTicketRefId: info['kciTicketRefId'] as String?,
      tripUUID:
          ((info['verbindung'] as Map<String, dynamic>?)?['tripUUID'])
              as String?,
      reservierungen: (info['reservierungen'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(DbReservierung.fromJson)
          .toList(),
      verbindungJson: info['verbindung'] as Map<String, dynamic>?,
      isReservationOnly: node == 'autonomeReservierung',
      ermaessigungen: _ermaessigungen(info),
    );
  }

  static DateTime? _parse(dynamic v) =>
      v is String ? parseDbTimestamp(v) : null;

  /// The ticket body is base64-encoded HTML.
  static String? _decodeTicketHtml(String? b64) {
    if (b64 == null || b64.isEmpty) return null;
    try {
      return utf8.decode(base64Decode(b64));
    } catch (_) {
      return null;
    }
  }

  /// Pull the scannable barcode PNG out of the ticket HTML. The HTML embeds a
  /// couple of `data:image/png;base64,…` images (the Aztec barcode + a small
  /// logo); the barcode is by far the largest, so pick the biggest one.
  static Uint8List? _extractBarcode(String? html) {
    if (html == null) return null;
    final matches = RegExp(
      r'data:image/png;base64,([A-Za-z0-9+/=]+)',
    ).allMatches(html);
    String? best;
    for (final m in matches) {
      final b64 = m.group(1);
      if (b64 != null && (best == null || b64.length > best.length)) {
        best = b64;
      }
    }
    if (best == null) return null;
    try {
      return base64Decode(best);
    } catch (_) {
      return null;
    }
  }

  static String _reisende(Map<String, dynamic> info) {
    final list = info['reisendenInformation'] as List<dynamic>? ?? const [];
    final parts = <String>[];
    for (final r in list.whereType<Map<String, dynamic>>()) {
      final anzahl = (r['anzahl'] as num?)?.toInt() ?? 1;
      final typ = (r['typ'] ?? '').toString();
      parts.add(tr('{n}× {type}', {'n': anzahl, 'type': _paxType(typ)}));
    }
    final erm = _ermaessigungen(info);
    final base = parts.isEmpty
        ? tr('{n}× {type}', {'n': 1, 'type': tr('Reisende:r')})
        : parts.join(', ');
    return erm.isEmpty ? base : '$base · ${erm.join(', ')}';
  }

  /// BahnCard discounts, if any, from the traveller profile.
  static List<String> _ermaessigungen(Map<String, dynamic> info) {
    final profil = info['reisendenProfil'] as Map<String, dynamic>?;
    final reisende = profil?['reisende'] as List<dynamic>? ?? const [];
    final erm = <String>{};
    for (final r in reisende.whereType<Map<String, dynamic>>()) {
      for (final e in (r['ermaessigungen'] as List<dynamic>? ?? const [])) {
        final label = _ermaessigung(e.toString());
        if (label != null) erm.add(label);
      }
    }
    return erm.toList();
  }

  static String _paxType(String typ) {
    final t = typ.toUpperCase();
    if (t.startsWith('ERWACHSENER')) return tr('Erwachsene:r');
    if (t.startsWith('JUGENDLICHER')) return tr('Jugendliche:r');
    if (t.startsWith('KIND')) return tr('Kind');
    if (t.startsWith('SENIOR')) return tr('Senior:in');
    return tr('Reisende:r');
  }

  static String? _ermaessigung(String raw) {
    final r = raw.toUpperCase();
    if (r.contains('BAHNCARD100')) return 'BahnCard 100';
    if (r.contains('BAHNCARD50')) return 'BahnCard 50';
    if (r.contains('BAHNCARD25')) return 'BahnCard 25';
    return null;
  }
}

/// A single seat/bike reservation on a ticket (from `reiseInfos.reservierungen`).
class DbReservierung {
  final String? serviceName; // "ICE", "RJ" …
  final String zugnummer;
  final String? kategorie; // SITZPLATZ / FAHRRAD …
  final int anzahlPlaetze;
  final List<DbPlatz> plaetze; // coach + seat description
  final String? vonName;
  final String? nachName;

  const DbReservierung({
    required this.zugnummer,
    this.serviceName,
    this.kategorie,
    this.anzahlPlaetze = 1,
    this.plaetze = const [],
    this.vonName,
    this.nachName,
  });

  /// First reserved coach number (for locating it on the platform), if numeric.
  int? get firstWagon =>
      plaetze.isEmpty ? null : int.tryParse(plaetze.first.wagen);

  /// "ICE 584" / "RJ 88".
  String get trainLabel =>
      [serviceName, zugnummer].where((s) => (s ?? '').isNotEmpty).join(' ');

  /// "Wagen 22 · Platz 88" (joins all reserved seats).
  String get seatLabel => plaetze
      .map(
        (p) =>
            tr('Wagen {coach}', {'coach': p.wagen}) +
            (p.platz.isNotEmpty
                ? tr(' · Platz {seat}', {'seat': p.platz})
                : ''),
      )
      .join('   ');

  factory DbReservierung.fromJson(Map<String, dynamic> j) {
    final wagen = (j['wagen'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(DbPlatz.fromJson)
        .toList();
    final von = j['abgangsOrt'] as Map<String, dynamic>?;
    final nach = j['ankunftsOrt'] as Map<String, dynamic>?;
    return DbReservierung(
      serviceName: j['serviceName'] as String?,
      zugnummer: (j['zugnummer'] ?? '').toString(),
      kategorie: j['kategorie'] as String?,
      anzahlPlaetze: (j['anzahlPlaetze'] as num?)?.toInt() ?? 1,
      plaetze: wagen,
      vonName: von?['name'] as String?,
      nachName: nach?['name'] as String?,
    );
  }
}

class DbPlatz {
  final String wagen;
  final String platz; // seat description, e.g. "88" or "12"

  const DbPlatz({required this.wagen, required this.platz});

  factory DbPlatz.fromJson(Map<String, dynamic> j) => DbPlatz(
    wagen: (j['nummer'] ?? '').toString(),
    platz: (j['plaetzeBeschreibung'] ?? '').toString(),
  );
}

// --- Komfort-Check-in --------------------------------------------------------

/// A seat as KCI names it: coach + seat number, both strings ("5", "76").
class DbKciPlatz {
  final String wagennummer;
  final String platznummer;
  const DbKciPlatz({required this.wagennummer, required this.platznummer});

  factory DbKciPlatz.fromJson(Map<String, dynamic> j) => DbKciPlatz(
    wagennummer: (j['wagennummer'] ?? '').toString(),
    platznummer: (j['platznummer'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'wagennummer': wagennummer,
    'platznummer': platznummer,
  };

  String get label => tr('Wagen {coach}, Platz {seat}', {
    'coach': wagennummer,
    'seat': platznummer,
  });
}

/// KCI state of one section of the trip. [nummer] is the index into the
/// ticket's `verbindung.verbindungsAbschnitte` (DB spells the JSON key
/// `verbindnungsabschnittsNummer`, typo included).
class DbKciAbschnitt {
  final int nummer;
  final bool kciFaehig;

  /// `nicht_kontrolliert`, `eingecheckt` or `kontrolliert`.
  final String kontrollStatus;
  final List<DbKciPlatz> plaetze;
  final List<DbKciPlatz> reserviertePlaetze;
  final DateTime? moeglichAb;
  final String? checkinId;
  final bool umcheckenMoeglich;

  const DbKciAbschnitt({
    required this.nummer,
    required this.kciFaehig,
    required this.kontrollStatus,
    this.plaetze = const [],
    this.reserviertePlaetze = const [],
    this.moeglichAb,
    this.checkinId,
    this.umcheckenMoeglich = false,
  });

  factory DbKciAbschnitt.fromJson(Map<String, dynamic> j) {
    List<DbKciPlatz> seats(dynamic v) => (v is List ? v : const [])
        .whereType<Map<String, dynamic>>()
        .map(DbKciPlatz.fromJson)
        .toList();
    return DbKciAbschnitt(
      nummer:
          ((j['verbindnungsabschnittsNummer'] ??
                      j['verbindungsabschnittsNummer'])
                  as num?)
              ?.toInt() ??
          0,
      kciFaehig: j['kciFaehig'] == true,
      kontrollStatus: (j['kontrollStatus'] ?? 'nicht_kontrolliert').toString(),
      plaetze: seats(j['plaetze']),
      reserviertePlaetze: seats(j['reserviertePlaetze']),
      moeglichAb: DateTime.tryParse((j['moeglichAb'] ?? '').toString()),
      checkinId: j['checkinId'] as String?,
      umcheckenMoeglich: j['umcheckenMoeglich'] == true,
    );
  }

  bool get eingecheckt =>
      kontrollStatus == 'eingecheckt' || kontrollStatus == 'kontrolliert';

  bool get kontrolliert => kontrollStatus == 'kontrolliert';

  /// Check-in can be done right now.
  bool canCheckIn(DateTime now) =>
      kciFaehig &&
      !eingecheckt &&
      (moeglichAb == null || !now.isBefore(moeglichAb!));
}

/// `GET /mob/kcistatus/ticketreferenz/{kciTicketRefId}/verbindung/{tripUUID}`.
class DbKciStatus {
  final String kciTicketRefId;
  final String tripUuid;
  final List<DbKciAbschnitt> abschnitte;
  final bool stichprobe;

  const DbKciStatus({
    required this.kciTicketRefId,
    required this.tripUuid,
    required this.abschnitte,
    this.stichprobe = false,
  });

  factory DbKciStatus.fromJson(Map<String, dynamic> j) => DbKciStatus(
    kciTicketRefId: (j['kciTicketRefId'] ?? '').toString(),
    tripUuid: (j['tripUUID'] ?? '').toString(),
    abschnitte:
        (j['kciVerbindungsAbschnittListe'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(DbKciAbschnitt.fromJson)
            .toList(),
    stichprobe: j['stichprobe'] == true,
  );

  /// The sections that matter for Komfort-Check-in: where it is possible, and
  /// where the rider is already checked in. DB flips `kciFaehig` to false once
  /// a section is checked in, so filtering on it alone hid exactly the state
  /// the rider most wants to see.
  List<DbKciAbschnitt> get faehig =>
      abschnitte.where((a) => a.kciFaehig || a.eingecheckt).toList();
}
