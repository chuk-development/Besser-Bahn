import 'dart:convert';

import 'package:flutter/services.dart';

/// The Android home-screen widget for the next or running trip (#65).
///
/// Dart only hands over a snapshot; the widget renders it and computes
/// "in X Min" from the absolute times in it, so it stays right between two
/// snapshots. Everything is best-effort and silent: no widget placed, not
/// Android, or no plugin in this engine — nothing happens and nothing throws.
class TripWidget {
  TripWidget._();

  static const _channel = MethodChannel('dev.chuk.betterbahn/trip_widget');

  /// Store [snapshot] (JSON-encodable, see `TripWidgetSnapshot` in the app)
  /// and redraw every placed widget.
  static Future<void> publish(Map<String, Object?> snapshot) async {
    try {
      await _channel.invokeMethod<void>('publish', {
        'json': jsonEncode(snapshot),
      });
    } on PlatformException {
      // ignore: best-effort
    } on MissingPluginException {
      // ignore: not Android / no plugin in this engine
    }
  }

  /// Whether at least one widget is placed on the home screen.
  static Future<bool> hasWidgets() async {
    try {
      return await _channel.invokeMethod<bool>('hasWidgets') ?? false;
    } catch (_) {
      return false;
    }
  }
}
