import 'package:besser_bahn/core/train_geometry.dart';
import 'package:besser_bahn/core/train_position.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/models/trip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

DateTime _at(int h, int m, [int s = 0]) => DateTime(2026, 12, 23, h, m, s);

Stopover _stop(
  String name,
  double lng, {
  DateTime? arr,
  DateTime? dep,
  bool cancelled = false,
}) => Stopover(
  stop: Station(id: name, name: name, latitude: 52, longitude: lng),
  arrival: arr,
  departure: dep,
  cancelled: cancelled,
);

void main() {
  final path = RoutePath.build([
    for (var i = 0; i <= 200; i++) LatLng(52, 10 + i / 100),
  ])!;
  final stops = [
    _stop('A', 10, dep: _at(10, 0)),
    _stop('B', 11, arr: _at(11, 0), dep: _at(11, 5)),
    _stop('C', 12, arr: _at(12, 5)),
  ];
  final positions = TrainPositions(path, stops, firstIndex: 3);

  test('runs along the track by time, not only once a second', () {
    final half = positions.at(_at(10, 30))!;
    expect(half.arc, closeTo(path.length / 4, 1));
    expect(half.standingAt, isNull);
    final later = positions.at(
      _at(10, 30).add(const Duration(milliseconds: 100)),
    )!;
    expect(later.arc - half.arc, closeTo(half.metersPerSecond / 10, 0.01));
  });

  test('stands at a stop and names it by its index in the whole run', () {
    final train = positions.at(_at(11, 2))!;
    expect(train.standingAt, 4);
    expect(train.arc, closeTo(path.length / 2, 1));
    expect(train.metersPerSecond, 0);
  });

  test('is nowhere before departure and after arrival', () {
    expect(positions.at(_at(9, 59)), isNull);
    expect(positions.startsAfter(_at(9, 59)), _at(10, 0));
    expect(positions.at(_at(12, 6)), isNull);
    expect(positions.startsAfter(_at(12, 6)), isNull);
  });

  test('runs through a cancelled stop', () {
    final train = TrainPositions(path, [
      stops[0],
      _stop('B', 11, arr: _at(11, 0), dep: _at(11, 5), cancelled: true),
      stops[2],
    ]).at(_at(11, 2))!;
    expect(train.standingAt, isNull);
  });

  test('a route that comes back finds the later pass', () {
    // Out to 11° and back: the last stop is where the route began.
    final loop = RoutePath.build([
      for (var i = 0; i <= 100; i++) LatLng(52, 10 + i / 100),
      for (var i = 99; i >= 0; i--) LatLng(52, 10 + i / 100),
    ])!;
    final train = TrainPositions(loop, [
      _stop('A', 10, dep: _at(10, 0)),
      _stop('B', 11, arr: _at(11, 0), dep: _at(11, 0)),
      _stop('A2', 10, arr: _at(12, 0)),
    ]).at(_at(11, 30))!;
    expect(train.arc, closeTo(loop.length * 0.75, 1));
  });

  test('waits longer for the next draw the further the map is out', () {
    final now = _at(10, 30);
    final train = positions.at(now)!; // about 19 m/s
    expect(
      train.untilMoved(0.2, now: now),
      lessThan(const Duration(milliseconds: 20)),
    );
    expect(
      train.untilMoved(100, now: now),
      greaterThan(const Duration(seconds: 4)),
    );
    expect(train.untilMoved(1e6, now: now), const Duration(seconds: 15));
    // Never past the arrival, where it stops.
    final arriving = _at(10, 59, 58);
    expect(
      positions.at(arriving)!.untilMoved(1000, now: arriving),
      const Duration(seconds: 2),
    );
  });
}
