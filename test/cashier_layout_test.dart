import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/receptionist/cashier_view.dart';

void main() {
  testWidgets('reception can identify the bill and act on phone and desktop', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var taps = 0;
    for (final width in [360.0, 1280.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CashierInvoiceCard(
              bill: const {
                'full_name': 'Synthetic Patient',
                'invoice_number': 'INV-42',
                'medical_record_number': 'MR-001',
                'total': 100,
                'balance': 60,
                'collected': 40,
                'status': 'partially_paid',
              },
              onOpen: () => taps++,
            ),
          ),
        ),
      );
      expect(find.textContaining('MR-001'), findsOneWidget);
      expect(find.textContaining('Balance Rs. 60'), findsOneWidget);
      await tester.tap(find.text('Manage bill'));
      expect(tester.takeException(), isNull);
    }
    expect(taps, 2);
  });
}
