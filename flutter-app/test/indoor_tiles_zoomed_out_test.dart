import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:besser_bahn/core/tile_cache.dart';

final _pixel = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
  ),
);

class _CountingProvider extends TileProvider {
  int tiles = 0;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    tiles++;
    return _pixel;
  }
}

/// Opens at the default zoom 17, then jumps to an overview, like the route map
/// does with its camera fit. Returns how many tiles the jump created.
Future<int> _tilesCreatedByZoomingOut(
  WidgetTester tester,
  TileUpdateTransformer? updates,
) async {
  final provider = _CountingProvider();
  final controller = MapController();
  await tester.pumpWidget(
    MaterialApp(
      home: FlutterMap(
        mapController: controller,
        options: const MapOptions(
          initialCenter: LatLng(52.5, 11.5),
          initialZoom: 17,
        ),
        children: [
          Builder(
            builder: (context) => MapCamera.of(context).zoom < 14
                ? const SizedBox.shrink()
                : TileLayer(
                    urlTemplate: 'https://example.invalid/{z}/{x}/{y}',
                    minNativeZoom: 14,
                    maxNativeZoom: 18,
                    tileProvider: provider,
                    tileUpdateTransformer: updates,
                  ),
          ),
        ],
      ),
    ),
  );
  await tester.pump();
  final before = provider.tiles;
  controller.move(const LatLng(52.5, 11.5), 10);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return provider.tiles - before;
}

void main() {
  testWidgets('zooming out to a whole route creates no indoor tiles', (
    tester,
  ) async {
    expect(
      await _tilesCreatedByZoomingOut(tester, settledTileUpdates(minZoom: 14)),
      0,
    );
  });

  testWidgets('flutter_map alone floods: the guard is still needed', (
    tester,
  ) async {
    expect(await _tilesCreatedByZoomingOut(tester, null), greaterThan(1000));
  });
}
