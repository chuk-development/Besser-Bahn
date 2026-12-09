import 'package:besser_bahn/l10n/l10n.dart';
import 'package:besser_bahn/models/transfer_profile.dart';
import 'package:besser_bahn/models/traewelling_models.dart';
import 'package:besser_bahn/screens/onboarding/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// English for the account area: Profil, settings, onboarding, Träwelling (#125).
void main() {
  tearDown(() => L10n.apply(AppLanguage.de));

  testWidgets('onboarding shows English when English is picked', (
    tester,
  ) async {
    L10n.apply(AppLanguage.en);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: OnboardingScreen())),
    );
    expect(find.text('Welcome to Besser Bahn'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Willkommen bei Besser Bahn'), findsNothing);
  });

  test('model labels the settings pass through tr() have English', () {
    L10n.apply(AppLanguage.en);
    for (final p in TransferProfile.values) {
      // 'Normal' is the same word in both languages.
      // The labels translate themselves now (`labelDe` → `label`).
      if (p != TransferProfile.normal) expect(p.label, isNot(p.labelDe));
      expect(p.hint, isNot(p.hintDe));
    }
    for (final v in TrwlVisibility.values) {
      expect(v.label, isNot(v.labelDe));
    }
    expect(tr('Auftrag {number}', {'number': '123'}), 'Order 123');
    L10n.apply(AppLanguage.de);
    expect(tr('Auftrag {number}', {'number': '123'}), 'Auftrag 123');
  });
}
