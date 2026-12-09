import 'package:besser_bahn/l10n/l10n.dart';
import 'package:besser_bahn/models/departure.dart' show TransitLine;
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/library_models.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/services/trip_reminder_scheduler.dart';
import 'package:besser_bahn/services/trip_widget_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// English for notifications and the home-screen widget (#125).

const _muc = Station(id: '8000261', name: 'München Hbf');
const _ing = Station(id: '8000183', name: 'Ingolstadt Hbf');
const _re1 = TransitLine(
  name: 'RE 1',
  fahrtNr: '4001',
  productName: 'RE',
  product: 'regional',
);

DateTime _at(int h, int m) => DateTime(2026, 12, 9, h, m);

final _journey = Journey(
  legs: [
    JourneyLeg(
      tripId: 'zl-re1',
      origin: _muc,
      destination: _ing,
      departure: _at(17, 4),
      plannedDeparture: _at(17, 4),
      departurePlatform: '24',
      arrival: _at(17, 52),
      plannedArrival: _at(17, 52),
      line: _re1,
    ),
  ],
);

List<TripReminder> _plan() => TripReminderScheduler.plan(
  [SavedJourney(journey: _journey, savedAtMs: 0)],
  leadMinutes: 15,
  departureReminders: true,
  transferAlerts: true,
  arrivalAlert: true,
  arrivalAlarmSound: false,
  now: _at(16, 40),
  alreadyFired: const {},
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE');
    await initializeDateFormatting('en_GB');
  });
  tearDown(() => L10n.apply(AppLanguage.de));

  test('trip reminders are English when the app is English', () {
    L10n.apply(AppLanguage.en);
    final pings = _plan();
    final lead = pings.firstWhere((r) => r.title.startsWith('In 15 min'));
    expect(lead.title, 'In 15 min: RE 1');
    expect(lead.body, 'from München Hbf at 17:04 · Platform 24. Get ready.');
    final board = pings.firstWhere((r) => r.title.startsWith('Departing'));
    expect(board.title, 'Departing soon: RE 1');
    final exit = pings.firstWhere((r) => r.title.startsWith('Get off'));
    expect(exit.title, 'Get off soon: Ingolstadt Hbf');
  });

  test('trip reminders stay German by default', () {
    final pings = _plan();
    expect(pings.map((r) => r.title), contains('Gleich Abfahrt: RE 1'));
  });

  test('the widget snapshot carries English labels and native words', () {
    L10n.apply(AppLanguage.en);
    final phases = TripWidgetSnapshot.phasesFor(_journey);
    expect(phases.map((p) => p['label']), [
      'Departure',
      'Arrival Ingolstadt Hbf',
    ]);
    final snap = TripWidgetSnapshot.build(
      journeys: [SavedJourney(journey: _journey, savedAtMs: 0)],
      now: _at(16, 40),
    );
    final words = snap['words']! as Map<String, String>;
    expect(words['onTime'], 'on time');
    expect(words['minutes'], '%d min');
    expect(words['empty'], 'No upcoming journey');
  });
}
