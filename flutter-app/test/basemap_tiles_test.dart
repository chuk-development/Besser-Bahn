import 'dart:io';
import 'dart:typed_data';

import 'package:besser_bahn/core/basemap_style_cache.dart';
import 'package:besser_bahn/core/basemap_tiles.dart';
import 'package:besser_bahn/core/tile_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart';

// Just enough protobuf to write a vector tile by hand.
List<int> _varint(int v) => [for (; v > 0x7f; v >>= 7) (v & 0x7f) | 0x80, v];
List<int> _field(int no, List<int> body) => [
  ..._varint(no << 3 | 2),
  ..._varint(body.length),
  ...body,
];
List<int> _number(int no, int v) => [..._varint(no << 3), ..._varint(v)];
int _zigzag(int v) => v << 1 ^ v >> 63;
List<int> _packed(List<int> v) => v.expand(_varint).toList();

/// One layer "place" with a point feature per entry of [points] (0…4096), each
/// with a name in three languages.
Uint8List _placeTile(List<(int, int)> points) => Uint8List.fromList(
  _field(3, [
    ..._field(1, 'place'.codeUnits),
    for (final (x, y) in points)
      ..._field(2, [
        ..._field(2, _packed([0, 0, 1, 1, 2, 2])),
        ..._number(3, 1),
        ..._field(4, _packed([9, _zigzag(x), _zigzag(y)])),
      ]),
    for (final key in ['name', 'name:zh', 'class']) ..._field(3, key.codeUnits),
    for (final value in ['Kiel', 'X', 'city'])
      ..._field(4, _field(1, value.codeUnits)),
    ..._number(5, 4096),
    ..._number(15, 2),
  ]),
);

final _styleJson = {
  'id': 'test',
  'version': 8,
  'sources': {
    'omt': {'type': 'vector'},
  },
  'layers': [
    {
      'id': 'places',
      'type': 'symbol',
      'source': 'omt',
      'source-layer': 'place',
      'filter': ['==', 'class', 'city'],
      'layout': {'text-field': '{name}', 'text-size': 12},
      'paint': {'text-color': '#000000'},
    },
  ],
};

const omt = BasemapSourceTiles(template: '', minZoom: 1, maxZoom: 14);

void main() {
  final names = BasemapStyleCache.namesUsedByStyle(_styleJson['layers']);
  BasemapTileParser parser() =>
      BasemapTileParser(ThemeReader().read(_styleJson), names);

  test('names from filters and tokens are kept, other languages are not', () {
    expect(names, containsAll(['name', 'class', 'city']));
    expect(names, isNot(contains('name:zh')));
  });

  test('labels are asked for in the app language', () {
    final style = {
      'layers': [
        {
          'layout': {
            'text-field': [
              'coalesce',
              ['get', 'name_en'],
              ['get', 'name'],
            ],
          },
        },
      ],
    };
    Set<String> names(String language) => BasemapStyleCache.namesUsedByStyle(
      BasemapStyleCache.localized(style, language)['layers'],
    );
    expect(names('de'), containsAll(['name_de', 'name']));
    expect(names('de'), isNot(contains('name_en')));
    expect(names('en'), contains('name_en'));
  });

  test('four map tiles share the source tile one level up', () {
    final part = TilePart.of(7, 67, 41, 'omt', omt);
    expect((part.z, part.x, part.y), (6, 33, 20));
    expect((part.parts, part.column, part.row), (2, 1, 1));
    // A file of the map tile's own level still serves, for offline packages.
    expect(
      part.exact!.fileName,
      TileCache.vectorTileFileName(7, 67, 41, 'omt'),
    );
    expect(TilePart.of(1, 1, 0, 'omt', omt).parts, 1, reason: 'first level');
  });

  test('a tile above the last source zoom is a part of its ancestor', () {
    final part = TilePart.of(17, 69173, 42357, 'omt', omt);
    expect((part.z, part.x, part.y), (14, 69173 >> 3, 42357 >> 3));
    expect((part.parts, part.column, part.row), (8, 69173 % 8, 42357 % 8));
    expect(part.exact, isNull);
    // The offline package writes files under this name.
    expect(
      part.fileName,
      TileCache.vectorTileFileName(14, 69173 >> 3, 42357 >> 3, 'omt'),
    );
  });

  test('only what the style reads survives parsing', () {
    final part = TilePart.of(7, 67, 41, 'omt', omt);
    final answer = parser().prepareParts(
      7,
      '/nowhere',
      [part],
      {
        part.fileName: _placeTile([(3000, 3000)]),
      },
    );
    final feature = answer.tileset!.tiles['omt']!.layers.single.features.single;
    expect(feature.properties, {'name': 'Kiel', 'class': 'city'});
  });

  test('a cut-out has its own features only, moved to its own corner', () {
    // z15 in a z14 tile: four parts of 2048 units each.
    final part = TilePart.of(15, 1, 0, 'omt', omt);
    expect((part.parts, part.column, part.row), (2, 1, 0));
    final answer = parser().prepareParts(
      15,
      '/nowhere',
      [part],
      {
        part.fileName: _placeTile([(1000, 1000), (3072, 1024)]),
      },
    );
    final features = answer.tileset!.tiles['omt']!.layers.single.features;
    // (3072 - 2048) * 2, 1024 * 2: the middle of the new tile.
    expect(features.single.points.single, const Offset(2048, 2048));
  });

  test('a tile that is not on disk is asked for, an empty one is fine', () {
    final part = TilePart.of(7, 67, 41, 'omt', omt);
    final p = parser();
    expect(p.prepareParts(7, '/nowhere', [part], {}).missing, [part]);
    final empty = p.prepareParts(
      7,
      '/nowhere',
      [part],
      {part.fileName: Uint8List(0)},
    );
    expect(empty.missing, isEmpty);
    expect(empty.tileset!.tiles['omt']!.layers, isEmpty);
  });

  test('an offline tile of the own level is used without a download', () {
    final dir = Directory.systemTemp.createTempSync('tiles');
    addTearDown(() => dir.deleteSync(recursive: true));
    final part = TilePart.of(9, 269, 171, 'omt', omt);
    File(
      '${dir.path}/${part.exact!.fileName}',
    ).writeAsBytesSync(_placeTile([(100, 100)]));
    final answer = parser().prepareParts(9, dir.path, [part], {});
    expect(answer.missing, isEmpty);
    final feature = answer.tileset!.tiles['omt']!.layers.single.features.single;
    expect(feature.points.single, const Offset(100, 100));
  });

  test('cleaning keeps the newest files', () async {
    final dir = Directory.systemTemp.createTempSync('tiles');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (var i = 0; i < 5; i++) {
      File('${dir.path}/$i')
        ..writeAsBytesSync(List.filled(10, i))
        ..setLastModifiedSync(DateTime(2026, 12, 1 + i));
    }
    List<String> left() =>
        [for (final f in dir.listSync()) f.path.split('/').last]..sort();
    await trimToNewestFiles(dir.path, 3);
    expect(left(), ['2', '3', '4']);

    File('${dir.path}/2').setLastModifiedSync(DateTime(2020));
    await trimTileFolder(
      dir.path,
      maxBytes: 10,
      maxAge: DateTime.now().difference(DateTime(2025)),
    );
    expect(left(), hasLength(1));
    expect(left(), isNot(contains('2')));
  });
}
