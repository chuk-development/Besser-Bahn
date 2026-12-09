import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/recurring_trips.dart';
import '../services/trip_reminder_scheduler.dart';
import 'library_provider.dart';
import 'recurring_trips_provider.dart';
import 'settings_provider.dart';

/// Keeps the OS-scheduled trip reminders in sync with the user's saved trips
/// and notification settings. Watch it once high in the tree (see [app.dart])
/// to keep it alive; it re-runs [TripReminderScheduler.sync] whenever the saved
/// journeys or the reminder settings change — and once on startup.
final reminderSchedulerProvider = Provider<void>((ref) {
  final journeys = ref.watch(libraryProvider).upcomingJourneys;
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
    transferAlerts: settings.transferAlerts,
    arrivalAlert: settings.arrivalAlertEnabled,
    arrivalAlarmSound: settings.arrivalAlarmSound,
    extra: RecurringTrips.plan(recurring, journeys, now),
    ownDepartureKeys: RecurringTrips.ownedKeys(recurring, journeys, now),
  );
});
