import 'package:besser_bahn/core/ticket_import/ticket_text_parser.dart';
import 'package:besser_bahn/widgets/add_ticket_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _open(WidgetTester tester, TicketImportData data) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAddTicketDialog(
                context,
                prefill: data,
                source: 'der PDF',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an imported ticket fills both fields and asks to check (#61)', (
    tester,
  ) async {
    await _open(
      tester,
      parseTicketText('Reisende: Max Mustermann\nAuftragsnummer: 552013450398'),
    );
    expect(find.widgetWithText(TextField, '552013450398'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Mustermann'), findsOneWidget);
    expect(find.textContaining('Aus der PDF erkannt'), findsOneWidget);
    expect(find.textContaining('Max Mustermann'), findsOneWidget);
    // Nothing is sent before the rider taps "Hinzufügen".
    expect(find.text('Hinzufügen'), findsOneWidget);
  });

  testWidgets('a missing surname is named, not guessed', (tester) async {
    await _open(tester, parseTicketText('Auftragsnummer: 552013450398'));
    expect(find.textContaining('den Nachnamen nicht gefunden'), findsOneWidget);
  });
}
