import 'package:live_update/live_update.dart';

import '../core/app_log.dart';
import '../core/extensions.dart';
import '../l10n/l10n.dart';
import '../models/journey.dart';
import '../utils/live_trip_summary.dart';

/// The running trip as an Android 16 Live Update.
///
/// One notification, kept current while the trip runs: the bar is the journey
/// (a segment per leg, a marker at every change), the chip in the status bar is
/// the delay, and the system counts down to arrival by itself. On Android 17 the
/// same call also carries three metrics (delay / next stop / arrival), which the
/// platform renders in its own template — even on the always-on display.
///
/// Everything is best-effort. Where the device will not promote it — anything
/// below Android 16 QPR1, promotion switched off, an OEM that declines — [show]
/// returns false and the caller keeps to the ordinary notifications it already
/// posts. Nothing here ever throws into app code.
class LiveUpdateService {
  LiveUpdateService._();

  /// Cached so every poll does not cross the platform channel to ask again.
  static bool? _supported;

  /// The rider swiped it away — a dismissed Live Update must not come back, or
  /// the app is arguing with them once a minute.
  static bool _dismissed = false;

  static bool _listening = false;

  /// Which template Android 17 gets: [LiveUpdateStyle.auto] means the three
  /// metrics (and the always-on display, which no other template reaches),
  /// [LiveUpdateStyle.progress] keeps the journey bar there as well. Below
  /// Android 17 there is only the bar and this changes nothing.
  static LiveUpdateStyle preferredStyle = LiveUpdateStyle.auto;

  /// Chip content: false = minutes to the exit, true = stops to the exit (#76).
  /// Set from settings by the live tracker before each [show].
  static bool chipShowsStops = false;

  static Future<bool> isSupported() async {
    if (_supported != null) return _supported!;
    final s = await LiveUpdate.isSupported();
    _supported = s;
    AppLog.log(
      'live update: isSupported=$s '
      '(Android 16 QPR1+/17 nötig UND „Livemeldungen" für die App an)',
      tag: 'notify',
    );
    return s;
  }

  /// Force the next [isSupported] to re-ask the platform — the rider may have
  /// just flipped the "Livemeldungen" toggle, and the cached answer is stale.
  static void invalidateSupport() => _supported = null;

  /// Called when a new trip starts being tracked: a fresh trip may be shown
  /// again even if the previous one was dismissed. The native side remembers
  /// the swiped trip by its key, so a restart of the app does not bring that
  /// one back.
  static void reset() => _dismissed = false;

  /// The rider switched the Live Update on: show it, swiped away or not.
  static Future<void> allowAgain() async {
    _dismissed = false;
    await LiveUpdate.forgetDismissed();
  }

  /// Post/refresh the Live Update for [journey] as of [now].
  ///
  /// Returns whether the system is really promoting it — false means "show the
  /// ordinary notification instead", not "something broke".
  static Future<bool> show(
    Journey journey, {
    DateTime? now,
    String? tripKey,
  }) async {
    if (_dismissed) {
      AppLog.log(
        'live update: übersprungen — vom Nutzer weggewischt (reset() '
        'setzt das bei neuer Reise zurück)',
        tag: 'notify',
      );
      return false;
    }
    if (!await isSupported()) {
      AppLog.log(
        'live update: NICHT gepostet — Gerät promotet es nicht '
        '(isSupported=false)',
        tag: 'notify',
      );
      return false;
    }
    _listenForDismissal();

    final at = now ?? DateTime.now();
    final trip = summariseTrip(journey, at);
    if (trip.isEmpty) {
      AppLog.log(
        'live update: NICHT gepostet — Reise ohne verwertbare '
        'Etappen/Zeiten (summariseTrip leer)',
        tag: 'notify',
      );
      return false;
    }
    // Over and done: the Live Update's whole promise is that it is current.
    if (trip.finishedAt(at)) {
      AppLog.log(
        'live update: NICHT gepostet — Reise laut Zeiten schon '
        'beendet, blende aus',
        tag: 'notify',
      );
      await hide();
      return false;
    }

    final content = _content(journey, trip, at);
    try {
      final result = await LiveUpdate.post(
        content,
        steps: _steps(journey, at, trip.arrival),
        endsAt: trip.arrival,
        style: preferredStyle,
        // A tap opens THIS trip at the train you are on (see app.dart).
        tripKey: tripKey,
        channelName: tr('Laufende Reise'),
        channelDescription: tr(
          'Live-Status der laufenden Reise (Verspätung, Umstieg, Ankunft)',
        ),
      );
      // post.promoted is the flag the system set at post time; isPromoted asks
      // the live notification back — they should agree, and a mismatch is worth
      // seeing in the log.
      final live = await LiveUpdate.isPromoted();
      AppLog.log(
        'live update [${result.style}]: "${AppLog.pii(content.title, 'Text')}" · ${trip.segments.length} '
        'Etappen, ${trip.transferPoints.length} Umstiege · '
        'post.promoted=${result.promoted}, system.promoted=$live',
        tag: 'notify',
      );
      return result.promoted;
    } catch (e) {
      AppLog.log('live update: POST fehlgeschlagen — $e', tag: 'notify');
      return false;
    }
  }

  /// What the Live Update says about [journey] at [at].
  static LiveUpdateContent _content(
    Journey journey,
    LiveTripSummary trip,
    DateTime at,
  ) {
    final line = trip.currentLeg?.line?.name ?? tr('Reise');
    // Where this leg is headed — "ERX 83 → Lüneburg" reads like a train, not a
    // code, and tells the rider more than the line number alone.
    final dest = trip.currentLeg?.destination.name;
    final head = (dest != null && dest.isNotEmpty) ? '$line → $dest' : line;
    final delay = trip.delayMinutes;
    final semantic = trip.cancelled
        ? LiveUpdateSemantic.danger
        : delay > 0
        ? LiveUpdateSemantic.caution
        : LiveUpdateSemantic.safe;
    return LiveUpdateContent(
      title: trip.cancelled
          ? tr('{head} · fällt aus', {'head': head})
          : delay > 0
          ? tr('{head} · +{min} min', {'head': head, 'min': delay})
          : head,
      // A train glyph, not the app logo — and a train-with-warning when the
      // trip is late or cancelled, so the status-bar icon itself carries the
      // state (#76).
      smallIcon: (trip.cancelled || delay > 0)
          ? 'ic_stat_train_alert'
          : 'ic_stat_train',
      // Under the bar: the live pulse — the departure, or the next stop.
      text: _liveLine(trip, at),
      // The small header line: the rider's own milestones — where they get off
      // THIS train (with Gleis) and where the whole journey ends.
      subText: _journeyLine(trip, journey, at),
      chipText: _chip(trip, at),
      // Concise, purpose-built lines for Samsung's Now Bar so One UI doesn't
      // cram the dense shade content into the pill (cluttered/truncated, #76).
      nowbarPrimary: _nowbarPrimary(trip),
      nowbarSecondary: _nowbarSecondary(trip, at),
      chipExpandedText: _nowbarPrimary(trip),
      segments: [
        for (final s in trip.segments)
          LiveUpdateSegment(minutes: s.minutes, color: s.color),
      ],
      transferPoints: trip.transferPoints,
      progressMinutes: trip.progressMinutes,
      // The big countdown runs to the rider's OWN stop — where they get off
      // THIS train (their transfer, or the final exit) — not the far end of
      // the whole journey. "Wann ist mein Halt" is the question it answers.
      // On the platform it counts to the departure instead — "in 21 Min"
      // written into the text went stale the moment Android froze the app,
      // a system countdown never does (#129).
      eta: _countdownTarget(trip, at),
      transferColor: LiveTripColors.transfer,
      titleSemantic: semantic,
      metrics: _metrics(trip, semantic, at),
      // The delay is what the rider is actually anxious about; when the system
      // has room for only one figure, that is the one.
      criticalMetric: 0,
    );
  }

  /// The minutes before getting off in which the chip counts down even on a
  /// late train: by then "umsteigen in 4 Min" matters more than "+12" (#139).
  static const _exitSoon = Duration(minutes: 10);

  /// What the Live Update will say later on this trip, if nothing changes.
  ///
  /// One step per departure, arrival and stop on the way, and one every few
  /// minutes in between so the train moves along the bar. Android shows them
  /// while the app is frozen (#138); each poll sends a fresh set.
  static List<(DateTime, LiveUpdateContent)> _steps(
    Journey journey,
    DateTime now,
    DateTime? end,
  ) {
    if (end == null) return const [];
    final moments = <DateTime>{};
    for (final leg in journey.legs) {
      if (leg.isWalking) continue;
      final arrival = leg.arrival ?? leg.plannedArrival;
      moments.addAll([
        ?(leg.departure ?? leg.plannedDeparture),
        ?arrival,
        ?arrival?.subtract(_exitSoon),
        for (final s in leg.stopovers) ?(s.arrival ?? s.departure),
      ]);
    }
    final left = end.difference(now);
    final every = Duration(minutes: (left.inMinutes / 40).ceil().clamp(5, 60));
    for (var t = now.add(every); t.isBefore(end); t = t.add(every)) {
      moments.add(t);
    }
    final ahead = [
      for (final t in moments)
        if (t.isAfter(now) && t.isBefore(end)) t,
    ]..sort();
    return [
      for (final t in ahead)
        (t, _content(journey, summariseTrip(journey, t), t)),
    ];
  }

  /// The three figures the Android 17 template shows. Ignored below it, so the
  /// order matters only there: delay first, because it is the reason to look.
  static List<LiveUpdateMetric> _metrics(
    LiveTripSummary trip,
    int semantic,
    DateTime now,
  ) {
    final metrics = <LiveUpdateMetric>[
      LiveUpdateMetric.count(
        label: tr('Verspätung'),
        value: trip.delayMinutes,
        unit: 'min',
        semantic: semantic,
      ),
    ];
    // Three tiles, in the order they matter while riding: how late, what's the
    // next stop, and when do I get off this train (transfer or final arrival).
    final nextName = _nextStop(trip, now)?.stop.name;
    if (nextName != null && nextName.isNotEmpty) {
      metrics.add(
        LiveUpdateMetric.text(label: tr('Nächster Halt'), value: nextName),
      );
    }
    final legArr = _myStopArrival(trip);
    final finalArr = trip.arrival;
    final isTransfer =
        legArr != null && finalArr != null && legArr.isBefore(finalArr);
    if (legArr != null) {
      metrics.add(
        LiveUpdateMetric.clock(
          label: isTransfer ? tr('Umstieg') : tr('Ankunft'),
          value: legArr,
        ),
      );
    }
    return metrics;
  }

  /// What the system countdown runs to: the departure while the rider still
  /// waits for it, else their own stop.
  static DateTime? _countdownTarget(LiveTripSummary trip, DateTime now) {
    final leg = trip.currentLeg;
    final dep = leg?.departure ?? leg?.plannedDeparture;
    if (dep != null && now.isBefore(dep)) return dep;
    return _myStopArrival(trip) ?? trip.arrival;
  }

  /// When the rider gets off the train they're on now — their transfer, or the
  /// final exit on the last leg. This, not the whole trip's end, is "mein Halt".
  static DateTime? _myStopArrival(LiveTripSummary trip) =>
      trip.currentLeg?.arrival ?? trip.currentLeg?.plannedArrival;

  /// The line under the bar — the one thing the rider actually reads. It changes
  /// with the situation: a countdown to departure on the platform, the real next
  /// stop with "in X Min" while running, "Gleich: …" on approach, and "Ankunft
  /// …" on the last stretch — each with the Gleis where DB gives us one.
  /// The line under the bar — the live pulse. On the platform it counts down to
  /// departure; running, it names the very next stop the train reaches (an
  /// intermediate one included — "how far is the next stop" is exactly what the
  /// rider watches) with a countdown; on the final approach it's the exit.
  static String _liveLine(LiveTripSummary trip, DateTime now) {
    final leg = trip.currentLeg;
    if (leg == null) return '';

    // Standing on the platform: the departure and its Gleis are what matter.
    final departure = leg.departure ?? leg.plannedDeparture;
    if (departure != null && now.isBefore(departure)) {
      // Clock times only: the text is frozen between polls (and for good once
      // Android stops the app), so "in 21 Min" turned into a lie. The system
      // countdown ([_countdownTarget]) carries the relative time (#129).
      final gleis = _platformSuffix(_boardingPlatform(leg));
      return tr('Abfahrt {time} ab {station}', {
            'time': departure.hhmm,
            'station': leg.origin.name,
          }) +
          gleis;
    }

    // Running: the next stop (intermediate or the exit — whichever comes first)
    // with a countdown, so the bar feels alive between stations.
    final next = _nextStop(trip, now);
    final where = next?.stop.name ?? leg.destination.name;
    final at = next?.arrival ?? next?.departure ?? _myStopArrival(trip);
    if (at == null) return tr('Nächster Halt: {station}', {'station': where});
    return tr('Nächster Halt: {station} · {time}', {
      'station': where,
      'time': at.hhmm,
    });
  }

  /// The small header line: the rider's own milestones — where they leave THIS
  /// train (transfer or final, with Gleis) and, on a multi-leg trip, where the
  /// whole journey ends. The passing stations never appear here.
  static String _journeyLine(
    LiveTripSummary trip,
    Journey journey,
    DateTime now,
  ) {
    final leg = trip.currentLeg;
    final myArr = _myStopArrival(trip);
    final finalArr = trip.arrival;
    final isTransfer =
        myArr != null && finalArr != null && myArr.isBefore(finalArr);
    final parts = <String>[];
    if (leg != null && myArr != null) {
      final g = leg.arrivalPlatform;
      final gStr = (g != null && g.isNotEmpty)
          ? tr(' Gl {platform}', {'platform': g})
          : '';
      parts.add(
        '${isTransfer ? tr('Umstieg') : tr('Ziel')} '
        '${leg.destination.name} ${myArr.hhmm}$gStr',
      );
    }
    if (isTransfer) {
      final rides = journey.legs.where((l) => !l.isWalking).toList();
      final last = rides.isNotEmpty ? rides.last : null;
      if (last != null) {
        parts.add('${tr('Ziel')} ${last.destination.name} ${finalArr.hhmm}');
      }
    }
    return parts.join(' · ');
  }

  static String _platformSuffix(String? gleis) =>
      (gleis != null && gleis.isNotEmpty)
      ? tr(' · Gleis {platform}', {'platform': gleis})
      : '';

  static String? _boardingPlatform(JourneyLeg leg) =>
      leg.departurePlatform ?? leg.plannedDeparturePlatform;

  /// The tiny status-bar chip (also the Samsung Now Bar's collapsed pill): what
  /// the rider needs at this moment, in about four characters.
  ///
  ///  - changing trains: the platform to go to (#139)
  ///  - waiting for the first train: the system counts down to the departure
  ///  - riding: the delay when late, else the time to the exit (#76). In the
  ///    last minutes always the time.
  static String? _chip(LiveTripSummary trip, DateTime now) {
    if (trip.cancelled) return 'X';
    final leg = trip.currentLeg;
    if (trip.changing && leg != null) {
      final platform = _boardingPlatform(leg);
      if (platform != null && platform.isNotEmpty) {
        return tr('Gl. {platform}', {'platform': platform});
      }
    }
    final exit = _myStopArrival(trip);
    final departure = leg?.departure ?? leg?.plannedDeparture;
    final riding = departure == null || !now.isBefore(departure);
    final exitSoon =
        riding && exit != null && exit.difference(now) <= _exitSoon;
    if (trip.delayMinutes > 0 && !exitSoon) return '+${trip.delayMinutes}';
    if (chipShowsStops && riding) {
      final n = _stopsToExit(trip, now);
      return (n != null && n > 0) ? tr('{n} Hlt', {'n': n}) : null;
    }
    // Minutes: left to the system, which counts down by itself (see
    // [_countdownTarget]); a number written here froze with the app (#129).
    return null;
  }

  /// Stops still ahead on the current leg, up to and including the exit — the
  /// "wie viele Stationen noch" a rider can also choose for the chip (#76).
  static int? _stopsToExit(LiveTripSummary trip, DateTime now) {
    final leg = trip.currentLeg;
    if (leg == null) return null;
    var n = 0;
    for (final s in leg.stopovers) {
      final at = s.arrival ?? s.departure;
      if (at != null && at.isAfter(now)) n++;
    }
    // Some legs carry no stopover list; fall back to "1 to go" while the leg is
    // still ahead of its arrival.
    final arr = _myStopArrival(trip);
    if (n == 0 && arr != null && arr.isAfter(now)) n = 1;
    return n;
  }

  /// Now Bar primary line — the one glance that matters: where the rider gets
  /// off this train and when. Short on purpose (the pill is tiny).
  static String _nowbarPrimary(LiveTripSummary trip) {
    final leg = trip.currentLeg;
    final dest = leg?.destination.name;
    if (dest == null || dest.isEmpty) return leg?.line?.name ?? tr('Reise');
    final myArr = _myStopArrival(trip);
    final time = myArr != null ? ' ${myArr.hhmm}' : '';
    final flag = trip.cancelled
        ? tr(' · fällt aus')
        : (trip.delayMinutes > 0 ? ' +${trip.delayMinutes}' : '');
    return '→ $dest$time$flag';
  }

  /// Now Bar secondary line — the live pulse, kept to a handful of words: the
  /// next stop with a countdown, or the departure countdown on the platform.
  static String _nowbarSecondary(LiveTripSummary trip, DateTime now) {
    final leg = trip.currentLeg;
    final dep = leg?.departure ?? leg?.plannedDeparture;
    if (dep != null && now.isBefore(dep)) {
      return tr('Abfahrt {time}', {'time': dep.hhmm});
    }
    final next = _nextStop(trip, now);
    if (next != null) {
      final at = next.arrival ?? next.departure;
      if (at == null) return next.stop.name;
      return '${next.stop.name} ${at.hhmm}';
    }
    return '';
  }

  /// The first intermediate stop still ahead on the current leg (or null once
  /// they're all behind us) — used for the "next stop" countdown.
  static LegStopover? _nextStop(LiveTripSummary trip, DateTime now) {
    final leg = trip.currentLeg;
    if (leg == null) return null;
    for (final s in leg.stopovers) {
      if (s.cancelled) continue;
      final at = s.arrival ?? s.departure;
      if (at != null && at.isAfter(now)) return s;
    }
    return null;
  }

  static Future<void> hide() async {
    await LiveUpdate.cancel();
  }

  /// Stop showing it for this trip because the rider swiped it away.
  static void markDismissed() => _dismissed = true;

  /// The swipe arrives as a broadcast on the native side; without picking it up
  /// here the next poll posts the Live Update straight back.
  static void _listenForDismissal() {
    if (_listening) return;
    _listening = true;
    LiveUpdate.onDismissed = markDismissed;
  }
}
