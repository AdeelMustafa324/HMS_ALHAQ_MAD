import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/admin/pages/ward_setup_form.dart';

void main() {
  testWidgets('General ward bed count is limited to 1 through 50', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const WardSetupForm(),
              ),
              child: const Text('Open setup'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open setup'));
    await tester.pumpAndSettle();

    final nameField = find.byType(TextFormField).at(0);
    final bedsField = find.byType(TextFormField).at(1);
    await tester.enterText(nameField, 'General Ward');
    await tester.enterText(bedsField, '51');
    await tester.tap(find.text('Create Ward'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a whole number from 1 to 50'), findsOneWidget);
    expect(find.byType(WardSetupForm), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
