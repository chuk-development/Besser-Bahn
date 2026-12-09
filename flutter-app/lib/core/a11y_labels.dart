import '../models/departure.dart';
import '../models/journey.dart';
import '../models/journey_prediction.dart';
import '../models/trip.dart';
import '../l10n/l10n.dart';
import 'extensions.dart';
import 'trip_progress.dart';

/// What a screen reader says for the rows and cards of the main flows (#74).
///
/// A result card is a dozen small pieces — time, a "+5" badge, three coloured
/// "Männchen", a price in the corner. Read one by one in tree order, TalkBack
/// says "Kiel Hbf, Hamburg Hbf, 10:04, plus 5, 1h 26min, …" and the rider has to
/// rebuild the connection in their head. Each card is therefore ONE node with
/// ONE sentence, built here so the wording sits in one place (and is easy to
/// find for the English pass) and can be unit-tested without a widget tree.
///
/// Rules for the wording: units in words ("Minuten", "Euro", "Prozent"), no
/// glyphs that TalkBack spells out ("→", "·", "+"), and the facts in the order
/// a rider decides: is it running, which trains, when, how long, what it costs.

/// "1 Minute", "5 Minuten", "1 Stunde 20 Minuten", "2 Stunden".
String spokenDuration(int minutes) {
  final m = minutes.abs();
  final h = m ~/ 60, rest = m % 60;
  String mins(int n) => n == 1 ? tr('1 Minute') : tr('{n} Minuten', {'n': n});
  if (h == 0) return mins(rest);
  final hours = h == 1 ? tr('1 Stunde') : tr('{n} Stunden', {'n': h});
  return rest == 0 ? hours : '$hours ${mins(rest)}';
}

/// "5 Minuten Verspätung", or null when there is nothing to say (on time, or
/// less than a minute late — the badge hides those too).
String? spokenDelay(int? delaySeconds) {
  if (delaySeconds == null) return null;
  final m = delaySeconds ~/ 60;
  if (m <= 0) return null;
  return tr('{duration} Verspätung', {'duration': spokenDuration(m)});
}

/// "Gleis 5" or "Gleis 5, geändert von Gleis 7" — the change is shown by colour
/// and strike-through on screen, so it has to be said in words here.
String spokenPlatform(String display, String? changedFrom) =>
    changedFrom == null || changedFrom.isEmpty || changedFrom == display
    ? tr('Gleis {platform}', {'platform': display})
    : tr('Gleis {platform}, geändert von Gleis {old}', {
        'platform': display,
        'old': changedFrom,
      });

/// "39,99 Euro" — "39.99 €" is read as "39 Punkt 99 Euro-Zeichen" by some
/// engines.
String spokenEuro(double amount) {
  final s = amount.toStringAsFixed(2);
  return tr('{amount} Euro', {
    'amount': L10n.isEnglish ? s : s.replaceAll('.', ','),
  });
}

String _platformOf(String? actual, String? planned) {
  final display = actual ?? planned;
  if (display == null || display.isEmpty) return '';
  return spokenPlatform(display, actual != null ? planned : null);
}

/// "ab 10:04 Gleis 7, 5 Minuten Verspätung"
String _endpoint(
  String word,
  DateTime? planned,
  int? delaySeconds,
  String platform,
) {
  if (planned == null) return '';
  final delay = spokenDelay(delaySeconds);
  return [
    tr('{word} {time}', {'word': word, 'time': planned.hhmm}),
    if (platform.isNotEmpty) platform,
    ?delay,
  ].join(', ');
}

/// One sentence for a connection card in the result list, the Reisen tab and
/// a ticket stand-in. Everything that is on the card, nothing that is not.
///
/// [highlights] are the "Schnellste/Günstigste" chips, [buffer] the slack before
/// an appointment ("12 min Puffer"), [prediction] the Anschluss/Pünktlich strip,
/// [bikeLabel] and [groupSaving] the optional chips above the route.
String journeyCardLabel(
  Journey journey, {
  List<String> highlights = const [],
  String? bufferText,
  JourneyPrediction? prediction,
  String? bikeLabel,
  double? groupSaving,
}) {
  final transit = journey.legs.where((l) => !l.isWalking).toList();
  final first = transit.firstOrNull ?? journey.legs.firstOrNull;
  final last = transit.lastOrNull ?? journey.legs.lastOrNull;

  final trains = transit
      .map((l) => l.line?.lineLabel ?? '')
      .where((s) => s.isNotEmpty)
      .toList();

  final transfers = journey.transfers;
  final occupancy = transit
      .map((l) => l.occupancy?.level)
      .whereType<OccupancyLevel>()
      .where((l) => l != OccupancyLevel.unknown)
      .fold<OccupancyLevel?>(
        null,
        (worst, l) => worst == null || l.index > worst.index ? l : worst,
      );

  final origin = journey.origin?.name ?? '';
  final destination = journey.destination?.name ?? '';
  final duration = journey.duration;

  return [
    if (journey.hasCancelledLeg)
      tr('Fällt aus')
    else if (journey.hasPartialCancellation)
      tr('Teilausfall, ein Halt entfällt'),
    ...highlights,
    if (origin.isNotEmpty && destination.isNotEmpty)
      tr('von {origin} nach {destination}', {
        'origin': origin,
        'destination': destination,
      }),
    if (trains.isNotEmpty) trains.join(tr(', dann ')),
    _endpoint(
      tr('ab'),
      journey.plannedDeparture,
      first?.departureDelay,
      first == null
          ? ''
          : _platformOf(
              first.departurePlatform,
              first.plannedDeparturePlatform,
            ),
    ),
    _endpoint(
      tr('an'),
      journey.plannedArrival,
      last?.arrivalDelay,
      last == null
          ? ''
          : _platformOf(last.arrivalPlatform, last.plannedArrivalPlatform),
    ),
    if (duration != null)
      tr('Dauer {duration}', {'duration': spokenDuration(duration.inMinutes)}),
    if (transit.isNotEmpty)
      transfers <= 0
          ? tr('ohne Umstieg')
          : transfers == 1
          ? tr('1 Umstieg')
          : tr('{n} Umstiege', {'n': transfers}),
    if (occupancy != null)
      tr('Auslastung {level}', {'level': occupancy.label.toLowerCase()}),
    ?bufferText,
    if (prediction?.verbindungsscore case final s?)
      tr('Anschluss klappt zu {n} Prozent', {'n': s.round()}),
    if (prediction?.puenktlichkeit case final s?)
      tr('pünktlich zu {n} Prozent', {'n': s.round()}),
    if (bikeLabel != null) tr('Fahrrad: {label}', {'label': bikeLabel}),
    if (groupSaving != null)
      tr('einzeln buchen spart {amount}', {'amount': spokenEuro(groupSaving)}),
    if (journey.price case final p?) spokenEuro(p.amount),
  ].where((s) => s.isNotEmpty).join(', ');
}

/// One row of the departure board: "10:04, RE 7 nach Hamburg Hbf, 5 Minuten
/// Verspätung, Gleis 4, über Bordesholm, Neumünster".
///
/// [arrival] flips "nach" to "aus": on the arrivals board the big name is
/// where the train comes from.
String departureTileLabel(Departure d, {bool arrival = false}) {
  final time = d.plannedWhen?.hhmm;
  final line = d.line.lineLabel.isNotEmpty
      ? d.line.lineLabel
      : d.line.displayName;
  final note = d.remarks.isEmpty ? null : d.remarks.first;
  return [
    ?time,
    if (d.direction.isNotEmpty)
      (arrival
          ? tr('{line} aus {station}', {'line': line, 'station': d.direction})
          : tr('{line} nach {station}', {'line': line, 'station': d.direction}))
    else
      line,
    if (d.cancelled) tr('fällt aus') else ?spokenDelay(d.delay),
    _platformOf(d.platform, d.plannedPlatform),
    ?note,
    if (note == null && d.via.isNotEmpty)
      tr('über {stations}', {'stations': d.via.join(', ')}),
  ].where((s) => s.isNotEmpty).join(', ');
}

/// The live trip card in the Reisen tab, before boarding and on board.
String tripProgressLabel(TripProgress p) {
  if (p.phase == TripPhase.upcoming) {
    final m = p.minutesToDeparture;
    return [
      m <= 0
          ? tr('Fährt jetzt ab')
          : tr('Abfahrt in {duration}', {'duration': spokenDuration(m)}),
      tr('von {origin} nach {destination}', {
        'origin': p.originName,
        'destination': p.destinationName,
      }),
    ].join(', ');
  }
  return [
    p.minutesToArrival <= 0
        ? tr('Ankunft jetzt')
        : tr('Noch {duration} bis {destination}', {
            'duration': spokenDuration(p.minutesToArrival),
            'destination': p.destinationName,
          }),
    tr('{n} Prozent der Fahrt geschafft', {'n': (p.fraction * 100).round()}),
    if (p.nextTransferStation != null)
      p.minutesToTransfer != null
          ? tr('Umstieg in {station} in {duration}', {
              'station': p.nextTransferStation,
              'duration': spokenDuration(p.minutesToTransfer!),
            })
          : tr('Umstieg in {station}', {'station': p.nextTransferStation}),
  ].join(', ');
}

/// One stop on a train's timeline: "Hamburg Hbf, an 11:20, 3 Minuten
/// Verspätung, Gleis 5". On screen the time sits in a gutter left of the
/// timeline dot and a delay is a struck-through time next to a red one; read
/// in tree order that was "11:20, 11:23, Hamburg Hbf, 5".
///
/// [arrivalPrimary] is the rider's alighting stop (its one time is the
/// arrival); [showAnAb] an intermediate stop that dwells (both times).
String stopRowLabel(
  Stopover s, {
  bool arrivalPrimary = false,
  bool showAnAb = false,
  bool hideOccupancy = false,
}) {
  String time(String word, DateTime? planned, int? delay) {
    if (planned == null) return '';
    return [
      tr('{word} {time}', {'word': word, 'time': planned.hhmm}),
      ?spokenDelay(delay),
    ].join(', ');
  }

  final display = s.platform ?? s.plannedPlatform;
  return [
    s.stop.name,
    if (s.cancelled) tr('Halt fällt aus'),
    if (showAnAb) ...[
      time(tr('an'), s.plannedArrival, s.arrivalDelay),
      time(tr('ab'), s.plannedDeparture, s.departureDelay),
    ] else if (arrivalPrimary)
      time(
        tr('an'),
        s.plannedArrival ?? s.plannedDeparture,
        s.arrivalDelay ?? s.departureDelay,
      )
    else
      time(
        tr('ab'),
        s.plannedDeparture ?? s.plannedArrival,
        s.departureDelay ?? s.arrivalDelay,
      ),
    if (display != null && display.isNotEmpty)
      spokenPlatform(display, s.platform != null ? s.plannedPlatform : null),
    if (s.additional) tr('Zusatzhalt'),
    if (!s.cancelled && (s.noBoarding || s.noAlighting))
      s.serviceNote ??
          (s.noBoarding
              ? tr('Hält nur zum Aussteigen')
              : tr('Hält nur zum Einsteigen')),
    if (!hideOccupancy && s.occupancy != OccupancyLevel.unknown)
      tr('Auslastung {level}', {'level': s.occupancy.label.toLowerCase()}),
  ].where((p) => p.isNotEmpty).join(', ');
}
