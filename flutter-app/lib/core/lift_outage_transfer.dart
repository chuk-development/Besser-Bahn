import '../l10n/l10n.dart';
import '../models/journey.dart';
import '../models/station.dart';
import '../models/transfer_profile.dart';

/// What a broken lift at a transfer means for the plan (#73).
///
/// The warning itself ("Aufzug zu Gleis 7 außer Betrieb") comes from the
/// bahnhof.de facility status. This file decides what follows from it: a
/// transfer that would be fine with a working lift gets tight when the rider
/// must find another way (a lift on the far end, a ramp, staff), so it needs
/// more slack — or a different station to change at.

/// The profiles that depend on a lift. Everyone else takes the stairs, so a
/// broken lift is noise for them and costs no request.
const liftDependentProfiles = {
  TransferProfile.accessible,
  TransferProfile.child,
  TransferProfile.bike,
};

bool dependsOnLift(TransferProfile p) => liftDependentProfiles.contains(p);

/// Extra minutes on top of the profile minimum when a lift on the way is out:
/// the detour to another lift or a ramp, or waiting for staff.
const liftOutageExtraMinutes = 10;

/// The transfer time this profile needs at a station with a broken lift.
/// Barrierearm 15 → 25, Mit Kind / Mit Fahrrad 12 → 22.
int liftOutageTransferMinutes(TransferProfile p) =>
    (p.minTransferMinutes ?? 10) + liftOutageExtraMinutes;

/// Whether a transfer with a known broken lift is risky for [profile]: the
/// gap is below [liftOutageTransferMinutes]. Same platform needs no lift, so
/// never risky; an unknown gap is not judged.
bool liftOutageRisky({
  required int? gapMinutes,
  required TransferProfile profile,
  bool samePlatform = false,
}) {
  if (!dependsOnLift(profile) || samePlatform || gapMinutes == null) {
    return false;
  }
  return gapMinutes < liftOutageTransferMinutes(profile);
}

/// "Hamburg Hbf (S)" and "Hamburg Hbf" are one place to change trains in.
String _base(String name) =>
    name.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim().toLowerCase();

bool _same(Station a, Station b) {
  if (a.id.isNotEmpty && a.id == b.id) return true;
  final na = _base(a.name);
  return na.isNotEmpty && na == _base(b.name);
}

/// Whether [j] changes trains at [station]: a train ends there and another
/// one starts there. Passing through without a change does not count — that
/// is the point of "anderer Umsteigebahnhof": the lift there doesn't matter
/// when you stay seated.
bool changesAt(Journey j, Station station) {
  final trains = j.legs.where((l) => !l.isWalking).toList();
  for (var i = 0; i < trains.length - 1; i++) {
    if (_same(trains[i].destination, station) ||
        _same(trains[i + 1].origin, station)) {
      return true;
    }
  }
  return false;
}

/// German strings of this feature, in one place for the i18n pass.
abstract final class LiftOutageText {
  static String risky(int minutes) =>
      tr('mit Aufzugsausfall unter {n} min knapp', {'n': minutes});

  static String get moreTime => tr('Verbindung mit mehr Umstiegszeit suchen');
  static String get otherStation => tr('Anderen Umsteigebahnhof suchen');

  static String avoidNotice(String station, int hidden) => hidden == 0
      ? tr('Ohne Umstieg in {station}', {'station': station})
      : tr('Ohne Umstieg in {station} · {n} ausgeblendet', {
          'station': station,
          'n': hidden,
        });

  static String get avoidClear => tr('Aufheben');

  static String allAvoided(String station) => tr(
    'Alle Verbindungen hier steigen in {station} um. Später suchen oder den Filter aufheben.',
    {'station': station},
  );
}
