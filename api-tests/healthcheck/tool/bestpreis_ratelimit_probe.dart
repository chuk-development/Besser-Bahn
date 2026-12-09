// Measures how many `angebote/tagesbestpreis` calls in a row /mob answers
// before it 429s — the Bestpreis calendar (#122) asks once per day.
//
// Sequential, like the app: one day after another (Köln → Berlin, starting
// tomorrow), [pauseMs] between calls, over dart:io (the app's TLS stack).
// Stops at the first non-200 — it does NOT poll the lockout, so a run never
// costs more than the 4-min block.
//
//   dart run tool/bestpreis_ratelimit_probe.dart [days] [pauseMs]
import 'dart:convert';
import 'dart:io';

import 'package:besser_bahn_healthcheck/checks.dart';

const _media = 'application/x.db.vendo.mob.verbindungssuche.v9+json';
final _http = HttpClient();

Future<(int, int, int, double?)> _day(DateTime d) async {
  final off = d.timeZoneOffset;
  final when = '${ymd(d)}T00:00:00+${two(off.inHours)}:00';
  final sw = Stopwatch()..start();
  final req = await _http.postUrl(
    Uri.parse('https://$mobHost/mob/angebote/tagesbestpreis'),
  );
  vendoHeaders(
    _media,
  ).forEach((k, v) => req.headers.set(k, v, preserveHeaderCase: true));
  final body = utf8.encode(
    jsonEncode({
      'autonomeReservierung': false,
      'einstiegsTypList': ['STANDARD'],
      'fahrverguenstigungen': {
        'deutschlandTicketVorhanden': false,
        'nurDeutschlandTicketVerbindungen': false,
      },
      'klasse': 'KLASSE_2',
      'reiseHin': {
        'wunsch': {
          'abgangsLocationId': 'A=1@L=8000207@',
          'alternativeHalteBerechnung': true,
          'zielLocationId': berlinLoc,
          'verkehrsmittel': ['ALL'],
          'zeitWunsch': {'reiseDatum': when, 'zeitPunktArt': 'ABFAHRT'},
        },
      },
      'reisendenProfil': {
        'reisende': [
          {
            'ermaessigungen': ['KEINE_ERMAESSIGUNG KLASSENLOS'],
            'reisendenTyp': 'ERWACHSENER',
          },
        ],
      },
      'reservierungsKontingenteVorhanden': false,
    }),
  );
  req.contentLength = body.length;
  req.add(body);
  final res = await req.close();
  final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
  var n = 0;
  double? min;
  if (res.statusCode == 200) {
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    for (final iv in (data['tagesbestPreisIntervalle'] as List? ?? [])) {
      n++;
      final p = (iv['angebotsPreis']?['betrag'] as num?)?.toDouble();
      if (p != null && iv['istTeilpreis'] != true && (min == null || p < min)) {
        min = p;
      }
    }
  }
  return (res.statusCode, sw.elapsedMilliseconds, n, min);
}

Future<void> main(List<String> args) async {
  final days = args.isNotEmpty ? int.parse(args[0]) : 7;
  final pause = args.length > 1 ? int.parse(args[1]) : 600;
  final now = DateTime.now();
  print('$days days, ${pause}ms pause');
  final start = DateTime.now();
  var ok = 0;
  for (var i = 1; i <= days; i++) {
    final d = DateTime(now.year, now.month, now.day + i);
    final (s, ms, n, min) = await _day(d);
    final t = DateTime.now().difference(start).inMilliseconds / 1000;
    print(
      '${i.toString().padLeft(3)} t=${t.toStringAsFixed(1).padLeft(6)}s '
      '$s ${ms}ms ${ymd(d)} intervals=$n min=${min ?? '-'}',
    );
    if (s != 200) {
      print('stopped: first non-200 after $ok ok in ${t.toStringAsFixed(1)}s');
      _http.close();
      return;
    }
    ok++;
    await Future<void>.delayed(Duration(milliseconds: pause));
  }
  print('no 429: all $days days answered');
  _http.close();
}
