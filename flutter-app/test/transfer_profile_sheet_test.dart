import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:besser_bahn/models/transfer_profile.dart';
import 'package:besser_bahn/providers/settings_provider.dart';
import 'package:besser_bahn/screens/settings/settings_screen.dart';

/// #132: on a small phone with the 3-button navigation bar the transfer
/// profile sheet cut off the last options ("Mit Fahrrad").
void main() {
  testWidgets('every transfer profile is reachable above a 3-button nav bar', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showTransferProfilePicker(
                    context,
                    ref,
                    ref.read(settingsProvider),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final last = find.textContaining(TransferProfile.values.last.label);
    await tester.dragUntilVisible(
      last,
      find.byType(SingleChildScrollView),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    // A real tap: a clipped or covered tile would not receive it.
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).transferProfile,
      TransferProfile.values.last,
    );
  });
}
