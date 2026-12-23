import 'package:besser_bahn/widgets/app_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// The first frame of a map with a camera fit used to show zoom 17 in the
/// middle of Germany and requested its tiles, before it jumped to the route.
void main() {
  testWidgets('a map with a fit starts there, in the very first frame', (
    tester,
  ) async {
    const hamburg = LatLng(53.5528, 10.0067), munich = LatLng(48.1403, 11.56);
    final seen = <MapCamera>[];
    await tester.pumpWidget(
      MaterialApp(
        home: AppMap(
          minZoom: 5,
          initialCameraFit: CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(const [hamburg, munich]),
            padding: const EdgeInsets.all(40),
          ),
          children: [
            Builder(
              builder: (context) {
                seen.add(MapCamera.of(context));
                return const SizedBox.shrink();
              },
            ),
          ],
        ),
      ),
    );
    // flutter_map builds once before its size is known to the camera.
    for (final camera in seen) {
      expect(camera.zoom, lessThan(8));
      expect(camera.center.latitude, closeTo(50.9, 0.3));
    }
    final camera = seen.last;
    expect(camera.visibleBounds.contains(hamburg), isTrue);
    expect(camera.visibleBounds.contains(munich), isTrue);

    await tester.pump(const Duration(seconds: 1));
    expect(seen.last.zoom, camera.zoom, reason: 'no jump afterwards');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
