import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart'
    show SpriteIndex, SpriteIndexReader, Theme, ThemeReader;

import 'app_log.dart';

/// On-disk copy of the vector basemap's *style bundle*: the style JSON, the
/// source TileJSON, the sprite JSON and the sprite atlas PNG.
///
/// Without it the basemap needs four HTTP requests before it can draw the first
/// tile, and stays blank on a train with no signal **even though every tile it
/// needs is on disk** (#29). The bodies are stored verbatim and the
/// [BasemapStyle] is built from them, from the network or from disk.
///
/// Only **vector** sources are wired up. That is all the Positron style's
/// layers reference (verified: all 54 layers use `openmaptiles`; the style also
/// declares an `ne2_shaded` raster source that no layer uses).
class BasemapStyleCache {
  BasemapStyleCache._();

  /// Bump when the persisted layout changes; a mismatch is a miss, not a
  /// migration (same rule as the rest of the app's disk caches).
  static const _diskVersion = 1;

  static const _bundleFile = 'style_bundle.json';
  static const _spriteFile = 'sprite.png';

  static Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/basemap_style');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Read the style from the network and persist it for later offline use.
  /// Throws on any network failure — the caller falls back to [fromDisk].
  static Future<BasemapStyle> fetchAndPersist(
    String styleUri,
    http.Client client, {
    required String language,
  }) async {
    final bundle = await _fetchBundle(styleUri, client);
    // Persist first; a style we can't rebuild offline is only half the point.
    await _persist(bundle);
    return _build(bundle, language);
  }

  /// Rebuild the style from the last persisted bundle. Throws when nothing
  /// usable is on disk.
  static Future<BasemapStyle> fromDisk({required String language}) async {
    final bundle = await _readDisk();
    if (bundle == null) {
      throw StateError('no persisted basemap style');
    }
    AppLog.log('basemap style rebuilt from disk cache', tag: 'map');
    return _build(bundle, language);
  }

  /// How old the stored bundle is; null when there is none.
  static Future<Duration?> get age async {
    try {
      final file = File('${(await _dir()).path}/$_bundleFile');
      return DateTime.now().difference(await file.lastModified());
    } catch (_) {
      return null;
    }
  }

  /// Whether a rebuildable bundle is on disk — drives the offline package's
  /// tile part (tiles without a style are unusable, so we report them together).
  static Future<bool> get isPersisted async => (await _readDisk()) != null;

  /// The `{z}/{x}/{y}` URL template + zoom bounds per vector source, from the
  /// persisted TileJSON. The offline prefetcher builds tile URLs from this
  /// and fetches through the app's shared connection-capped client.
  ///
  /// Empty when no bundle is cached yet — the caller must then treat tiles as
  /// unavailable rather than guessing a template.
  static Future<Map<String, BasemapSource>> resolvedSources() async {
    final bundle = await _readDisk();
    if (bundle == null) return const {};
    return {
      for (final e in bundle.sources.entries)
        e.key: (
          urlTemplate: e.value.urlTemplate,
          minZoom: e.value.minZoom,
          maxZoom: e.value.maxZoom,
        ),
    };
  }

  static Future<int> diskBytes() async {
    try {
      final dir = await _dir();
      if (!await dir.exists()) return 0;
      var total = 0;
      await for (final e in dir.list()) {
        if (e is File) total += await e.length();
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  // --- fetching -------------------------------------------------------------

  static Future<_Bundle> _fetchBundle(
    String styleUri,
    http.Client client,
  ) async {
    final styleJson = await _getJson(client, styleUri);

    final sources = <String, _SourceSpec>{};
    final rawSources = styleJson['sources'];
    if (rawSources is! Map) {
      throw StateError('basemap style has no sources');
    }
    for (final entry in rawSources.entries) {
      final value = entry.value;
      if (value is! Map) continue;
      if (value['type'] != 'vector') continue; // see class doc
      final spec = await _resolveSource(client, styleUri, value);
      if (spec != null) sources[entry.key.toString()] = spec;
    }
    if (sources.isEmpty) {
      throw StateError('basemap style has no vector sources');
    }

    // Sprites are optional — a style without icons still renders.
    Map<String, dynamic>? spriteJson;
    Uint8List? spriteImage;
    final spriteBase = styleJson['sprite'];
    if (spriteBase is String && spriteBase.trim().isNotEmpty) {
      try {
        spriteJson = await _getJson(client, '$spriteBase.json');
        spriteImage = await _getBytes(client, '$spriteBase.png');
      } catch (e) {
        AppLog.log(
          'basemap sprites unavailable ($e) — style without icons',
          tag: 'map',
        );
        spriteJson = null;
        spriteImage = null;
      }
    }

    return _Bundle(
      styleJson: styleJson,
      sources: sources,
      spriteJson: spriteJson,
      spriteImage: spriteImage,
    );
  }

  /// A source either points at a TileJSON (`url`) that carries the real tile
  /// template, or inlines `tiles` directly. Both shapes appear in the wild.
  static Future<_SourceSpec?> _resolveSource(
    http.Client client,
    String styleUri,
    Map<dynamic, dynamic> source,
  ) async {
    Map<String, dynamic> spec;
    final url = source['url'];
    if (url is String && url.isNotEmpty) {
      spec = await _getJson(client, url);
    } else {
      spec = source.cast<String, dynamic>();
    }
    final tiles = spec['tiles'];
    if (tiles is! List || tiles.isEmpty) return null;
    final template = tiles.first;
    if (template is! String || template.isEmpty) return null;
    return _SourceSpec(
      urlTemplate: template,
      minZoom: (spec['minzoom'] as num?)?.toInt() ?? 0,
      maxZoom: (spec['maxzoom'] as num?)?.toInt() ?? 14,
    );
  }

  static Future<Map<String, dynamic>> _getJson(
    http.Client client,
    String url,
  ) async {
    final res = await client
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw StateError('style fetch $url → HTTP ${res.statusCode}');
    }
    final decoded = json.decode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw StateError('style fetch $url → not a JSON object');
    }
    return decoded;
  }

  static Future<Uint8List> _getBytes(http.Client client, String url) async {
    final res = await client
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw StateError('style fetch $url → HTTP ${res.statusCode}');
    }
    return res.bodyBytes;
  }

  // --- disk -----------------------------------------------------------------

  static Future<void> _persist(_Bundle bundle) async {
    try {
      final dir = await _dir();
      await File('${dir.path}/$_bundleFile').writeAsString(
        json.encode({
          'v': _diskVersion,
          'style': bundle.styleJson,
          'sources': {
            for (final e in bundle.sources.entries) e.key: e.value.toJson(),
          },
          if (bundle.spriteJson != null) 'sprite': bundle.spriteJson,
        }),
      );
      final img = bundle.spriteImage;
      if (img != null) {
        await File('${dir.path}/$_spriteFile').writeAsBytes(img);
      }
    } catch (e) {
      // Best-effort: failing to persist must never break the online map.
      AppLog.log('basemap style persist failed ($e)', tag: 'map');
    }
  }

  static Future<_Bundle?> _readDisk() async {
    try {
      final dir = await _dir();
      final f = File('${dir.path}/$_bundleFile');
      if (!await f.exists()) return null;
      final decoded = json.decode(await f.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      if ((decoded['v'] as num?)?.toInt() != _diskVersion) return null;
      final styleJson = decoded['style'];
      if (styleJson is! Map<String, dynamic>) return null;

      final sources = <String, _SourceSpec>{};
      final rawSources = decoded['sources'];
      if (rawSources is Map) {
        for (final e in rawSources.entries) {
          final v = e.value;
          if (v is Map<String, dynamic>) {
            final spec = _SourceSpec.fromJson(v);
            if (spec != null) sources[e.key.toString()] = spec;
          }
        }
      }
      if (sources.isEmpty) return null;

      Uint8List? spriteImage;
      final spriteFile = File('${dir.path}/$_spriteFile');
      if (await spriteFile.exists()) {
        spriteImage = await spriteFile.readAsBytes();
      }

      return _Bundle(
        styleJson: styleJson,
        sources: sources,
        spriteJson: decoded['sprite'] as Map<String, dynamic>?,
        spriteImage: spriteImage,
      );
    } catch (_) {
      return null;
    }
  }

  // --- building -------------------------------------------------------------

  static BasemapStyle _build(_Bundle bundle, String language) {
    final styleJson = localized(bundle.styleJson, language);
    final spriteJson = bundle.spriteJson;
    final spriteImage = bundle.spriteImage;
    final hasSprites = spriteJson != null && spriteImage != null;
    return BasemapStyle(
      theme: ThemeReader().read(styleJson),
      language: language,
      sources: {
        for (final e in bundle.sources.entries)
          e.key: BasemapSourceTiles(
            template: e.value.urlTemplate,
            minZoom: e.value.minZoom,
            maxZoom: e.value.maxZoom,
          ),
      },
      sprites: hasSprites ? SpriteIndexReader().read(spriteJson) : null,
      spriteImage: hasSprites ? spriteImage : null,
      usedNames: namesUsedByStyle(styleJson['layers']),
    );
  }

  /// The style with its labels in [language].
  ///
  /// Positron labels a place with `name_en` and falls back to its local name,
  /// so a German rider read "Munich" and "Lower Saxony". The tiles carry the
  /// same field for every language.
  @visibleForTesting
  static Map<String, dynamic> localized(
    Map<String, dynamic> styleJson,
    String language,
  ) {
    Object? visit(Object? node) => switch (node) {
      'name_en' => 'name_$language',
      final List<dynamic> list => [for (final e in list) visit(e)],
      final Map<dynamic, dynamic> map => {
        for (final e in map.entries) e.key as String: visit(e.value),
      },
      _ => node,
    };
    return {...styleJson, 'layers': visit(styleJson['layers'])};
  }

  /// Every string in the style's layers, plus the names inside `{…}` tokens.
  ///
  /// A superset of the feature properties the style reads. A tile carries each
  /// place name in dozens of languages; with this set the parser can skip what
  /// the style never asks for without having to understand its expressions.
  @visibleForTesting
  static Set<String> namesUsedByStyle(Object? layers) {
    final token = RegExp(r'\{([^{}]+)\}');
    final names = <String>{};
    void visit(Object? node) {
      switch (node) {
        case final String text:
          names.add(text);
          names.addAll(token.allMatches(text).map((m) => m.group(1)!));
        case final List<dynamic> list:
          list.forEach(visit);
        case final Map<dynamic, dynamic> map:
          map.values.forEach(visit);
      }
    }

    visit(layers);
    return names;
  }
}

/// The basemap style, ready to draw with.
class BasemapStyle {
  final Theme theme;

  /// Language of the labels.
  final String language;

  /// The vector sources the theme's layers read, by source id.
  final Map<String, BasemapSourceTiles> sources;
  final SpriteIndex? sprites;
  final Uint8List? spriteImage;

  /// Feature properties the style may read, see
  /// [BasemapStyleCache.namesUsedByStyle].
  final Set<String> usedNames;

  /// Names the rendered tiles. A new style version or language gets new names,
  /// so an old picture is never shown for it.
  final String cacheKey;

  final _themeByZoom = <int, Theme>{};

  BasemapStyle({
    required this.theme,
    required this.language,
    required Map<String, BasemapSourceTiles> sources,
    required this.sprites,
    required this.spriteImage,
    required this.usedNames,
  }) : sources = {
         for (final e in sources.entries)
           if (theme.tileSources.contains(e.key)) e.key: e.value,
       },
       cacheKey = '${theme.id}-v${theme.version}-$language'.replaceAll(
         RegExp('[^a-zA-Z0-9.-]'),
         '-',
       );

  /// The theme with only the layers visible at [zoom].
  Theme themeAt(int zoom) =>
      _themeByZoom[zoom] ??= theme.atZoom(zoom.toDouble());
}

/// Where a vector source's tiles are.
class BasemapSourceTiles {
  final String template;
  final int minZoom;
  final int maxZoom;
  const BasemapSourceTiles({
    required this.template,
    required this.minZoom,
    required this.maxZoom,
  });

  Uri url(int z, int x, int y) => Uri.parse(
    template
        .replaceAll('{z}', '$z')
        .replaceAll('{x}', '$x')
        .replaceAll('{y}', '$y'),
  );
}

/// A vector source's tile template + zoom bounds, as resolved from its TileJSON.
class _SourceSpec {
  final String urlTemplate;
  final int minZoom;
  final int maxZoom;

  const _SourceSpec({
    required this.urlTemplate,
    required this.minZoom,
    required this.maxZoom,
  });

  Map<String, dynamic> toJson() => {
    'urlTemplate': urlTemplate,
    'minZoom': minZoom,
    'maxZoom': maxZoom,
  };

  static _SourceSpec? fromJson(Map<String, dynamic> json) {
    final t = json['urlTemplate'] as String?;
    if (t == null || t.isEmpty) return null;
    return _SourceSpec(
      urlTemplate: t,
      minZoom: (json['minZoom'] as num?)?.toInt() ?? 0,
      maxZoom: (json['maxZoom'] as num?)?.toInt() ?? 14,
    );
  }
}

/// Everything needed to rebuild a [Style] without touching the network.
class _Bundle {
  final Map<String, dynamic> styleJson;
  final Map<String, _SourceSpec> sources;
  final Map<String, dynamic>? spriteJson;
  final Uint8List? spriteImage;

  const _Bundle({
    required this.styleJson,
    required this.sources,
    this.spriteJson,
    this.spriteImage,
  });
}

/// Public view of a source's tile template, for the offline prefetcher.
typedef BasemapSource = ({String urlTemplate, int minZoom, int maxZoom});
