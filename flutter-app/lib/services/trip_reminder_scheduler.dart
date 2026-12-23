import '../core/app_log.dart';
import '../core/extensions.dart';
import '../l10n/l10n.dart';
import '../models/journey.dart';
import '../models/library_models.dart';
import 'notification_service.dart';

/// Turns the user's saved upcoming trips into OS-scheduled local reminders —
/// the offline, infinitely-scaling half of the notification feature. Nothing
/// here touches the network: every time is read from the trip as handed in.
/// The caller passes the live times when the live tracker has them
/// (`withLiveTimes`), so a delayed train moves its pings with it — "Gleich
/// Abfahrt: 17:04" for a train leaving at 17:14 was #129. Without live data
/// the saved timetable is used, so 100k users put zero load on DB.
///
/// For each trip we plan up to five kinds of pings:
///  - **Bereit machen** — [leadMinutes] before departure ("In 30 Min fährt …").
///  - **Boarding** — 5 min before departure, with the platform.
///  - **Umstieg** — 5 min before each connecting train leaves, with platform
///    and the real transfer gap.
///  - **Ankunfts-Wecker** — ~10 min before reaching the final destination
///    ("In 10 Minuten bist du da", vibration) and ~5 min before it. The 5-min
///    one becomes a loud, looping, stoppable alarm when [arrivalAlarmSound] is
///    on — so a dozing rider doesn't sleep past the stop.
///
/// [sync] is idempotent: it reconciles the OS's pending list, so calling it on
/// every library/settings change (or app start) converges without piling up.
class TripReminderScheduler {
  TripReminderScheduler._();

  /// iOS caps an app at 64 pending notifications; stay well under across all
  /// trips so the soonest ones never get dropped.
  static const int _maxReminders = 56;

  /// Lead times for the arrival wake-up, in minutes before the final arrival.
  static const int _arrivalNoticeMinutes = 10;
  static const int _arrivalAlarmMinutes = 5;

  /// What the last [sync] handed to the OS, per ping ([TripReminder.slot]).
  /// A ping whose time has passed has fired; when a delay later moves its
  /// train, it must not ring a second time for the same moment (#129).
  static final Map<String, DateTime> _lastScheduled = {};
  static String? _lastSignature;

  static Future<void> sync(
    List<SavedJourney> upcoming, {
    required bool enabled,
    required int leadMinutes,
    required bool transferAlerts,
    required bool arrivalAlert,
    required bool arrivalAlarmSound,
    bool boardingReminder = true,
    bool arrivalNotice = true,
    List<TripReminder> extra = const [],
    Set<String> ownDepartureKeys = const {},
  }) async {
    // Nothing to schedule from either half → clear everything and stop.
    if (!enabled && !arrivalAlert && extra.isEmpty) {
      _lastSignature = null;
      _lastScheduled.clear();
      await NotificationService.cancelReminders();
      return;
    }

    final now = DateTime.now();
    final fired = {
      for (final e in _lastScheduled.entries)
        if (!e.value.isAfter(now)) e.key,
    };
    final planned = plan(
      upcoming,
      leadMinutes: leadMinutes,
      departureReminders: enabled,
      transferAlerts: transferAlerts,
      arrivalAlert: arrivalAlert,
      arrivalAlarmSound: arrivalAlarmSound,
      boardingReminder: boardingReminder,
      arrivalNotice: arrivalNotice,
      now: now,
      alreadyFired: fired,
      extra: extra,
      ownDepartureKeys: ownDepartureKeys,
    );

    // The live tracker refreshes every 30 s – 2 min; most refreshes change
    // nothing. Re-posting 50 pings each time would be wasted work.
    final signature = planned
        .map((r) => '${r.slot}@${r.when.millisecondsSinceEpoch}:${r.body}')
        .join('|');
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    _lastScheduled
      ..removeWhere((k, _) => !fired.contains(k))
      ..addAll({for (final r in planned) r.slot: r.when});

    await NotificationService.cancelReminders();
    var id = NotificationService.reminderIdBase;
    for (final r in planned) {
      if (r.alarm) {
        await NotificationService.scheduleAlarm(
          id: id++,
          when: r.when,
          title: r.title,
          body: r.body,
          tripKey: r.tripKey,
        );
      } else {
        await NotificationService.scheduleReminder(
          id: id++,
          when: r.when,
          title: r.title,
          body: r.body,
          tripKey: r.tripKey,
        );
      }
    }
    AppLog.log('reminders synced (${planned.length} scheduled)', tag: 'notify');
  }

  /// The pings [sync] would schedule, in the order it schedules them: future
  /// only, soonest first, capped at [_maxReminders]. Split out from [sync] so
  /// the planning is testable without an OS notification plugin.
  ///
  /// Trips with `watched: false` contribute nothing. That flag is the per-trip
  /// "notify me about this one" switch (the bell in the Reiseplan); it used to
  /// gate only the live companion, so a trip the rider had switched off — or
  /// abandoned after missing it — kept firing its scheduled pings next to the
  /// replacement connection (#58). One flag, all channels.
  ///
  /// [extra] are pings planned elsewhere (recurring trips, #123) that share
  /// the reserved id range and the cap. Trips in [ownDepartureKeys] get no
  /// departure/transfer pings here: their recurring trip plans its own with
  /// its own lead time. Arrival alerts stay.
  static List<TripReminder> plan(
    List<SavedJourney> upcoming, {
    required int leadMinutes,
    required bool departureReminders,
    required bool transferAlerts,
    required bool arrivalAlert,
    required bool arrivalAlarmSound,
    bool boardingReminder = true,
    bool arrivalNotice = true,
    List<TripReminder> extra = const [],
    Set<String> ownDepartureKeys = const {},
    DateTime? now,
    Set<String> alreadyFired = const {},
  }) {
    final current = now ?? DateTime.now();
    // Recurring pings come without a slot; their time is the planned
    // departure minus the lead, so it is stable enough to name them by.
    final reminders = <TripReminder>[
      for (final r in extra)
        r.slot.isNotEmpty
            ? r
            : TripReminder(
                when: r.when,
                slot: 'extra|${r.tripKey}|${r.when.millisecondsSinceEpoch}',
                title: r.title,
                body: r.body,
                alarm: r.alarm,
                tripKey: r.tripKey,
              ),
    ];
    for (final saved in upcoming.where((j) => j.watched)) {
      final departures =
          departureReminders && !ownDepartureKeys.contains(saved.key);
      final own = _remindersFor(
        saved.journey,
        leadMinutes,
        departureReminders: departures,
        transferAlerts: departures && transferAlerts,
        arrivalAlert: arrivalAlert,
        arrivalAlarmSound: arrivalAlarmSound,
        boardingReminder: boardingReminder,
        arrivalNotice: arrivalNotice,
      );
      reminders.addAll([for (final r in own) r.withTripKey(saved.key)]);
    }
    reminders
      ..removeWhere(
        (r) => !r.when.isAfter(current) || alreadyFired.contains(r.slot),
      )
      ..sort((a, b) => a.when.compareTo(b.when));
    return reminders.take(_maxReminders).toList();
  }

  static List<TripReminder> _remindersFor(
    Journey journey,
    int leadMinutes, {
    required bool departureReminders,
    required bool transferAlerts,
    required bool arrivalAlert,
    required bool arrivalAlarmSound,
    required bool boardingReminder,
    required bool arrivalNotice,
  }) {
    final out = <TripReminder>[];
    final transit = journey.legs.where((l) => !l.isWalking).toList();
    if (transit.isEmpty) return out;

    if (departureReminders) {
      _addDepartureReminders(
        out,
        transit,
        leadMinutes,
        transferAlerts: transferAlerts,
        boardingReminder: boardingReminder,
      );
    }
    if (arrivalAlert) {
      _addArrivalReminders(
        out,
        transit,
        alarmSound: arrivalAlarmSound,
        notice: arrivalNotice,
      );
    }
    return out;
  }

  static void _addDepartureReminders(
    List<TripReminder> out,
    List<JourneyLeg> transit,
    int leadMinutes, {
    required bool transferAlerts,
    required bool boardingReminder,
  }) {
    final first = transit.first;
    // Live first: the trip handed in carries the tracker's times (#129).
    final dep = first.departure ?? first.plannedDeparture;
    if (dep == null) return;
    final late = _delayNote(first.departureDelay);
    final line = first.line?.displayName ?? tr('Zug');
    final origin = first.origin.name;
    final plat = first.departurePlatform ?? first.plannedDeparturePlatform;

    // Bereit machen — lead minutes before departure.
    out.add(
      TripReminder(
        when: dep.subtract(Duration(minutes: leadMinutes)),
        slot: 'lead',
        title: tr('In {min} Min: {line}', {'min': leadMinutes, 'line': line}),
        body: tr('ab {station} um {time}{platform} — mach dich bereit.', {
          'station': origin,
          'time': '${dep.hhmm}$late',
          'platform': _platform(plat),
        }),
      ),
    );

    // Boarding — 5 min before. Skipped if the lead is already ≤5 (would dupe).
    if (boardingReminder && leadMinutes > 5) {
      out.add(
        TripReminder(
          when: dep.subtract(const Duration(minutes: 5)),
          slot: 'board',
          title: tr('Gleich Abfahrt: {line}', {'line': line}),
          body: tr('{time} ab {station}{platform}.', {
            'time': '${dep.hhmm}$late',
            'station': origin,
            'platform': plat != null ? _platform(plat) : tr(' — zum Gleis'),
          }),
        ),
      );
    }

    // Umstiege — one ping shortly before each connecting train departs.
    if (transferAlerts) {
      for (var i = 1; i < transit.length; i++) {
        final next = transit[i];
        final nextDep = next.departure ?? next.plannedDeparture;
        if (nextDep == null) continue;
        final station = next.origin.name;
        final nextLine = next.line?.displayName ?? tr('Anschluss');
        final nextPlat =
            next.departurePlatform ?? next.plannedDeparturePlatform;
        final prevArr = transit[i - 1].arrival ?? transit[i - 1].plannedArrival;
        final gap = prevArr != null
            ? nextDep.difference(prevArr).inMinutes
            : null;
        out.add(
          TripReminder(
            when: nextDep.subtract(const Duration(minutes: 5)),
            slot: 'transfer$i',
            title: tr('Umstieg in {station}', {'station': station}),
            body: tr('{line} um {time}{platform}{gap}.', {
              'line': nextLine,
              'time': '${nextDep.hhmm}${_delayNote(next.departureDelay)}',
              'platform': _platform(nextPlat),
              'gap': gap != null
                  ? tr(' · Übergang {min} Min', {'min': gap})
                  : '',
            }),
          ),
        );
      }
    }
  }

  /// Ankunfts-Wecker for the final destination: a gentle "in 10 Min bist du da"
  /// and a "gleich aussteigen" ping 5 min before — the latter as a loud,
  /// looping alarm when [alarmSound] is on. Times come from the saved arrival
  /// (live if we have it, else planned), so it's planned offline like every
  /// other reminder; the [sync] filter drops any leg that's already < 10 / < 5
  /// min out.
  ///
  /// Both only make sense on board. On a four-minute bus ride they used to ring
  /// before the bus had even left, three pings within eight minutes (#139). The
  /// early one is dropped there, and the last one rings halfway.
  static void _addArrivalReminders(
    List<TripReminder> out,
    List<JourneyLeg> transit, {
    required bool alarmSound,
    required bool notice,
  }) {
    final last = transit.last;
    final arr = last.arrival ?? last.plannedArrival;
    if (arr == null) return;
    final boarding = last.departure ?? last.plannedDeparture;
    final ride = boarding == null ? null : arr.difference(boarding).inMinutes;
    final dest = last.destination.name;
    final plat = last.arrivalPlatform ?? last.plannedArrivalPlatform;

    if (notice && (ride == null || ride > _arrivalNoticeMinutes)) {
      out.add(
        TripReminder(
          when: arr.subtract(const Duration(minutes: _arrivalNoticeMinutes)),
          slot: 'arrive',
          title: tr('In {min} Minuten bist du da', {
            'min': _arrivalNoticeMinutes,
          }),
          body: tr('Ankunft {station} um {time}{platform}.', {
            'station': dest,
            'time': '${arr.hhmm}${_delayNote(last.arrivalDelay)}',
            'platform': _platform(plat),
          }),
        ),
      );
    }

    final before = ride == null || ride > _arrivalAlarmMinutes
        ? _arrivalAlarmMinutes
        : ride ~/ 2;
    // A ride of a minute or two: getting off needs no reminder.
    if (before < 1) return;
    out.add(
      TripReminder(
        when: arr.subtract(Duration(minutes: before)),
        slot: 'exit',
        title: alarmSound
            ? tr('Aufwachen — {station} in {min} Min', {
                'station': dest,
                'min': before,
              })
            : tr('Gleich aussteigen: {station}', {'station': dest}),
        body: tr('Ankunft um {time}{platform} — mach dich fertig.', {
          'time': '${arr.hhmm}${_delayNote(last.arrivalDelay)}',
          'platform': _platform(plat),
        }),
        alarm: alarmSound,
      ),
    );
  }
}

/// " · Gleis 7" (in the app language), or "" without a platform.
String _platform(String? plat) =>
    plat != null ? tr(' · Gleis {platform}', {'platform': plat}) : '';

/// " (+10)" for a delay in seconds of at least a minute, else "".
String _delayNote(int? seconds) {
  final m = (seconds ?? 0) ~/ 60;
  return m > 0 ? ' (+$m)' : '';
}

class TripReminder {
  final DateTime when;

  /// Which ping of which trip this is (`tripKey|board`, `tripKey|transfer2`) —
  /// stable while the train's time moves, so [TripReminderScheduler.sync] can
  /// tell "already rang" from "new".
  final String slot;
  final String title;
  final String body;

  /// Schedule via the loud insistent "Ankunfts-Wecker" instead of a normal
  /// notification.
  final bool alarm;

  /// Which saved trip this ping is about ([SavedJourney.key]) — travels into the
  /// notification's payload so tapping it opens that trip's Reiseplan instead of
  /// just the app. Empty while the reminder is being built: the builders work
  /// from a [Journey], the key belongs to the saved entry around it, so [plan]
  /// stamps it on with [withTripKey].
  final String tripKey;

  const TripReminder({
    required this.when,
    this.slot = '',
    required this.title,
    required this.body,
    this.alarm = false,
    this.tripKey = '',
  });

  TripReminder withTripKey(String key) => TripReminder(
    when: when,
    slot: '$key|$slot',
    title: title,
    body: body,
    alarm: alarm,
    tripKey: key,
  );
}
