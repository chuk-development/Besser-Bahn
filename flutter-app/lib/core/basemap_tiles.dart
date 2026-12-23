import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart' hide TileLayer;
import 'package:flutter_map/flutter_map.dart' as fm show TileLayer;
import 'package:http/http.dart' as http;
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vt;

import 'app_log.dart';
import 'basemap_style_cache.dart';

/// Turns OpenFreeMap vector tiles into images for flutter_map.
///
/// This replaces the `vector_map_tiles` layer. That package sent every parsed
/// tile between isolates five times (each send copies the whole tile on the
/// sending side, three of them on the UI isolate), decoded every property of
/// every feature (place names in dozens of languages), drew up to eight tiles
/// back to back on the UI isolate, held each finished tile back until its PNG
/// was encoded and stored, and listed the whole cache folder every 20 tiles.
///
/// Here one tile takes this way:
///
///  1. Flutter's [ImageCache], keyed by tile and style: no work at all. The
///     provider lives as long as the app, so a map that opens again has its
///     tiles in the first frame.
///  2. The rendered PNG on disk: read and decoded off the UI isolate.
///  3. A worker isolate reads the `.pbf`, keeps only what the style draws at
///     this zoom, cuts it to the tile and sends the result once. The UI isolate
///     draws it, at most one step per frame, and shows it. The PNG is written
///     later, one at a time.
///
/// A tile that scrolled away before its turn is dropped at every step.
class BasemapTileProvider extends TileProvider {
  BasemapTileProvider({
    required this.style,
    required this.cacheFolder,
    required this.client,
    required this.blocked,
    required this.onNetworkError,
    required this.freshSources,
  }) : _sources = style.sources;

  final BasemapStyle style;
  final Future<Directory> Function() cacheFolder;
  final http.Client client;

  /// True while the tile host is unreachable: then nothing is requested.
  final bool Function() blocked;
  final void Function() onNetworkError;

  /// Asks the tile host where its tiles are now, see [refreshSources].
  final Future<Map<String, BasemapSourceTiles>> Function() freshSources;

  Map<String, BasemapSourceTiles> _sources;
  Future<bool>? _refresh;

  /// Pixels per logical pixel in a rendered tile.
  static const _scale = 2.0;

  /// How many tiles are read or parsed at the same time.
  static const _parallel = 6;

  late final Future<String> _folder = cacheFolder().then((d) => d.path);
  late final BasemapWorkers _workers = BasemapWorkers(style);
  late final Future<ui.Image?> _atlas = _decodeAtlas();

  /// How many live tiles on screen want a key. flutter_map completes
  /// `cancelLoading` when it disposes a tile.
  final _demand = <BasemapTileKey, int>{};
  final _waiting = Queue<_Job>();
  var _running = 0;

  /// Network responses in flight, so the 16 tiles cut out of one z14 tile ask
  /// for it once.
  final _downloads = <String, Future<Uint8List?>>{};

  Future<void> _uiTurn = Future.value();
  final _unsaved = Queue<({String path, ui.Image image})>();
  var _saving = false;

  @override
  bool get supportsCancelLoading => true;

  @override
  ImageProvider getImage(TileCoordinates coordinates, fm.TileLayer options) =>
      getImageWithCancelLoadingSupport(
        coordinates,
        options,
        Completer<void>().future,
      );

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    fm.TileLayer options,
    Future<void> cancelLoading,
  ) {
    final key = BasemapTileKey(
      style.cacheKey,
      coordinates.z,
      coordinates.x,
      coordinates.y,
    );
    _demand[key] = (_demand[key] ?? 0) + 1;
    unawaited(
      cancelLoading.whenComplete(() {
        final left = (_demand[key] ?? 1) - 1;
        left > 0 ? _demand[key] = left : _demand.remove(key);
      }),
    );
    return _BasemapImage(this, key);
  }

  bool _wanted(BasemapTileKey key) => _demand.containsKey(key);

  /// Queue state, for `tool/map_scenario.dart`.
  String get debugState =>
      'running $_running, waiting ${_waiting.length}, '
      'wanted ${_demand.length}, downloads ${_downloads.keys.toList()}, '
      'unsaved ${_unsaved.length}';

  /// Ends the worker isolates. For a provider that is replaced by another.
  void close() => _workers.close();

  // --- queue ----------------------------------------------------------------

  ImageStreamCompleter _load(BasemapTileKey key) {
    final completer = _TileCompleter();
    _waiting.add((key: key, completer: completer));
    _pump();
    return completer;
  }

  void _pump() {
    while (_running < _parallel && _waiting.isNotEmpty) {
      final job = _waiting.removeFirst();
      _running++;
      unawaited(
        _run(job).whenComplete(() {
          _running--;
          _pump();
        }),
      );
    }
  }

  Future<void> _run(_Job job) async {
    try {
      final image = await _image(job.key);
      if (image == null) {
        // Nobody waits for this tile any more. ImageCache keeps the unfinished
        // entry, and a later request would then wait on it forever.
        PaintingBinding.instance.imageCache.evict(job.key);
        return;
      }
      job.completer.finish(ImageInfo(image: image, scale: _scale));
    } catch (e, st) {
      PaintingBinding.instance.imageCache.evict(job.key);
      job.completer.fail(e, st);
    }
  }

  /// The finished tile, or null when it is no longer wanted.
  Future<ui.Image?> _image(BasemapTileKey key) async {
    if (!_wanted(key)) return null;
    final folder = await _folder;
    final png = '$folder/${key.fileName}';
    final stored = await _decodeFile(png);
    if (stored != null) return stored;
    if (!_wanted(key)) return null;

    final tileset = await _tileset(key, folder);
    if (tileset == null || !_wanted(key)) return null;

    // Two short steps in two frames instead of one long one: build the paths,
    // then draw.
    final zoom = key.z.toDouble();
    final ready = await _onUiTurn(
      () => vt.TilesetPreprocessor(
        style.themeAt(key.z),
        initializeGeometry: true,
      ).preprocess(tileset, zoom: zoom),
    );
    if (!_wanted(key)) return null;
    final atlas = await _atlas;
    final picture = await _onUiTurn(() => _draw(ready, zoom, atlas));
    final ui.Image image;
    try {
      final size = (_tileSize * _scale).toInt();
      image = await picture.toImage(size, size);
    } finally {
      picture.dispose();
    }
    _saveLater(png, image);
    return image;
  }

  /// Runs [work] alone in the gap after a frame. Several finished tiles in one
  /// gap would add up to a visible stall.
  Future<T> _onUiTurn<T>(T Function() work) {
    final result = _uiTurn.then((_) async {
      final scheduler = SchedulerBinding.instance;
      if (scheduler.framesEnabled && scheduler.hasScheduledFrame) {
        await scheduler.endOfFrame.timeout(
          const Duration(milliseconds: 100),
          onTimeout: () {},
        );
      } else {
        await Future<void>.delayed(Duration.zero);
      }
      return work();
    });
    _uiTurn = result.then((_) {}, onError: (_) {});
    return result;
  }

  // --- data -----------------------------------------------------------------

  /// Takes over the current tile addresses. True when they changed.
  ///
  /// OpenFreeMap puts the date of the map build into the address and deletes
  /// old builds, while our style comes from disk. Runs once per provider: in
  /// the background when the stored style is old, or on the first tile that is
  /// not there.
  Future<bool> refreshSources() => _refresh ??= () async {
    try {
      final fresh = await freshSources();
      final changed = _sources.keys.any(
        (k) => fresh[k] != null && fresh[k]!.template != _sources[k]!.template,
      );
      _sources = {for (final k in _sources.keys) k: fresh[k] ?? _sources[k]!};
      return changed;
    } catch (_) {
      _refresh = null; // offline: ask again next time
      return false;
    }
  }();

  Future<vt.Tileset?> _tileset(BasemapTileKey key, String folder) async {
    final parts = [
      for (final e in _sources.entries)
        if (key.z >= e.value.minZoom)
          TilePart.of(key.z, key.x, key.y, e.key, e.value),
    ];
    var bytes = const <String, Uint8List>{};
    for (var attempt = 0; ; attempt++) {
      final answer = await _workers.prepare(
        zoom: key.z,
        folder: folder,
        parts: parts,
        bytes: bytes,
      );
      if (answer.missing.isEmpty) return answer.tileset;
      if (attempt > 0) throw StateError('basemap tile unreadable: $key');
      if (!_wanted(key)) return null;
      bytes = {
        for (final part in answer.missing)
          part.fileName: await _download(part, folder) ?? Uint8List(0),
      };
    }
  }

  /// The tile body, or null when the source has nothing there (open sea).
  Future<Uint8List?> _download(TilePart part, String folder) =>
      _downloads[part.fileName] ??= _fetch(
        part,
        folder,
      ).whenComplete(() => unawaited(_downloads.remove(part.fileName)));

  Future<Uint8List?> _fetch(TilePart part, String folder) async {
    var response = await _get(part);
    if (response.statusCode == 404 && await refreshSources()) {
      response = await _get(part);
    }
    if (response.statusCode == 204 || response.statusCode == 404) return null;
    final body = response.bodyBytes;
    unawaited(writeFileAtomically('$folder/${part.fileName}', body));
    return body;
  }

  /// One tile request. A dropped connection is normal on a train, and
  /// flutter_map leaves a hole where a tile failed until the rider moves the
  /// map away, so it is tried again twice.
  Future<http.Response> _get(TilePart part) async {
    for (var attempt = 1; ; attempt++) {
      if (blocked()) throw const _TileHostDown();
      try {
        final response = await client
            .get(_sources[part.source]!.url(part.z, part.x, part.y))
            .timeout(const Duration(seconds: 12));
        if (const [200, 204, 404].contains(response.statusCode)) {
          return response;
        }
        throw HttpException(
          'Failed to load the tile: HTTP ${response.statusCode}',
        );
      } catch (_) {
        onNetworkError();
        if (attempt == 3) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
      }
    }
  }

  Future<ui.Image?> _decodeAtlas() async {
    final bytes = style.spriteImage;
    if (bytes == null) return null;
    try {
      return await _decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (e) {
      AppLog.log('basemap sprites unreadable ($e)', tag: 'map');
      return null;
    }
  }

  static Future<ui.Image?> _decodeFile(String path) async {
    final ui.ImmutableBuffer buffer;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(path);
    } catch (_) {
      return null; // not stored yet
    }
    try {
      return await _decode(buffer);
    } catch (_) {
      // A damaged file would fail again next time. Drop it and draw the tile.
      unawaited(File(path).delete().then((_) {}, onError: (_) {}));
      return null;
    }
  }

  static Future<ui.Image> _decode(ui.ImmutableBuffer buffer) async {
    // Takes ownership of the buffer and disposes it.
    final codec = await ui.instantiateImageCodecFromBuffer(buffer);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  // --- drawing --------------------------------------------------------------

  static const _tileSize = 256.0;

  ui.Picture _draw(vt.Tileset tileset, double zoom, ui.Image? atlas) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      const Offset(0, 0) & const Size.square(_tileSize * _scale),
    )..scale(_scale);
    vt.Renderer(theme: style.theme).render(
      canvas,
      vt.TileSource(
        tileset: tileset,
        spriteAtlas: atlas,
        spriteIndex: atlas == null ? null : style.sprites,
      ),
      zoomScaleFactor: 1,
      zoom: zoom,
      rotation: 0,
    );
    return recorder.endRecording();
  }

  // --- storing --------------------------------------------------------------

  void _saveLater(String path, ui.Image image) {
    // A long pan can finish tiles faster than they encode. The image is about
    // 1 MB each, so the oldest ones are given up; they can be drawn again.
    if (_unsaved.length >= 32) _unsaved.removeFirst().image.dispose();
    _unsaved.add((path: path, image: image.clone()));
    if (!_saving) unawaited(_saveAll());
  }

  Future<void> _saveAll() async {
    _saving = true;
    while (_unsaved.isNotEmpty) {
      // Tiles on screen first: encoding shares a thread with decoding.
      await Future<void>.delayed(
        Duration(milliseconds: _running > 0 ? 250 : 30),
      );
      if (_unsaved.isEmpty) break;
      final next = _unsaved.removeFirst();
      try {
        final data = await next.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (data != null) {
          await writeFileAtomically(next.path, data.buffer.asUint8List());
        }
      } catch (_) {
        // Only a cache. The tile is drawn again next time.
      } finally {
        next.image.dispose();
      }
    }
    _saving = false;
  }
}

/// Writes through a temporary name, so a killed app never leaves half a tile
/// under the final one.
Future<void> writeFileAtomically(String path, Uint8List bytes) async {
  final part = File('$path.part');
  try {
    await part.writeAsBytes(bytes);
    await part.rename(path);
  } catch (_) {
    // Best effort: disk full or folder cleared.
  }
}

/// Deletes tiles older than [maxAge], then the least recently used ones until
/// the folder holds at most [maxBytes]. Runs in its own isolate.
Future<void> trimTileFolder(
  String folder, {
  required int maxBytes,
  required Duration maxAge,
}) => Isolate.run(() {
  final oldest = DateTime.now().subtract(maxAge);
  final files = <({File file, FileStat stat})>[];
  var total = 0;
  for (final entry in Directory(folder).listSync().whereType<File>()) {
    final stat = entry.statSync();
    if (stat.modified.isBefore(oldest)) {
      _deleteQuietly(entry);
    } else {
      files.add((file: entry, stat: stat));
      total += stat.size;
    }
  }
  if (total <= maxBytes) return;
  files.sort((a, b) => a.stat.accessed.compareTo(b.stat.accessed));
  for (final f in files) {
    _deleteQuietly(f.file);
    total -= f.stat.size;
    if (total <= maxBytes) return;
  }
});

/// Deletes the oldest files of [folder] (by mtime) until [count] remain. Runs
/// in its own isolate.
Future<void> trimToNewestFiles(String folder, int count) => Isolate.run(() {
  final files = Directory(folder).listSync().whereType<File>().toList();
  if (files.length <= count) return;
  final modified = {for (final f in files) f: f.statSync().modified};
  files.sort((a, b) => modified[a]!.compareTo(modified[b]!));
  files.take(files.length - count).forEach(_deleteQuietly);
});

void _deleteQuietly(File f) {
  try {
    f.deleteSync();
  } catch (_) {
    // Gone already.
  }
}

typedef _Job = ({BasemapTileKey key, _TileCompleter completer});

class _TileHostDown implements Exception {
  const _TileHostDown();
  @override
  String toString() => 'Failed to load the tile: host unreachable, paused';
}

/// What a rendered tile is stored under, in memory and on disk.
@immutable
class BasemapTileKey {
  final String style;
  final int z, x, y;
  const BasemapTileKey(this.style, this.z, this.x, this.y);

  String get fileName => '$style-$z-$x-$y.png';

  @override
  bool operator ==(Object other) =>
      other is BasemapTileKey &&
      other.x == x &&
      other.y == y &&
      other.z == z &&
      other.style == style;

  @override
  int get hashCode => Object.hash(style, z, x, y);

  @override
  String toString() => 'BasemapTileKey($z/$x/$y)';
}

@immutable
class _BasemapImage extends ImageProvider<BasemapTileKey> {
  final BasemapTileProvider provider;
  final BasemapTileKey tile;
  const _BasemapImage(this.provider, this.tile);

  @override
  Future<BasemapTileKey> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(tile);

  @override
  ImageStreamCompleter loadImage(
    BasemapTileKey key,
    ImageDecoderCallback decode,
  ) => provider._load(key);
}

class _TileCompleter extends ImageStreamCompleter {
  void finish(ImageInfo info) {
    try {
      setImage(info);
    } on StateError {
      info.dispose(); // the stream was disposed meanwhile
    }
  }

  void fail(Object error, StackTrace stack) =>
      reportError(exception: error, stack: stack, silent: true);
}

// --- worker isolates ---------------------------------------------------------

/// The part of a source tile that one map tile shows.
///
/// The tile host cuts its tiles for 512 px, flutter_map asks in 256 px steps.
/// So a map tile takes its data one zoom level above its own, and four map
/// tiles share one download. With a source tile per map tile, opening the map
/// of a long ICE run cost about 8 MB, a quarter MB per tile.
@immutable
class TilePart {
  final String source;
  final int z, x, y;

  /// The source tile's edge is [parts] map tiles long; this is column [column],
  /// row [row] of them.
  final int parts, column, row;

  /// The same place at the map tile's own zoom level. Used when only that one
  /// is on disk: offline packages hold their tiles by the zoom they are for.
  final TilePart? exact;

  const TilePart._(
    this.source,
    this.z,
    this.x,
    this.y,
    this.parts,
    this.column,
    this.row, [
    this.exact,
  ]);

  factory TilePart.of(
    int z,
    int x,
    int y,
    String source,
    BasemapSourceTiles tiles,
  ) {
    TilePart at(int up, [TilePart? exact]) {
      final parts = 1 << up;
      return TilePart._(
        source,
        z - up,
        x >> up,
        y >> up,
        parts,
        x % parts,
        y % parts,
        exact,
      );
    }

    final least = math.max(0, z - tiles.maxZoom);
    final shared = math.max(least, z - 1 >= tiles.minZoom ? 1 : 0);
    return shared == least ? at(least) : at(shared, at(least));
  }

  /// The name `TileCache.vectorTileFileName` gives the file. The offline
  /// package stores its tiles under the same name.
  String get fileName => '${z}_${x}_${y}_$source.pbf';
}

typedef WorkerAnswer = ({vt.Tileset? tileset, List<TilePart> missing});

/// Parses vector tiles off the UI isolate.
///
/// Tiles with the same ancestor go to the same worker, which keeps the last
/// few parsed ones: at station zoom, one z14 tile serves hundreds of map tiles.
class BasemapWorkers {
  BasemapWorkers(this._style);

  final BasemapStyle _style;

  /// Parsing runs beside the UI, raster and IO threads, so not on all cores.
  static final int count = Platform.numberOfProcessors >= 6 ? 3 : 2;
  final _workers = List<Future<_Worker>?>.filled(count, null);

  void close() {
    for (final worker in _workers) {
      worker?.then((w) => w.isolate.kill());
    }
    _workers.fillRange(0, count, null);
  }

  Future<WorkerAnswer> prepare({
    required int zoom,
    required String folder,
    required List<TilePart> parts,
    required Map<String, Uint8List> bytes,
  }) async {
    final first = parts.isEmpty ? null : parts.first;
    final index = first == null ? 0 : (first.x * 31 + first.y) % count;
    final worker = await (_workers[index] ??= _Worker.spawn(_style));
    return worker.ask(_Request(zoom, folder, parts, bytes));
  }
}

class _Worker {
  final Isolate isolate;
  final SendPort _port;
  final Map<int, Completer<WorkerAnswer>> _pending;
  var _nextId = 0;

  _Worker._(this.isolate, this._port, this._pending);

  static Future<_Worker> spawn(BasemapStyle style) async {
    final pending = <int, Completer<WorkerAnswer>>{};
    final port = Completer<SendPort>();
    final receive = ReceivePort('basemap')
      ..listen((message) {
        if (message is SendPort) return port.complete(message);
        final (id, answer, error) = message as (int, WorkerAnswer?, String?);
        final waiting = pending.remove(id);
        answer != null
            ? waiting?.complete(answer)
            : waiting?.completeError(StateError(error ?? 'basemap worker'));
      });
    final isolate = await Isolate.spawn(_workerMain, (
      receive.sendPort,
      style.theme,
      style.usedNames,
    ), debugName: 'basemap');
    return _Worker._(isolate, await port.future, pending);
  }

  Future<WorkerAnswer> ask(_Request request) {
    final id = _nextId++;
    final completer = _pending[id] = Completer<WorkerAnswer>();
    _port.send((id, request));
    return completer.future;
  }
}

class _Request {
  final int zoom;
  final String folder;
  final List<TilePart> parts;

  /// Bodies that were not on disk. Empty bytes mean "nothing there".
  final Map<String, Uint8List> bytes;
  const _Request(this.zoom, this.folder, this.parts, this.bytes);
}

void _workerMain((SendPort, vt.Theme, Set<String>) setup) {
  final (reply, theme, usedNames) = setup;
  final parser = BasemapTileParser(theme, usedNames);
  final receive = ReceivePort();
  reply.send(receive.sendPort);
  receive.listen((message) {
    final (id, request) = message as (int, _Request);
    try {
      reply.send((id, parser.prepare(request), null));
    } catch (e) {
      reply.send((id, null, '$e'));
    }
  });
}

/// The worker's side: `.pbf` bytes to a tileset that only holds what the style
/// draws. Plain Dart, so tests call it without an isolate.
class BasemapTileParser {
  BasemapTileParser(this._theme, this._usedNames);

  final vt.Theme _theme;
  final Set<String> _usedNames;

  static const _tileSize = 256.0;

  /// Extra pixels around a cut-out, so that outlines and labels run across the
  /// tile edge instead of ending at it.
  static const _margin = 12.0;

  /// Parsed ancestors, last used at the end.
  final _parsed = <String, vt.TileData>{};
  static const _keepParsed = 4;

  final _themeByZoom = <int, vt.Theme>{};
  final _factoryByZoom = <int, vt.TileFactory>{};

  vt.Theme _themeAt(int zoom) =>
      _themeByZoom[zoom] ??= _theme.atZoom(zoom.toDouble());

  WorkerAnswer prepare(Object request) {
    final r = request as _Request;
    return prepareParts(r.zoom, r.folder, r.parts, r.bytes);
  }

  WorkerAnswer prepareParts(
    int zoom,
    String folder,
    List<TilePart> parts,
    Map<String, Uint8List> bytes,
  ) {
    final missing = <TilePart>[];
    final tiles = <String, vt.Tile>{};
    for (final part in parts) {
      final exact = part.exact;
      final shared = _data(part, zoom, folder, bytes[part.fileName]);
      if (shared != null) {
        tiles[part.source] = _cut(shared, part).toTile();
      } else if (exact != null && _data(exact, zoom, folder, null) != null) {
        tiles[part.source] = _cut(
          _data(exact, zoom, folder, null)!,
          exact,
        ).toTile();
      } else {
        missing.add(part);
      }
    }
    if (missing.isNotEmpty) return (tileset: null, missing: missing);
    final tileset = vt.TilesetPreprocessor(
      _themeAt(zoom),
    ).preprocess(vt.Tileset(tiles), zoom: zoom.toDouble());
    return (tileset: tileset, missing: const []);
  }

  vt.TileData? _data(
    TilePart part,
    int zoom,
    String folder,
    Uint8List? supplied,
  ) {
    // The layers kept depend on the zoom, so the zoom is part of the key.
    final key = '$zoom/${part.fileName}';
    final known = _parsed.remove(key);
    if (known != null) return _parsed[key] = known;

    var body = supplied;
    if (body == null) {
      try {
        body = File('$folder/${part.fileName}').readAsBytesSync();
      } on FileSystemException {
        return null;
      }
    }
    final data = body.isEmpty
        ? vt.TileData(layers: const [])
        : _parse(body, zoom);
    _parsed[key] = data;
    if (_parsed.length > _keepParsed) _parsed.remove(_parsed.keys.first);
    return data;
  }

  vt.TileData _parse(Uint8List body, int zoom) {
    final tile = vt.VectorTileReader().read(body);
    for (final layer in tile.layers) {
      final keep = [for (final k in layer.keys) _usedNames.contains(k)];
      for (final feature in layer.features) {
        final tags = feature.tags;
        feature.tags = [
          for (var i = 0; i + 1 < tags.length; i += 2)
            if (keep[tags[i]]) ...[tags[i], tags[i + 1]],
        ];
      }
    }
    final factory = _factoryByZoom[zoom] ??= vt.TileFactory(
      _themeAt(zoom),
      const vt.Logger.noop(),
    );
    return factory.createTileData(tile);
  }

  static vt.TileData _cut(vt.TileData data, TilePart part) {
    if (part.parts == 1 || data.layers.isEmpty) return data;
    final edge = _tileSize / part.parts;
    final margin = _margin / part.parts;
    final left = part.column * edge, top = part.row * edge;
    final clipped = vt.TileClip(
      bounds: math.Rectangle(
        left - margin,
        top - margin,
        edge + 2 * margin,
        edge + 2 * margin,
      ),
    ).clip(data);
    return vt.TileTranslate(
      math.Point(-left, -top),
      scale: part.parts.toDouble(),
    ).translate(clipped);
  }
}
