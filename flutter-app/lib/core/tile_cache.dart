import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';
import 'app_log.dart';
import 'basemap_style_cache.dart';
import 'basemap_tiles.dart';
import 'offline_package.dart';

/// A 1×1 fully transparent PNG, shown in place of a tile that fails to load so
/// flutter_map renders it silently instead of bubbling the error up to the
/// console (belt-and-suspenders with the errorTileCallback + global filter).
final Uint8List _transparentTile = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// Persistent on-disk cache for raster map tiles — a pure-Dart filesystem LRU,
/// no native backend (previously FMTC's ObjectBox store, dropped so the app
/// carries no non-free native lib).
///
/// Goal (user-chosen): keep ~50 MB of tiles on disk, evicting the oldest when
/// full, so re-opening the map — even after an app restart — paints instantly
/// from disk instead of re-downloading every tile. Only the two RASTER layers
/// use this (the last-resort raster basemap fallback + bahnhof.de indoor
/// tiles); the main VECTOR basemap keeps its own, see [BasemapTileProvider].
///
/// Eviction: [_DiskTileStore] counts **files** and deletes the OLDEST (by
/// mtime, touched on every cache hit) past [_maxTiles] → LRU. ~50 MB ≈ 1500
/// tiles at ~30 KB each. Freshness: a cached tile older than [_validDuration]
/// is re-fetched.
///
/// Init is best-effort: on any failure (or a platform with no writable cache
/// dir) we silently fall back to a network-only [_CachingTileProvider] that
/// still shares the connection-capped client — the map works, tiles just
/// aren't persisted.
class TileCache {
  TileCache._();

  static const _maxTiles = 1500; // ≈ 50 MB; oldest evicted past this (LRU)
  static const _validDuration = Duration(days: 30);

  static bool _ready = false;
  static bool get isReady => _ready;

  static Future<void> init() async {
    try {
      await _DiskTileStore.init(maxTiles: _maxTiles);
      _ready = true;
      AppLog.log(
        'tile cache ready (disk LRU, maxTiles $_maxTiles)',
        tag: 'map',
      );
    } catch (e) {
      _ready = false;
      AppLog.log('tile cache unavailable → network only ($e)', tag: 'map');
    }
  }

  /// Shared HTTP client for ALL tile fetches, with a HARD cap on concurrent
  /// connections per host. This is the core fix for "the map chokes the whole
  /// app": flutter_map otherwise open UNLIMITED parallel connections, and
  /// NetworkTileProvider's default wraps a RetryClient that retries every
  /// failure — so a wide map fires hundreds-to-thousands of tile requests at
  /// once, saturating the app's connection pool until unrelated calls
  /// (bahnhof.de station maps, the route polyline) time out. Verified: the
  /// device reaches every host in <1 s via curl, yet the app timed out at 12 s —
  /// self-inflicted by the flood. Capping connections makes excess tiles QUEUE
  /// instead of flooding, and NO RetryClient means no failure amplification.
  static final http.Client _tileHttp = IOClient(
    HttpClient()
      ..maxConnectionsPerHost = 6
      ..connectionTimeout = const Duration(seconds: 12),
  );

  /// A disk-caching (cache-first) tile provider, wrapped in a circuit breaker
  /// (see [_BreakerTileProvider]). When the disk store is down it degrades to
  /// network-only but still shares the connection-capped [_tileHttp].
  /// [headers] is forwarded (e.g. the `Referer` the indoor tiles require).
  /// [allow], when given, is asked for EVERY tile right before it would be
  /// fetched; false serves the shared transparent tile instead (no network,
  /// decoded once). The indoor floor plan uses it to refuse tiles while the
  /// live camera is zoomed out — see `_IndoorLayer` in app_map.dart.
  static TileProvider provider({
    Map<String, String>? headers,
    bool Function()? allow,
  }) {
    return _BreakerTileProvider(
      _CachingTileProvider(
        client: _tileHttp,
        headers: headers,
        persist: _ready,
        validDuration: _validDuration,
      ),
      allow: allow,
    );
  }

  /// One shared transparent tile. A single [MemoryImage] instance, so the
  /// image cache decodes it once however many tiles it stands in for.
  static final MemoryImage _blank = MemoryImage(_transparentTile);

  // --- Circuit breaker -------------------------------------------------------
  // When a tile host goes unreachable, flutter_map re-request the missing
  // tiles relentlessly (thousands/sec was observed), saturating the connection
  // and janking the whole app — even starving unrelated API calls. The breaker
  // trips after a short burst of failures and then serves a transparent tile
  // instantly (no network) for a cooldown, so the storm can't form. It probes
  // again after the cooldown, so the map recovers on its own once the host is
  // back.
  static int _failCount = 0;
  static DateTime _windowStart = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _blockUntil = DateTime.fromMillisecondsSinceEpoch(0);

  static bool get tilesBlocked => DateTime.now().isBefore(_blockUntil);

  static void noteTileFailure() {
    final now = DateTime.now();
    if (now.difference(_windowStart).inSeconds >= 2) {
      _windowStart = now;
      _failCount = 0;
    }
    _failCount++;
    if (_failCount >= 250) {
      _blockUntil = now.add(const Duration(seconds: 4));
      _failCount = 0;
    }
  }

  /// OpenFreeMap "Positron" — clean light-grey Positron look, labels in the
  /// app's language, free/keyless. Served as VECTOR tiles ([BasemapTileProvider])
  /// — this is the host that's REACHABLE on the user's network (CARTO's raster
  /// CDN is not, so a raster switch left the map blank + stormed). Warmed at
  /// startup so the style is ready before the first map opens.
  static const String _styleUri =
      'https://tiles.openfreemap.org/styles/positron';

  // --- Vector basemap disk cache ---------------------------------------------
  // The vector basemap keeps the downloaded `.pbf` tiles and the pictures drawn
  // from them in an app-owned folder, separate from the raster [_DiskTileStore]
  // above. The offline package (#29) writes its tiles into the same folder.

  static Future<Directory>? _vectorFolder;

  /// Folder of the vector basemap's tiles, created on first use. Source tiles
  /// are named by [vectorTileFileName].
  static Future<Directory> vectorCacheFolder() =>
      _vectorFolder ??= _openVectorFolder().onError((Object e, _) {
        _vectorFolder = null;
        throw e;
      });

  static Future<Directory> _openVectorFolder() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/vector_tiles');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Cap for the vector cache: it holds *both* casual browsing and any
  /// prefetched offline corridors. If it were smaller, a couple of packages
  /// would evict each other and the "heruntergeladen" badge would start lying.
  /// Eviction is LRU by last access, so this is a ceiling, not a reservation.
  static const int _vectorCacheMaxBytes = 100 * 1024 * 1024;

  /// The file name of a source tile, as [TilePart.fileName] reads it back.
  static String vectorTileFileName(int z, int x, int y, String source) =>
      '${z}_${x}_${y}_$source.pbf';

  /// CARTO Positron raster — last-resort fallback ONLY if the vector style
  /// permanently fails. (Not used during loading — see [outdoorLayer].)
  static const String _fallbackTileUrl =
      'https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}.png';

  static Future<BasemapStyle>? _styleFuture;

  /// One provider for all maps until the app language changes: it owns the
  /// worker isolates, and a map that opens again finds its tiles ready.
  static BasemapTileProvider? _basemap;

  @visibleForTesting
  static BasemapTileProvider? get basemap => _basemap;

  /// Start loading the vector style NOW (fire-and-forget) at app startup, so the
  /// first map already has it ready instead of paying the ~1-6 s fetch then.
  static void warmStyle() {
    _loadStyle().then((_) {}).catchError((_) {});
  }

  /// Await the basemap style, persisting it for offline use as a side effect.
  /// False when it can't be obtained at all — the caller must then NOT claim the
  /// map is available offline, since tiles without a style render nothing.
  static Future<bool> ensureStyle() async {
    try {
      await _loadStyle();
      return true;
    } catch (_) {
      // The fetch failed, but an earlier run may have left a usable bundle.
      return BasemapStyleCache.isPersisted;
    }
  }

  static Future<BasemapStyle> _loadStyle() {
    final current = _basemap;
    if (current != null && current.style.language != L10n.code) {
      current.close();
      _basemap = null;
      _styleFuture = null;
    }
    // A FAILED attempt must not be memoised: the first map often opens with no
    // network, and caching that failure for the process lifetime would keep the
    // app on the raster fallback (and refuse to persist a style for offline use)
    // long after the connection came back.
    return _styleFuture ??= _readStyle(L10n.code).then(
      (s) => s,
      onError: (Object e, StackTrace st) {
        _styleFuture = null;
        throw e;
      },
    );
  }

  /// A stored style older than this is fetched again while the map already
  /// draws with it.
  static const _styleRefreshAfter = Duration(days: 1);

  /// Disk first, network second. The four style requests take 1 to 6 seconds
  /// on a phone, and every first map after a start used to wait for them. The
  /// look changes a few times a year, so the stored one is good to draw with;
  /// only the tile addresses in it age, see
  /// [BasemapTileProvider.refreshSources]. The disk copy is also what makes the
  /// basemap work on a train without signal.
  static Future<BasemapStyle> _readStyle(String language) async {
    final sw = Stopwatch()..start();
    Future<BasemapStyle> fetch() => BasemapStyleCache.fetchAndPersist(
      _styleUri,
      _tileHttp,
      language: language,
    ).timeout(const Duration(seconds: 15));

    BasemapStyle style;
    var stale = false;
    try {
      style = await BasemapStyleCache.fromDisk(language: language);
      final age = await BasemapStyleCache.age;
      stale = age == null || age > _styleRefreshAfter;
    } catch (_) {
      style = await fetch();
    }
    AppLog.log(
      'vector basemap style ready in ${sw.elapsedMilliseconds}ms',
      tag: 'map',
    );
    final basemap = _basemap = BasemapTileProvider(
      style: style,
      cacheFolder: vectorCacheFolder,
      client: _tileHttp,
      blocked: () => tilesBlocked,
      onNetworkError: noteTileFailure,
      freshSources: () async => (await fetch()).sources,
    );
    if (stale) unawaited(basemap.refreshSources());
    _cleanUp ??= Timer(const Duration(seconds: 20), _trimVectorCache);
    return style;
  }

  /// Once per start, when the first map has long been drawn.
  static Timer? _cleanUp;

  static Future<void> _trimVectorCache() async {
    try {
      await trimTileFolder(
        (await vectorCacheFolder()).path,
        maxBytes: _vectorCacheMaxBytes,
        maxAge: _validDuration,
      );
    } catch (e) {
      AppLog.log('vector tile cleanup failed ($e)', tag: 'map');
    }
  }

  /// Download vector basemap tiles into the layer's own on-disk cache, so a
  /// route corridor draws offline (#29).
  ///
  /// Returns the file names actually written (relative to [vectorCacheFolder]),
  /// so the caller can attribute the bytes to a package and delete them later,
  /// and whether the [maxBytes] budget cut the corridor short.
  /// Tiles already cached are counted as stored WITHOUT re-downloading, which is
  /// what makes re-running a download cheap.
  ///
  /// Fetches go through the shared connection-capped [_tileHttp], one at a
  /// time: a prefetch is a background courtesy and must never contend with what
  /// the rider is actually looking at.
  static Future<({List<String> files, int bytes, bool capped})>
  prefetchVectorTiles(
    List<TileRef> tiles, {
    int maxBytes = kOfflineMaxTileBytes,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final sources = await BasemapStyleCache.resolvedSources();
    if (sources.isEmpty || tiles.isEmpty) {
      return (files: <String>[], bytes: 0, capped: false);
    }

    final dir = await vectorCacheFolder();
    final files = <String>[];
    var bytes = 0;
    var done = 0;
    var capped = false;

    for (final t in tiles) {
      if (cancelled?.call() ?? false) break;
      // Stop on the byte budget, not just the tile count: tile size varies ~4×
      // across the corridor's zoom band, so a count alone bounds nothing.
      if (bytes >= maxBytes) {
        capped = true;
        break;
      }
      for (final entry in sources.entries) {
        final source = entry.key;
        final spec = entry.value;
        if (t.z < spec.minZoom || t.z > spec.maxZoom) continue;

        final name = vectorTileFileName(t.z, t.x, t.y, source);
        final file = File('${dir.path}/$name');
        try {
          if (await file.exists()) {
            final len = await file.length();
            if (len > 0) {
              files.add(name);
              bytes += len;
              continue;
            }
          }
          final url = spec.urlTemplate
              .replaceAll('{z}', '${t.z}')
              .replaceAll('{x}', '${t.x}')
              .replaceAll('{y}', '${t.y}');
          final res = await _tileHttp
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 15));
          // 204/404 = the planet genuinely has no data for this tile (ocean,
          // outside coverage). That's a legitimately empty tile, not a failure,
          // and there is nothing to store.
          if (res.statusCode == 204 || res.statusCode == 404) continue;
          if (res.statusCode != 200 || res.bodyBytes.isEmpty) continue;
          await writeFileAtomically(file.path, res.bodyBytes);
          files.add(name);
          bytes += res.bodyBytes.length;
        } catch (_) {
          // Skip this tile; the package reports the shortfall honestly rather
          // than failing the whole download for one bad tile.
        }
      }
      onProgress?.call(++done, tiles.length);
    }
    return (files: files, bytes: bytes, capped: capped);
  }

  /// Total bytes currently held by the vector basemap cache (tiles + rendered
  /// images). Shown in Settings so the map cache isn't a black box.
  static Future<int> vectorCacheBytes() async {
    try {
      final dir = await vectorCacheFolder();
      var total = 0;
      await for (final e in dir.list()) {
        if (e is File) total += await e.length();
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// The shared outdoor base layer (every map). Vector Positron once the style
  /// is ready (warmed at startup). While still loading → plain background (NOT
  /// a second tile host, which would double the load / storm if unreachable).
  /// Only if the vector style PERMANENTLY fails do we drop to the CARTO raster.
  static Widget outdoorLayer() {
    if (_basemap?.style.language == L10n.code) return _vectorLayer();
    return FutureBuilder<BasemapStyle>(
      future: _loadStyle(),
      builder: (context, snap) {
        if (snap.hasData) return _vectorLayer();
        if (snap.hasError) return _rasterFallback();
        return const SizedBox.shrink();
      },
    );
  }

  static Widget _vectorLayer() => TileLayer(
    tileProvider: _basemap!,
    tileUpdateTransformer: settledTileUpdates(),
    maxZoom: 20,
    maxNativeZoom: 20,
    evictErrorTileStrategy: EvictErrorTileStrategy.notVisible,
    errorTileCallback: (_, error, _) => AppLog.tileError(error.toString()),
  );

  static TileLayer _rasterFallback() => TileLayer(
    urlTemplate: _fallbackTileUrl,
    subdomains: const ['a', 'b', 'c', 'd'],
    userAgentPackageName: 'de.chuk.besserebahn',
    tileProvider: provider(),
    tileUpdateTransformer: settledTileUpdates(),
    maxZoom: 20,
    evictErrorTileStrategy: EvictErrorTileStrategy.notVisible,
    errorImage: MemoryImage(_transparentTile),
    errorTileCallback: (_, error, _) {
      noteTileFailure();
      AppLog.tileError(error.toString());
    },
  );
}

/// Tile updates for every map layer: each camera move at once, and the last one
/// again when the camera rests.
///
/// flutter_map can throw away tiles it has just loaded: its clean-up runs on a
/// timer and looks at the camera of the last *drawn* frame. If fingers move the
/// map between that frame and the timer, the new tiles count as out of view.
/// The next frame puts empty ones in their place, and nothing loads those until
/// the rider moves the map again. The slower the phone, the more often. The
/// repeated update loads them.
///
/// With [minZoom], moves below it never reach the layer, so it creates no tiles
/// for them.
TileUpdateTransformer settledTileUpdates({double minZoom = 0}) =>
    StreamTransformer.fromBind((moves) {
      Timer? rest;
      StreamSubscription<TileUpdateEvent>? source;
      late final StreamController<TileUpdateEvent> updates;
      updates = StreamController(
        sync: true,
        onListen: () => source = moves.listen((move) {
          if (move.wasTriggeredByTap()) return;
          rest?.cancel();
          if (move.zoom < minZoom) return;
          updates.add(move);
          rest = Timer(
            const Duration(milliseconds: 250),
            () => updates.add(move),
          );
        }, onDone: () => updates.close()),
        onCancel: () {
          rest?.cancel();
          return source?.cancel();
        },
      );
      return updates.stream;
    });

/// Wraps a tile provider with [TileCache]'s circuit breaker: while tripped
/// (a tile host is hammering-unreachable) it serves a transparent tile instantly
/// instead of hitting the network, so a dead host can't saturate the connection.
class _BreakerTileProvider extends TileProvider {
  final TileProvider _inner;
  final bool Function()? _allow;
  _BreakerTileProvider(this._inner, {bool Function()? allow}) : _allow = allow;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    if (TileCache.tilesBlocked) return MemoryImage(_transparentTile);
    if (_allow != null && !_allow()) return TileCache._blank;
    return _inner.getImage(coordinates, options);
  }

  @override
  void dispose() => _inner.dispose();
}

/// A [TileProvider] that serves each tile from the on-disk [_DiskTileStore]
/// when a fresh copy exists, else fetches it over the shared connection-capped
/// client and writes it back (cache-first). Falls back to network-only when
/// [persist] is false (disk store failed to init).
class _CachingTileProvider extends TileProvider {
  _CachingTileProvider({
    required http.Client client,
    required this.persist,
    required this.validDuration,
    Map<String, String>? headers,
  }) : _client = client,
       _headers = headers;

  final http.Client _client;
  final Map<String, String>? _headers;
  final bool persist;
  final Duration validDuration;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return _DiskTileImage(
      url: getTileUrl(coordinates, options),
      headers: _headers,
      client: _client,
      persist: persist,
      validDuration: validDuration,
    );
  }
}

/// [ImageProvider] that resolves one raster tile: fresh disk hit → bytes from
/// disk; otherwise download → decode → (optionally) persist. Keyed purely by
/// URL so flutter's image cache dedupes identical tiles.
@immutable
class _DiskTileImage extends ImageProvider<_DiskTileImage> {
  const _DiskTileImage({
    required this.url,
    required this.headers,
    required this.client,
    required this.persist,
    required this.validDuration,
  });

  final String url;
  final Map<String, String>? headers;
  final http.Client client;
  final bool persist;
  final Duration validDuration;

  @override
  Future<_DiskTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_DiskTileImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _DiskTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadBytes(decode),
      scale: 1.0,
      debugLabel: url,
    );
  }

  /// A request that hangs is given up and sent once more. Without a limit a
  /// stuck connection kept its tile empty for as long as the map was open.
  Future<http.Response> _get() {
    Future<http.Response> send() => client
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 10));
    return send().onError((_, _) => send());
  }

  Future<ui.Codec> _loadBytes(ImageDecoderCallback decode) async {
    // 1) fresh disk hit, read straight into engine memory
    if (persist) {
      final file = await _DiskTileStore.fresh(url, validDuration);
      if (file != null) {
        try {
          return await decode(await ui.ImmutableBuffer.fromFilePath(file.path));
        } catch (_) {
          // Unreadable: fetch it again.
        }
      }
    }
    // 2) network
    try {
      final resp = await _get();
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        final codec = await decode(
          await ui.ImmutableBuffer.fromUint8List(resp.bodyBytes),
        );
        if (persist) unawaited(_DiskTileStore.write(url, resp.bodyBytes));
        return codec;
      }
      throw NetworkImageLoadException(
        statusCode: resp.statusCode,
        uri: Uri.parse(url),
      );
    } catch (_) {
      // 3) serve a stale copy rather than fail, if we have one
      final stale = persist ? _DiskTileStore.any(url) : null;
      if (stale == null) rethrow;
      try {
        return await decode(await ui.ImmutableBuffer.fromFilePath(stale.path));
      } catch (_) {
        /* no stale copy either */
      }
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is _DiskTileImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Pure-Dart filesystem tile store with count-based LRU eviction. One file per
/// tile (name = SHA-1 of the URL); the file mtime is the LRU timestamp, bumped
/// on a cache hit. Nothing here blocks the UI isolate: a screenful of tiles is
/// 30 files, and five synchronous file calls for each of them showed as a
/// dropped frame. Eviction runs in its own isolate, once at startup and every
/// [_trimEvery] writes.
class _DiskTileStore {
  _DiskTileStore._();

  static Directory? _dir;
  static int _maxTiles = 1500;
  static int _writesSinceTrim = 0;
  static const _trimEvery = 256;

  /// A hit moves the LRU timestamp only when it is older than this. One write
  /// per tile per day is enough to tell used tiles from unused ones.
  static const _touchAfter = Duration(days: 1);

  static Future<void> init({required int maxTiles}) async {
    _maxTiles = maxTiles;
    final base = await getApplicationCacheDirectory();
    final dir = Directory('${base.path}/map_tiles');
    await dir.create(recursive: true);
    _dir = dir;
    unawaited(_trim());
  }

  static File? any(String url) {
    final dir = _dir;
    if (dir == null) return null;
    final name = sha1.convert(utf8.encode(url)).toString();
    return File('${dir.path}/$name');
  }

  /// The stored tile when there is one younger than [maxAge], else null.
  static Future<File?> fresh(String url, Duration maxAge) async {
    final file = any(url);
    if (file == null) return null;
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) return null;
      final age = DateTime.now().difference(stat.modified);
      if (age > maxAge) return null;
      if (age > _touchAfter) {
        unawaited(
          file.setLastModified(DateTime.now()).then((_) {}, onError: (_) {}),
        );
      }
      return file;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String url, Uint8List bytes) async {
    final file = any(url);
    if (file == null) return;
    await writeFileAtomically(file.path, bytes);
    if (++_writesSinceTrim >= _trimEvery) {
      _writesSinceTrim = 0;
      unawaited(_trim());
    }
  }

  /// Delete the oldest files (by mtime) until at most [_maxTiles] remain.
  static Future<void> _trim() async {
    final path = _dir?.path;
    if (path == null) return;
    try {
      await trimToNewestFiles(path, _maxTiles);
    } catch (_) {
      /* best-effort housekeeping */
    }
  }
}
