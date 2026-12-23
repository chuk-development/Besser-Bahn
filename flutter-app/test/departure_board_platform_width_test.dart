import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:besser_bahn/models/departure.dart';
import 'package:besser_bahn/models/station.dart';
import 'package:besser_bahn/screens/departure_board/departure_board_screen.dart';

Departure _dep(String platform, {String? planned}) => Departure(
  tripId: platform,
  stop: const Station(id: '8002549', name: 'Hamburg Hbf'),
  plannedWhen: DateTime(2026, 12, 17, 11, 33),
  when: DateTime(2026, 12, 17, 11, 45),
  delay: 720,
  platform: platform,
  plannedPlatform: planned ?? platform,
  direction: 'Lüneburg',
  line: const TransitLine(
    name: 'RB31',
    fahrtNr: '1',
    productName: 'RB',
    product: 'regional',
  ),
  cancelled: false,
  remarks: const [],
  via: const ['Hamburg-Harburg', 'Meckelfeld', 'Maschen', 'Stelle'],
);

void main() {
  testWidgets('long and changed platforms fit, right edges line up', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              DepartureTile(departure: _dep('8'), onTap: () {}),
              DepartureTile(departure: _dep('13A-C'), onTap: () {}),
              DepartureTile(
                departure: _dep('13D-F', planned: '14A-C'),
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final right = tester.getTopRight(find.text('8')).dx;
    expect(tester.getTopRight(find.text('13A-C')).dx, right);
    expect(tester.getTopRight(find.text('13D-F')).dx, right);
  });
}
