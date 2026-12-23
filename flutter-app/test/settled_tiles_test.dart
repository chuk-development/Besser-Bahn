import 'dart:ui' as ui;

import 'package:besser_bahn/core/tile_cache.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Tiles that are ready at once, as from the image cache.
class _Ready extends TileProvider {
  _Ready(this.image);
  final ui.Image image;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _ReadyImage(image, coordinates);
}

class _ReadyImage extends ImageProvider<_ReadyImage> {
  const _ReadyImage(this.image, this.at);
  final ui.Image image;
  final TileCoordinates at;

  @override
  Future<_ReadyImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_ReadyImage key, ImageDecoderCallback d) =>
      OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: image.clone())),
      );
}

int _empty(WidgetTester tester) => tester
    .widgetList<RawImage>(find.byType(RawImage))
    .where((i) => i.image == null)
    .length;

/// Zooms out one level, and once more in the moment before flutter_map's
/// clean-up timer fires, without a frame in between.
Future<void> _zoomOutAroundCleanUp(
  WidgetTester tester,
  TileUpdateTransformer? updates,
) async {
  final image = (await tester.runAsync(
    () => createTestImage(width: 1, height: 1),
  ))!;
  final controller = MapController();
  const center = LatLng(51, 10);
  await tester.pumpWidget(
    MaterialApp(
      home: FlutterMap(
        mapController: controller,
        options: const MapOptions(initialCenter: center, initialZoom: 9),
        children: [
          TileLayer(
            tileProvider: _Ready(image),
            tileUpdateTransformer: updates,
          ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
  controller.move(center, 8);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  controller.move(center, 7);
  await tester.binding.delayed(const Duration(milliseconds: 200));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('flutter_map alone leaves empty tiles: still needed', (t) async {
    await _zoomOutAroundCleanUp(t, null);
    expect(_empty(t), greaterThan(0));
  });

  testWidgets('no tile stays empty once the map rests', (t) async {
    await _zoomOutAroundCleanUp(t, settledTileUpdates());
    expect(find.byType(RawImage), findsWidgets);
    expect(_empty(t), 0);
  });
}
