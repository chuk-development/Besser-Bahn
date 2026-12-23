import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/recurring_trips.dart';
import '../services/trip_reminder_scheduler.dart';
import 'library_provider.dart';
import 'live_trip_provider.dart';
import 'recurring_trips_provider.dart';
import 'settings_provider.dart';

/// Keeps the OS-scheduled trip reminders in sync with the user's saved trips
/// and notification settings. Watch it once high in the tree (see [app.dart])
/// to keep it alive; it re-runs [TripReminderScheduler.sync] whenever the saved
/// journeys, the reminder settings or the live times change — and once on
/// startup.
///
/// The live tracker's runs are folded in ([withLiveTimes]): a train running
/// 10 minutes late moves its "Gleich Abfahrt" and its exit pings with it
/// instead of ringing at the timetable time (#129). The scheduler skips the
/// OS round-trip when a refresh changed nothing.
final reminderSchedulerProvider = Provider<void>((ref) {
  final trips = ref.watch(liveTripTrackerProvider.select((s) => s.trips));
  final journeys = [
    for (final saved in ref.watch(libraryProvider).upcomingJourneys)
      saved.copyWith(journey: withLiveTimes(saved.journey, trips)),
  ];
  final settings = ref.watch(settingsProvider);
  // Recurring trips (#123) plug their daily pings into the same reconcile, so
  // both share the reserved id range and never cancel each other.
  final recurring = ref.watch(recurringTripsProvider).trips;
  final now = DateTime.now();
  // Fire-and-forget: reconciles the OS pending list, safe to call on every
  // rebuild. The watched lists settle quickly after the async _load().
  TripReminderScheduler.sync(
    journeys,
    enabled: settings.remindersEnabled,
    leadMinutes: settings.reminderLeadMinutes,
    boardingReminder: settings.boardingReminder,
    transferAlerts: settings.transferAlerts,
    arrivalAlert: settings.arrivalAlertEnabled,
    arrivalNotice: settings.arrivalNotice,
    arrivalAlarmSound: settings.arrivalAlarmSound,
    extra: RecurringTrips.plan(recurring, journeys, now),
    ownDepartureKeys: RecurringTrips.ownedKeys(recurring, journeys, now),
  );
});
