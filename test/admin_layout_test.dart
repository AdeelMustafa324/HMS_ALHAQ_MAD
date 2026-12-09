import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/admin/core/widgets/admin_widgets.dart';
import 'package:flutter_application_1/admin/pages/admin_pages.dart';
import 'package:flutter_application_1/admin/pages/admin_shell.dart';

void main() {
  testWidgets('dashboard adapts its cards and closes mobile navigation', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var route = '/admin';
    for (final width in [1440.0, 1024.0, 390.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: AdminShell(
            selectedRoute: route,
            adminName: 'Administrator',
            onNavigate: (value) => route = value,
            child: const DashboardPage(
              stats: null,
              consultantLoad: [],
              officerLoad: [],
              activities: [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cards = find.byType(StatCard);
      expect(cards, findsNWidgets(4));
      final first = tester.getTopLeft(cards.at(0));
      final second = tester.getTopLeft(cards.at(1));
      if (width < 800) {
        expect(second.dy, greaterThan(first.dy));
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rooms'));
        await tester.pumpAndSettle();
        expect(route, '/admin/rooms');
        expect(find.byType(Drawer), findsNothing);
      } else {
        expect(second.dy, first.dy);
        expect(tester.getTopLeft(cards.at(3)).dy == first.dy, width == 1440);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('staff role markers fit within expandable table rows', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDataTable(
            columns: const ['Role'],
            rows: [
              DataRow(
                cells: [
                  DataCell(
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: const [
                        StatusChip(label: 'consultant'),
                        StatusChip(label: 'No doctor profile'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('No doctor profile'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
