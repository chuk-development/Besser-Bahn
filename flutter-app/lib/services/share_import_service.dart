import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A ticket PDF or a text that another app handed to Besser Bahn with
/// "Öffnen mit" / "Teilen an" (#61). The bytes stay in memory; nothing is
/// written or uploaded.
class SharedImport {
  const SharedImport.pdf(Uint8List this.pdf) : text = null, error = null;
  const SharedImport.text(String this.text) : pdf = null, error = null;
  const SharedImport.error(String this.error) : pdf = null, text = null;

  final Uint8List? pdf;
  final String? text;

  /// `too_large` or `unreadable` when Android could not hand over the file.
  final String? error;

  static SharedImport? fromPlatform(Object? raw) {
    if (raw is! Map) return null;
    switch (raw['kind']) {
      case 'pdf':
        final b = raw['bytes'];
        return b is Uint8List ? SharedImport.pdf(b) : null;
      case 'text':
        final t = raw['text'];
        return t is String && t.trim().isNotEmpty ? SharedImport.text(t) : null;
      case 'error':
        return SharedImport.error('${raw['error']}');
    }
    return null;
  }
}

/// Android side: `MainActivity` (channel `dev.chuk.betterbahn/share_import`).
class ShareImportService {
  ShareImportService._();

  static const _channel = MethodChannel('dev.chuk.betterbahn/share_import');
  static final _shares = StreamController<SharedImport>.broadcast();
  static bool _listening = false;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Shares that arrive while the app runs.
  static Stream<SharedImport> get shares {
    if (!_listening && _supported) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'onShare') return;
        final s = SharedImport.fromPlatform(call.arguments);
        if (s != null) _shares.add(s);
      });
    }
    return _shares.stream;
  }

  /// The share that started the app, once.
  static Future<SharedImport?> takePending() async {
    if (!_supported) return null;
    try {
      return SharedImport.fromPlatform(
        await _channel.invokeMethod<Object?>('takePending'),
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
