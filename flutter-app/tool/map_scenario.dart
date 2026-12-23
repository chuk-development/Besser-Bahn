// Scripted map benchmark that runs inside the app process.
//
//   flutter build apk --profile --target-platform android-x64 \
//     -t tool/map_scenario.dart
//
// It opens the route map and a station map, drives both with synthetic touch
// events and logs one `MAPBENCH {json}` line per phase. No DB request is made;
// only map tiles use the network. Run it twice: the first run has a cold disk
// cache, the second one a warm cache.
//
// `stallMs` is the time the UI isolate was blocked for longer than one frame,
// inside or outside a frame. It also catches work that frame timings miss,
// such as rendering a tile between two frames.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'package:besser_bahn/core/tile_cache.dart';
import 'package:besser_bahn/l10n/l10n.dart';
import 'package:besser_bahn/models/departure.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/models/trip.dart';
import 'package:besser_bahn/screens/train_lookup/widgets/train_map_view.dart';
import 'package:besser_bahn/widgets/app_map.dart';

final _nav = GlobalKey<NavigatorState>();

const _stops = [
  ('Hamburg Hbf', 53.5528, 10.0067),
  ('Hannover Hbf', 52.3765, 9.7410),
  ('Göttingen', 51.5367, 9.9268),
  ('Kassel-Wilhelmshöhe', 51.3131, 9.4469),
  ('Fulda', 50.5546, 9.6840),
  ('Würzburg Hbf', 49.8017, 9.9358),
  ('Nürnberg Hbf', 49.4456, 11.0826),
  ('Ingolstadt Hbf', 48.7446, 11.4373),
  ('München Hbf', 48.1403, 11.5600),
];

/// About 8000 points, the size of a long ICE run from `zuglauf`.
List<Map<String, double>> _track() {
  final out = <Map<String, double>>[];
  for (var s = 0; s < _stops.length - 1; s++) {
    final a = _stops[s], b = _stops[s + 1];
    for (var i = 0; i < 1000; i++) {
      final t = i / 1000;
      final bend = math.sin(t * math.pi) * 0.05 * math.sin(t * 40);
      out.add({
        'lat': a.$2 + (b.$2 - a.$2) * t + bend * 0.4,
        'lng': a.$3 + (b.$3 - a.$3) * t + bend,
      });
    }
  }
  out.add({'lat': _stops.last.$2, 'lng': _stops.last.$3});
  return out;
}

Trip _trip() {
  final start = DateTime.now().subtract(const Duration(minutes: 100));
  Station st((String, double, double) s) =>
      Station(id: s.$1, name: s.$1, latitude: s.$2, longitude: s.$3);
  return Trip(
    id: 'bench',
    line: const TransitLine(
      name: 'ICE 1',
      fahrtNr: '',
      productName: 'ICE',
      product: 'nationalExpress',
    ),
    direction: _stops.last.$1,
    origin: st(_stops.first),
    destination: st(_stops.last),
    stopovers: [
      for (var i = 0; i < _stops.length; i++)
        Stopover(
          stop: st(_stops[i]),
          arrival: i == 0 ? null : start.add(Duration(minutes: 40 * i - 2)),
          departure: i == _stops.length - 1
              ? null
              : start.add(Duration(minutes: 40 * i)),
        ),
    ],
    polyline: _track(),
  );
}

class _Phase {
  final frames = <ui.FrameTiming>[];
  final watch = Stopwatch()..start();
  var stallUs = 0;
  var worstUs = 0;
  Timer? _timer;

  void start() {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    final lag = Stopwatch()..start();
    _timer = Timer.periodic(const Duration(milliseconds: 4), (_) {
      final us = lag.elapsedMicroseconds;
      lag.reset();
      if (us > 16667) stallUs += us - 4000;
      if (us > worstUs) worstUs = us;
    });
  }

  void _onTimings(List<ui.FrameTiming> t) => frames.addAll(t);

  Map<String, Object> stop() {
    _timer?.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    double pct(List<int> v, double p) =>
        v.isEmpty ? 0 : (v..sort())[((v.length - 1) * p).round()] / 1000;
    final b = [for (final f in frames) f.buildDuration.inMicroseconds];
    final r = [for (final f in frames) f.rasterDuration.inMicroseconds];
    return {
      'secs': (watch.elapsedMilliseconds / 100).round() / 10,
      'frames': frames.length,
      'uiSumMs': b.fold<int>(0, (a, c) => a + c) ~/ 1000,
      'uiP50': pct(b, .5),
      'uiP90': pct(b, .9),
      'uiP99': pct(b, .99),
      'uiMax': pct(b, 1),
      'rasterP50': pct(r, .5),
      'rasterP99': pct(r, .99),
      'stallMs': stallUs ~/ 1000,
      'worstMs': worstUs ~/ 1000,
      'rssMb': ProcessInfo.currentRss >> 20,
    };
  }
}

Future<void> _phase(
  String name,
  FutureOr<Map<String, Object>?> Function() body,
) async {
  final p = _Phase()..start();
  final extra = await body();
  // Frame timings reach Dart in batches, up to one second late.
  final result = p.watch.elapsedMilliseconds;
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  // ignore: avoid_print
  print(
    'MAPBENCH ${jsonEncode({'phase': name, 'bodyMs': result, ...p.stop(), ...?extra})}',
  );
}

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

/// Milliseconds until every tile in the tree has an image, for 400 ms in a row.
Future<Map<String, Object>> _tilesReady({int timeoutMs = 12000}) async {
  final w = Stopwatch()..start();
  int? since;
  var count = 0;
  while (w.elapsedMilliseconds < timeoutMs) {
    var total = 0, missing = 0;
    void visit(Element e) {
      final widget = e.widget;
      if (widget is RawImage) {
        total++;
        if (widget.image == null) missing++;
      }
      e.visitChildren(visit);
    }

    final ctx = _nav.currentContext;
    if (ctx != null) (ctx as Element).visitChildren(visit);
    if (total > 0 && missing == 0) {
      since ??= w.elapsedMilliseconds;
      count = total;
      if (w.elapsedMilliseconds - since > 400) {
        return {'tilesReadyMs': since, 'tiles': count};
      }
    } else {
      since = null;
    }
    await _wait(20);
  }
  final missing = <String>[];
  void visit(Element e) {
    final widget = e.widget;
    if (widget is RawImage && widget.image == null) {
      var where = '?';
      e.visitAncestorElements((a) {
        if (a.widget.runtimeType.toString() == 'Tile') {
          final image = (a.widget as dynamic).tileImage as TileImage;
          where =
              '${image.coordinates} error=${image.loadError} '
              'started=${image.loadStarted} ${image.imageProvider.runtimeType}';
          return false;
        }
        return true;
      });
      missing.add(where);
    }
    e.visitChildren(visit);
  }

  (_nav.currentContext! as Element).visitChildren(visit);
  // ignore: avoid_print, invalid_use_of_visible_for_testing_member
  print('MAPSTATE ${TileCache.basemap?.debugState} missing $missing');
  return {'tilesReadyMs': -1, 'tiles': count};
}

int _pointer = 100;

void _send(PointerEvent e) => GestureBinding.instance.handlePointerEvent(e);

Future<void> _drag(Offset from, Offset by, {int steps = 18}) async {
  final id = ++_pointer;
  final view = ui.PlatformDispatcher.instance.views.first.viewId;
  final t = Stopwatch()..start();
  _send(PointerDownEvent(viewId: view, pointer: id, position: from));
  var last = from;
  for (var i = 1; i <= steps; i++) {
    await _wait(16);
    final at = from + by * (i / steps);
    _send(
      PointerMoveEvent(
        viewId: view,
        pointer: id,
        timeStamp: t.elapsed,
        position: at,
        delta: at - last,
      ),
    );
    last = at;
  }
  _send(
    PointerUpEvent(
      viewId: view,
      pointer: id,
      timeStamp: t.elapsed,
      position: last,
    ),
  );
  await _wait(250);
}

Future<void> _pinch(Offset c, double from, double to, {int steps = 24}) async {
  final a = ++_pointer, b = ++_pointer;
  final view = ui.PlatformDispatcher.instance.views.first.viewId;
  final t = Stopwatch()..start();
  Offset at(double r, int sign) => c + Offset(r * sign, r * 0.3 * sign);
  _send(PointerDownEvent(viewId: view, pointer: a, position: at(from, -1)));
  _send(PointerDownEvent(viewId: view, pointer: b, position: at(from, 1)));
  var last = from;
  for (var i = 1; i <= steps; i++) {
    await _wait(16);
    final r = from + (to - from) * i / steps;
    for (final (id, s) in [(a, -1), (b, 1)]) {
      _send(
        PointerMoveEvent(
          viewId: view,
          pointer: id,
          timeStamp: t.elapsed,
          position: at(r, s),
          delta: at(r, s) - at(last, s),
        ),
      );
    }
    last = r;
  }
  _send(PointerUpEvent(viewId: view, pointer: a, position: at(to, -1)));
  _send(PointerUpEvent(viewId: view, pointer: b, position: at(to, 1)));
  await _wait(300);
}

class _Station extends StatelessWidget {
  final MapController controller;
  const _Station(this.controller);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AppMap(
      controller: controller,
      initialCenter: const LatLng(53.5528, 10.0067),
      initialZoom: 17.5,
      minZoom: 13,
      indoorLevel: 'GROUND_FLOOR',
      dbAttribution: true,
      children: [
        MarkerLayer(
          markers: [
            for (var i = 0; i < 80; i++)
              Marker(
                point: LatLng(
                  53.5528 + (i % 9 - 4) * 0.0003,
                  10.0067 + (i ~/ 9 - 4) * 0.0005,
                ),
                width: 30,
                height: 30,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(Icons.train, size: 16),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

Future<void> _run() async {
  await _wait(1500);
  final size = MediaQuery.sizeOf(_nav.currentContext!);
  final c = size.center(Offset.zero);
  final trip = _trip();
  Route<void> route(Widget w) => PageRouteBuilder(pageBuilder: (_, _, _) => w);

  await _phase('route.open', () {
    unawaited(_nav.currentState!.push(route(TrainMapView(trip: trip))));
    return _tilesReady();
  });
  await _phase('route.idle', () async {
    await _wait(5000);
    return null;
  });
  await _phase('route.pan', () async {
    for (var i = 0; i < 10; i++) {
      await _drag(c, Offset(i.isEven ? 130 : -130, i % 3 == 0 ? 200 : -150));
    }
    return _tilesReady();
  });
  await _phase('route.zoom', () async {
    for (var i = 0; i < 5; i++) {
      await _pinch(c, 40, 170);
    }
    for (var i = 0; i < 4; i++) {
      await _drag(c, Offset(i.isEven ? 130 : -130, 90));
    }
    for (var i = 0; i < 5; i++) {
      await _pinch(c, 170, 40);
    }
    return _tilesReady();
  });
  await _phase('route.close', () async {
    _nav.currentState!.pop();
    await _wait(1500);
    return null;
  });

  for (final pass in ['first', 'again']) {
    final controller = MapController();
    await _phase('station.open.$pass', () {
      unawaited(_nav.currentState!.push(route(_Station(controller))));
      return _tilesReady();
    });
    if (pass == 'first') {
      await _phase('station.pan', () async {
        for (var i = 0; i < 10; i++) {
          await _drag(c, Offset(i.isEven ? 150 : -150, i % 3 == 0 ? 220 : -90));
        }
        return null;
      });
      await _phase('station.zoom', () async {
        for (var i = 0; i < 2; i++) {
          await _pinch(c, 170, 50);
        }
        for (var i = 0; i < 2; i++) {
          await _pinch(c, 50, 170);
        }
        return null;
      });
    }
    _nav.currentState!.pop();
    await _wait(1200);
    controller.dispose();
  }
  // ignore: avoid_print
  print('MAPBENCH DONE');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await L10n.loadFromPrefs();
  await TileCache.init();
  await TileCache.ensureStyle();
  runApp(
    ProviderScope(
      child: MaterialApp(
        navigatorKey: _nav,
        home: const Scaffold(body: Center(child: Text('map bench'))),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
}
