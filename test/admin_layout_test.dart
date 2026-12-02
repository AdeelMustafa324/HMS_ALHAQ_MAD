import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/admin/core/widgets/admin_widgets.dart';

void main() {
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
