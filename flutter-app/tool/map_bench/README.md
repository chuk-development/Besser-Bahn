# map_bench

Two tools. **`../map_scenario.dart`** is the one to start with: an app that opens
the route map and a station map, drives them with synthetic touches and logs one
`MAPBENCH {json}` line per phase. Same moves every time, no DB request, no
gestures by hand. `map_bench` (below) looks into any running profile build.

```sh
flutter build apk --profile --target-platform android-x64 -t tool/map_scenario.dart
adb install -r build/app/outputs/flutter-apk/app-profile.apk
adb shell am start -n dev.chuk.betterbahn/.MainActivity
adb logcat -s flutter:I | grep -E 'MAPBENCH|MAPSTATE'
```

The first run after an install has a cold tile cache, the second a warm one.
`tilesReadyMs: -1` means that tiles were still missing after 12 s; `MAPSTATE`
then names them. `started=null` there means flutter_map never asked for the tile.

### Results 2026-12-23 (pve emulator, software GPU, warm cache)

Whole ICE run Hamburg–München, 8000 track points. "Before" is 2.10.0 plus the
freeze fix of #137; 2.10.0 itself hung for more than two minutes on opening.
UI time is the sum over the phase. Raster times are left out: the emulator
draws in software. One run each on a busy host, so read them as a magnitude.

| | before | now |
|---|---|---|
| UI time, 10 drags | 1560 ms | 222 ms |
| UI time, 10 pinches + 4 drags | 1179 ms | 355 ms |
| frames in 5 s without touching | 90 | 0 |
| longest block while dragging | 85 ms | 47 ms |


Frame and memory benchmark for the app's maps. It connects to a running
**profile** build over the Dart VM service, records for N seconds while the map
is driven (by hand or by `agent-device` gestures), and prints frame times
(UI `Animator::BeginFrame`, raster `GPURasterizer::Draw`), the Dart heap and
the process RSS. RSS is what Android kills an app for.

```sh
# 1. profile build on the emulator (x86_64)
flutter build apk --profile --target-platform android-x64
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-profile.apk
# 2. start with an endless timeline buffer, else the ring buffer drops frames
adb -s emulator-5554 shell am start -n dev.chuk.betterbahn/.MainActivity \
    --ez endless-trace-buffer true
# 3. VM service URI from logcat ("Dart VM service is listening on …"), forward it
adb -s emulator-5554 forward tcp:PORT tcp:PORT
# 4. record while you open and move the map
dart run bin/map_bench.dart --ws ws://127.0.0.1:PORT/TOKEN=/ws --seconds 40 \
    --label mymap [--dart --top]
```

`--dart --top` adds the Dart timeline stream and prints the 30 most expensive
event names (that is how the indoor-tile flood showed up: ~1800
`DecompressTexture`).

## Pitfalls

- The emulator must render on the host GPU: start it with `-gpu host`.
  The default (`-gpu auto`) can fall back to SwiftShader (CPU); raster times are
  then 10× too high and meaningless.
- Raster p50/p90 of ~8/17 ms on the emulator is the vsync wait, not map cost
  (same with the basemap removed). Compare p99, frame counts and RSS.
- A request to `/mob` without `X-Correlation-ID` gets a bare 405 from the edge.

## Results 2026-11-13 (perf_x64, RTX 3060 via `-gpu host`)

ICE 775 live route map (open, 20 gestures, then Back):

| | before | after fix |
|---|---|---|
| RSS peak on the map | 1365 MB | 438 MB |
| Dart heap peak | 349 MB | 102 MB |
| GC in 40 s | 11.2 s | 2.5 s |
| UI build p90 | 102 ms | 1.9 ms |
| RSS 25 s after Back | 1661 MB, growing | 409 MB, flat |

Cause: the bahnhof.de indoor floor plan layer (`minNativeZoom: 14`) was on the
route map at all times. flutter_map serves a low zoom by loading the native
z14 tiles for the whole viewport; on the first frame (default zoom 17) the
layer mounted, then the camera fit to the whole run (zoom ~7) and it queued
~1800 z14 tiles. Fix: `_IndoorLayer` in `lib/widgets/app_map.dart`.

Basemap variants on the Kiel Hbf station map (all raster p50 ≈ 8 ms = vsync):

| variant | raster p99 | RSS peak |
|---|---|---|
| raster, concurrency 4 (kept) | 46–48 ms | 348–363 MB |
| vector mode | 42–92 ms, 2–3× more slow frames | 381 MB |
| raster, `TileOffset.mapbox` | 41–46 ms | 359–374 MB |
| raster, concurrency 2 | 33–44 ms | 340–346 MB |
| no basemap at all | 29–30 ms | 327 MB |
