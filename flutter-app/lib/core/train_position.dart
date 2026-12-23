import 'package:latlong2/latlong.dart';

import '../models/trip.dart';
import 'train_geometry.dart';

/// Where a train is on its route at a given moment.
///
/// Every stop is placed on the route once. A position is then a subtraction and
/// a division, however long the route is. The route map used to search the
/// whole track (about 8000 points for a long ICE run) twice for this, 60 times
/// a second, and still only moved the train once per second.
class TrainPositions {
  final List<_StopOnRoute> _stops;

  TrainPositions._(this._stops);

  /// [stops] are the stopovers the [path] covers, in travel order. [firstIndex]
  /// is the index of the first one in the whole run.
  factory TrainPositions(
    RoutePath path,
    List<Stopover> stops, {
    int firstIndex = 0,
  }) {
    final placed = <_StopOnRoute>[];
    var arc = 0.0;
    for (var i = 0; i < stops.length; i++) {
      final s = stops[i];
      if (!s.stop.hasLocation || s.cancelled) continue;
      // Never behind the previous stop: a route can pass the same place twice.
      arc = path.locate(LatLng(s.stop.latitude!, s.stop.longitude!), from: arc);
      placed.add((
        index: firstIndex + i,
        arc: arc,
        arrival: s.arrival ?? s.departure,
        departure: s.departure ?? s.arrival,
      ));
    }
    return TrainPositions._(placed);
  }

  /// The train at [now], or null while it is not on this part of its run.
  TrainPosition? at(DateTime now) {
    for (var i = 0; i < _stops.length; i++) {
      final here = _stops[i];
      final arrival = here.arrival, departure = here.departure;
      if (arrival == null || departure == null) continue;
      if (now.isBefore(arrival)) return null;
      if (now.isBefore(departure)) {
        return TrainPosition(
          arc: here.arc,
          metersPerSecond: 0,
          standingAt: here.index,
          changesAt: departure,
        );
      }
      final next = i + 1 < _stops.length ? _stops[i + 1] : null;
      final reached = next?.arrival;
      if (next == null || reached == null || !now.isBefore(reached)) continue;
      final total = reached.difference(departure).inMilliseconds;
      final length = next.arc - here.arc;
      final done = now.difference(departure).inMilliseconds / total;
      return TrainPosition(
        arc: here.arc + length * done,
        metersPerSecond: length * 1000 / total,
        changesAt: reached,
      );
    }
    return null;
  }

  /// When the train enters this part of its run, if that is still ahead.
  DateTime? startsAfter(DateTime now) {
    for (final s in _stops) {
      final arrival = s.arrival;
      if (arrival != null && arrival.isAfter(now)) return arrival;
    }
    return null;
  }
}

typedef _StopOnRoute = ({
  int index,
  double arc,
  DateTime? arrival,
  DateTime? departure,
});

class TrainPosition {
  /// Metres from the start of the route.
  final double arc;
  final double metersPerSecond;

  /// Index of the stop the train stands at, null while it runs.
  final int? standingAt;

  /// When it departs or arrives next.
  final DateTime changesAt;

  const TrainPosition({
    required this.arc,
    required this.metersPerSecond,
    required this.changesAt,
    this.standingAt,
  });

  /// How long until the train has moved [meters], at most until it starts or
  /// stops, and never outside [min] and [max].
  Duration untilMoved(
    double meters, {
    required DateTime now,
    Duration min = const Duration(milliseconds: 16),
    Duration max = const Duration(seconds: 15),
  }) {
    var wait = changesAt.difference(now);
    if (metersPerSecond > 0) {
      final ms = meters / metersPerSecond * 1000;
      if (ms < wait.inMilliseconds) wait = Duration(milliseconds: ms.floor());
    }
    if (wait < min) return min;
    return wait > max ? max : wait;
  }
}
