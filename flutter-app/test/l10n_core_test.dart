import 'package:besser_bahn/core/a11y_labels.dart';
import 'package:besser_bahn/core/backup.dart';
import 'package:besser_bahn/core/indoor_nav/indoor_route.dart';
import 'package:besser_bahn/core/offline_package.dart';
import 'package:besser_bahn/core/passenger_rights.dart';
import 'package:besser_bahn/core/recurring_trips.dart';
import 'package:besser_bahn/core/ticket_import/pdf_text.dart';
import 'package:besser_bahn/l10n/en.dart';
import 'package:besser_bahn/l10n/l10n.dart';
import 'package:besser_bahn/models/bahnbonus.dart';
import 'package:besser_bahn/models/journey.dart';
import 'package:besser_bahn/models/reisende.dart';
import 'package:besser_bahn/models/split_ticket.dart';
import 'package:besser_bahn/models/traewelling_models.dart';
import 'package:besser_bahn/models/transfer_profile.dart';
import 'package:besser_bahn/providers/journey_search_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// English for core/, models/ and providers/ (#125).
void main() {
  tearDown(() => L10n.apply(AppLanguage.de));

  test('spoken labels switch to English', () {
    L10n.apply(AppLanguage.de);
    expect(spokenDuration(80), '1 Stunde 20 Minuten');
    expect(spokenEuro(39.99), '39,99 Euro');
    L10n.apply(AppLanguage.en);
    expect(spokenDuration(80), '1 hour 20 minutes');
    expect(spokenDelay(300), '5 minutes delay');
    expect(spokenPlatform('5', '7'), 'Platform 5, changed from platform 7');
    expect(spokenEuro(39.99), '39.99 euros');
  });

  test('models, rights and helpers speak English', () {
    L10n.apply(AppLanguage.en);
    expect(OccupancyLevel.high.expectedLabel, 'High occupancy expected');
    expect(Reduction.bc50_2.label, 'BahnCard 50 · 2nd cl.');
    expect(TravelerType.familienkind.fullLabel, 'Child · 6–14 years');
    expect(const SearchParty().summary, contains('cl.'));
    expect(RecurringTrips.patternLabel({1, 2, 3, 4, 5}), 'Weekdays');
    expect(RecurringTrips.patternLabel({3}), 'Every Wednesday');
    expect(levelLabel('BASEMENT_FLOOR_2'), 'Level −2');
    expect(offlineAgeLabel(const Duration(hours: 3)), '3 h ago');
    expect(FareKind.hinUndRueck.label, 'Return ticket');
    expect(PassengerRights.disclaimer, contains('legal advice'));
    expect(
      const BackupError('Die Sicherung ist beschädigt.').message,
      'The backup is damaged.',
    );
    expect(
      const PdfTextException('Das ist keine PDF-Datei.').message,
      'This is not a PDF file.',
    );
  });

  test('every enum label and fixed message has an English entry', () {
    final keys = <String>[
      for (final t in TravelerType.values) ...[t.labelDe, t.ageBandDe],
      for (final r in Reduction.values) r.labelDe,
      for (final s in SbaOption.values) s.labelDe,
      for (final b in BahnCardType.values) b.labelDe,
      for (final l in BbLevel.values) l.labelDe,
      for (final v in TrwlVisibility.values) v.labelDe,
      for (final p in TransferProfile.values) ...[p.labelDe, p.hintDe],
      for (final c in ProductCategory.values) c.labelDe,
    ].where((k) => k.isNotEmpty);
    final missing = [
      for (final k in keys)
        if (!en.containsKey(k)) k,
    ];
    expect(missing, isEmpty);
  });
}
