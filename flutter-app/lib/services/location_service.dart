import 'package:libre_location/libre_location.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';

/// Thrown when we can't get the user's position, with a German message ready
/// to show in a SnackBar.
class LocationException implements Exception {
  final String message;
  const LocationException(this.message);
  @override
  String toString() => message;
}

/// A fix: the user's position plus its horizontal accuracy (metres).
class UserFix {
  final LatLng latLng;
  final double accuracy;
  const UserFix(this.latLng, this.accuracy);
}

/// Thin wrapper over `libre_location`: checks the location service + permission,
/// then returns a single fix. Keeps all the permission/error wording in one
/// place so the UI just shows what we throw.
class LocationService {
  /// Request the explicit "always" grant needed by the GPS journey companion.
  /// Android 11+ may open the app-permission page for this second step.
  Future<void> ensureBackgroundPermission() async {
    if (!await LibreLocation.isLocationServiceEnabled()) {
      throw LocationException(
        tr(
          'Standortdienste sind aus. Bitte in den Geräteeinstellungen aktivieren.',
        ),
      );
    }

    var permission = await LibreLocation.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await LibreLocation.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw LocationException(
        tr(
          'Standortzugriff ist dauerhaft abgelehnt. Erlaube in den App-Einstellungen „Immer“ bzw. „Jederzeit“.',
        ),
      );
    }
    if (permission == LocationPermission.whileInUse) {
      permission = await LibreLocation.requestAlwaysPermission();
    }
    if (permission != LocationPermission.always) {
      throw LocationException(
        tr(
          'Für den Hintergrundalarm bitte den Standortzugriff „Immer“ bzw. „Jederzeit“ erlauben und den Schalter danach erneut aktivieren.',
        ),
      );
    }
  }

  /// Resolve the current device position, requesting permission if needed.
  /// Throws [LocationException] with a user-facing German message on failure.
  Future<UserFix> currentFix() async {
    if (!await LibreLocation.isLocationServiceEnabled()) {
      throw LocationException(
        tr(
          'Standortdienste sind aus. Bitte in den Geräteeinstellungen aktivieren.',
        ),
      );
    }

    var permission = await LibreLocation.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await LibreLocation.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw LocationException(
        tr('Standortzugriff abgelehnt. Tippe erneut, um zu erlauben.'),
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw LocationException(
        tr(
          'Standortzugriff dauerhaft abgelehnt. Bitte in den App-Einstellungen erlauben.',
        ),
      );
    }

    try {
      final pos = await LibreLocation.getCurrentPosition(
        accuracy: Accuracy.high,
      );
      return UserFix(LatLng(pos.latitude, pos.longitude), pos.accuracy);
    } catch (_) {
      throw LocationException(
        tr(
          'Standort konnte nicht ermittelt werden. Bitte im Freien erneut versuchen.',
        ),
      );
    }
  }
}
