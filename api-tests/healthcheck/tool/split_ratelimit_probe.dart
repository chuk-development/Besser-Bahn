// Measures how hard /mob rate-limits the split-ticket fan-out.
//
// Split pricing asks `angebote/fahrplan` once per stop pair (n·(n−1)/2),
// one after another with the app's default 400 ms pause. This probe does the
// same for a 12-stop ICE route (66 pairs) over dart:io — the app's TLS stack —
// with NO retry, and logs status and latency per request. After the first 429
// it polls once every 20 s until the limit lifts, to measure the lockout.
//
//   dart run tool/split_ratelimit_probe.dart [delayMs] [stops] [parallel]
//
// [parallel] > 1 runs that many requests at once (worker pool), to find
// the burst limit the sequential app path never reaches.
import 'dart:convert';
import 'dart:io';

import 'package:besser_bahn_healthcheck/checks.dart';

const _media = 'application/x.db.vendo.mob.verbindungssuche.v9+json';
const _route = [
  ('Köln Hbf', '8000207'),
  ('Düsseldorf Hbf', '8000085'),
  ('Duisburg Hbf', '8000086'),
  ('Essen Hbf', '8000098'),
  ('Bochum Hbf', '8000041'),
  ('Dortmund Hbf', '8000080'),
  ('Hamm(Westf)Hbf', '8000149'),
  ('Bielefeld Hbf', '8000036'),
  ('Hannover Hbf', '8000152'),
  ('Wolfsburg Hbf', '8006552'),
  ('Berlin-Spandau', '8010404'),
  ('Berlin Hbf', '8011160'),
];

final _http = HttpClient();

Future<(int, int, String)> _search(String from, String to, String when) async {
  final sw = Stopwatch()..start();
  final req = await _http.postUrl(
    Uri.parse('https://$mobHost/mob/angebote/fahrplan'),
  );
  vendoHeaders(_media).forEach(
    (k, v) => req.headers.set(k, v, preserveHeaderCase: true),
  );
  final body = utf8.encode(jsonEncode({
    'autonomeReservierung': false,
    'einstiegsTypList': ['STANDARD'],
    'fahrverguenstigungen': {
      'deutschlandTicketVorhanden': false,
      'nurDeutschlandTicketVerbindungen': false,
    },
    'klasse': 'KLASSE_2',
    'reiseHin': {
      'wunsch': {
        'abgangsLocationId': 'A=1@L=$from@',
        'zielLocationId': 'A=1@L=$to@',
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
  }));
  req.contentLength = body.length;
  req.add(body);
  final res = await req.close();
  await res.drain<void>();
  return (
    res.statusCode,
    sw.elapsedMilliseconds,
    res.headers.value('retry-after') ?? '-',
  );
}

Future<void> main(List<String> args) async {
  final delay = args.isNotEmpty ? int.parse(args[0]) : 400;
  final n = args.length > 1 ? int.parse(args[1]) : _route.length;
  final stops = _route.take(n).toList();
  final d = DateTime.now().add(const Duration(days: 7));
  final when =
      '${d.year}-${two(d.month)}-${two(d.day)}T09:00:00+01:00';
  final pairs = [
    for (var i = 0; i < stops.length; i++)
      for (var j = i + 1; j < stops.length; j++) (stops[i], stops[j]),
  ];
  print('${pairs.length} pairs, ${delay}ms pause, date $when');
  final start = DateTime.now();
  final parallel = args.length > 2 ? int.parse(args[2]) : 1;
  var ok = 0, next = 0;
  DateTime? first429;
  Future<void> worker() async {
    while (first429 == null && next < pairs.length) {
      final k = next++;
      final (a, b) = pairs[k];
      await Future<void>.delayed(Duration(milliseconds: delay));
      final (s, ms, ra) = await _search(a.$2, b.$2, when);
      final t = DateTime.now().difference(start).inMilliseconds / 1000;
      print('${(k + 1).toString().padLeft(3)} '
          't=${t.toStringAsFixed(1).padLeft(6)}s  $s  ${ms}ms  '
          'retry-after=$ra  ${a.$1} → ${b.$1}');
      if (s == 200) ok++;
      if (s == 429 && first429 == null) {
        first429 = DateTime.now();
        print('first 429 after $ok ok requests in ${t.toStringAsFixed(1)}s');
      }
    }
  }
  await Future.wait([for (var w = 0; w < parallel; w++) worker()]);
  if (first429 == null) {
    print('no 429: all ${pairs.length} pairs answered ($ok × 200)');
    _http.close();
    return;
  }
  // Lockout: one request every 20 s until it lifts (max 8 min).
  while (DateTime.now().difference(first429!).inMinutes < 8) {
    await Future<void>.delayed(const Duration(seconds: 20));
    final (s, ms, ra) = await _search(stops[0].$2, stops[1].$2, when);
    final t = DateTime.now().difference(first429!).inSeconds;
    print('  lockout +${t}s: $s ${ms}ms retry-after=$ra');
    if (s == 200) {
      print('limit lifted after ~${t}s');
      break;
    }
  }
  _http.close();
}
