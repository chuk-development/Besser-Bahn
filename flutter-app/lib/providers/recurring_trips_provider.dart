import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_log.dart';
import '../core/recurring_trips.dart';
import '../models/journey.dart';
import '../models/library_models.dart';
import '../models/recurring_trip.dart';
import 'library_provider.dart';
import 'service_providers.dart';
import 'settings_provider.dart';

const _kRecurringKey = 'recurring_trips_v1';

class RecurringTripsState {
  final List<RecurringTrip> trips;
  final bool loaded;
  const RecurringTripsState({this.trips = const [], this.loaded = false});

  RecurringTrip? byId(String id) => trips.where((t) => t.id == id).firstOrNull;
}

/// Recurring trips (#123): stored list plus the daily lookup.
///
/// There is no background job runner in the app (no workmanager, by design:
/// IzzyOnDroid, battery). The lookup runs whenever the app runs — app start,
/// resume, every few minutes while open (see [RecurringTripRunner]) and while
/// the GPS companion keeps the process alive. Without a lookup the planned
/// pings still fire offline from the timetable ([RecurringTrips.plan]).
class RecurringTripsNotifier extends Notifier<RecurringTripsState> {
  Future<void>? _loading;
  bool _running = false;

  @override
  RecurringTripsState build() {
    _loading = _load();
    return const RecurringTripsState();
  }

  Future<void> get ready => _loading ?? Future<void>.value();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kRecurringKey);
    var trips = <RecurringTrip>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        trips = (jsonDecode(raw) as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(RecurringTrip.fromJson)
            .where((t) => t.id.isNotEmpty && t.template.legs.isNotEmpty)
            .toList();
      } catch (_) {}
    }
    // Keep anything added while loading.
    final pendingIds = state.trips.map((t) => t.id).toSet();
    state = RecurringTripsState(
      trips: [
        ...state.trips,
        ...trips.where((t) => !pendingIds.contains(t.id)),
      ],
      loaded: true,
    );
  }

  Future<void> _save() async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kRecurringKey,
      jsonEncode(state.trips.map((t) => t.toJson()).toList()),
    );
  }

  /// Make [journey] recurring, or update the settings when it already is.
  Future<void> upsert(
    Journey journey, {
    required Set<int> weekdays,
    required int leadMinutes,
    required RecurringNotifyMode mode,
  }) async {
    await ready;
    final id = SavedJourney(journey: journey, savedAtMs: 0).key;
    final existing = state.byId(id);
    final next =
        existing?.copyWith(
          weekdays: weekdays,
          leadMinutes: leadMinutes,
          mode: mode,
          enabled: true,
        ) ??
        RecurringTrip(
          id: id,
          template: journey,
          weekdays: weekdays,
          leadMinutes: leadMinutes,
          mode: mode,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        );
    state = RecurringTripsState(
      trips: existing == null
          ? [...state.trips, next]
          : [for (final t in state.trips) t.id == id ? next : t],
      loaded: true,
    );
    await _save();
    unawaited(runDue());
  }

  Future<void> setEnabled(String id, bool enabled) async {
    await ready;
    _replace(id, (t) => t.copyWith(enabled: enabled));
    await _save();
    if (enabled) unawaited(runDue());
  }

  Future<void> remove(String id) async {
    await ready;
    state = RecurringTripsState(
      trips: state.trips.where((t) => t.id != id).toList(),
      loaded: true,
    );
    await _save();
  }

  void _replace(String id, RecurringTrip Function(RecurringTrip) f) {
    state = RecurringTripsState(
      trips: [for (final t in state.trips) t.id == id ? f(t) : t],
      loaded: true,
    );
  }

  /// Run every due daily lookup, one after another. Cheap when nothing is
  /// due (no network). Each trip searches at most once per day.
  Future<void> runDue() async {
    if (_running) return;
    _running = true;
    try {
      await ready;
      final library = ref.read(libraryProvider.notifier);
      await library.ready;
      for (final trip in List<RecurringTrip>.from(state.trips)) {
        final now = DateTime.now();
        final dep = RecurringTrips.dueLookup(
          trip,
          now,
          ref.read(libraryProvider).journeys,
        );
        if (dep == null) continue;
        await _lookup(trip, dep);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _lookup(RecurringTrip trip, DateTime dep) async {
    final from = trip.template.origin;
    final to = trip.template.destination;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (from == null || to == null) return;
    try {
      final party = ref.read(settingsProvider).searchParty;
      final result = await ref
          .read(vendoServiceProvider)
          .searchJourneys(
            fromLocationId: from.vendoLocationId,
            toLocationId: to.vendoLocationId,
            // A little before: the backend returns connections from this
            // time on, the wanted run must be in the window.
            dateTime: dep.subtract(const Duration(minutes: 2)),
            firstClass: party.firstClass,
            reisende: party.toReisendeJson(),
            deutschlandTicket: party.deutschlandTicket,
          );
      final found = RecurringTrips.match(trip, result.journeys, dep);
      if (found != null) {
        await ref.read(libraryProvider.notifier).addJourney(found);
      }
      _replace(
        trip.id,
        (t) => t.copyWith(
          lookupDate: RecurringTrips.dayKey(dep),
          lookupFound: found != null,
          lookupAtMs: now,
        ),
      );
      AppLog.log(
        'recurring lookup ${found != null ? 'found' : 'not found'} '
        '(${result.journeys.length} results)',
        tag: 'recurring',
      );
    } catch (e) {
      _replace(trip.id, (t) => t.copyWith(lookupAtMs: now));
      AppLog.log('recurring lookup failed ($e)', tag: 'recurring');
    }
    await _save();
  }
}

final recurringTripsProvider =
    NotifierProvider<RecurringTripsNotifier, RecurringTripsState>(
      RecurringTripsNotifier.new,
    );
