import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trip_widget/trip_widget.dart';

import '../core/app_log.dart';
import '../services/trip_widget_snapshot.dart';
import 'library_provider.dart';
import 'live_trip_provider.dart';

/// Keeps the home-screen widget (#65) fed.
///
/// Writes a fresh snapshot whenever the saved trips change or the live tracker
/// polls — in the foreground, and in the background while the GPS companion's
/// foreground service keeps this isolate alive. Between two snapshots the
/// widget counts down on its own from the absolute times in it.
class TripWidgetSync extends Notifier<void> {
  String? _lastContent;

  @override
  void build() {
    ref.listen(libraryProvider, (_, _) => _publish());
    ref.listen(liveTripTrackerProvider, (_, _) => _publish());
    Future.microtask(_publish);
  }

  void _publish() {
    final library = ref.read(libraryProvider);
    // Before the library has loaded, an empty list means "not yet", not "no
    // trips" — keep the widget's last snapshot instead of blanking it.
    if (!library.loaded) return;
    final live = ref.read(liveTripTrackerProvider);
    final snapshot = TripWidgetSnapshot.build(
      journeys: library.journeys,
      now: DateTime.now(),
      activeKey: live.activeKey,
      liveTrips: live.trips,
    );
    // Same content as last time: skip the write. "updated" alone changing
    // is not worth a redraw outside a poll.
    final content = jsonEncode({...snapshot, 'updated': null});
    if (content == _lastContent && live.trips.isEmpty) return;
    _lastContent = content;
    unawaited(
      TripWidget.publish(snapshot).catchError((Object e) {
        AppLog.log('trip widget publish failed ($e)', tag: 'live');
      }),
    );
  }
}

final tripWidgetSyncProvider = NotifierProvider<TripWidgetSync, void>(
  TripWidgetSync.new,
);
