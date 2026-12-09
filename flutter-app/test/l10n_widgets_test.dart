import 'package:besser_bahn/l10n/l10n.dart';
import 'package:besser_bahn/utils/arrival_buffer.dart';
import 'package:besser_bahn/widgets/price_comparison.dart';
import 'package:besser_bahn/widgets/recurring_trip_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// English for widgets/, utils/, router/, home/, theme/ (#125).
void main() {
  tearDown(() => L10n.apply(AppLanguage.de));

  test('recurring-trip texts and buffer labels switch to English', () {
    L10n.apply(AppLanguage.de);
    expect(RecurringTexts.sheetTitle, 'Reise wiederholen');
    expect(RecurringTexts.minutes(15), '15 Min');
    expect(bufferLabel(const Duration(minutes: 9)), '9 min Puffer');

    L10n.apply(AppLanguage.en);
    expect(RecurringTexts.sheetTitle, 'Repeat journey');
    expect(RecurringTexts.minutes(15), '15 min');
    expect(bufferLabel(const Duration(minutes: 9)), isNot(contains('Puffer')));
  });

  testWidgets('price comparison shows English labels', (tester) async {
    L10n.apply(AppLanguage.en);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PriceComparison(directPrice: 50, splitPrice: 40, savings: 10),
        ),
      ),
    );
    expect(find.text('Direct price:'), findsOneWidget);
    expect(find.text('You save:'), findsOneWidget);
    expect(find.text('Direktpreis:'), findsNothing);
  });
}
