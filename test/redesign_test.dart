import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/main.dart';

void main() {
  test('roles array and authoritative password metadata', () {
    final p = StaffProfile.fromJson(
      {
        'id': 'test',
        'username': 'staff',
        'full_name': 'Staff',
        'status': 'active',
        'roles': ['nurse', 'head_nurse'],
        'must_change_password': false,
      },
      appMetadata: {'must_change_password': true},
    );
    expect(p.roles, [UserRole.nurse, UserRole.headNurse]);
    expect(p.mustChangePassword, isTrue);
    expect(
      () => StaffProfile.fromJson({
        'status': 'inactive',
        'roles': ['admin'],
      }),
      throwsFormatException,
    );
    expect(
      () => StaffProfile.fromJson({
        'status': 'active',
        'roles': ['consultant'],
      }),
      throwsFormatException,
    );
  });
  test('canonical identity and decimal validation', () {
    const phone = FormFieldSpec('phone', 'Phone', kind: 'phone');
    expect(normalizeField(phone, '0300-1234567'), '+923001234567');
    expect(validateField(phone, '1234'), isNotNull);
    expect(
      validateField(
        const FormFieldSpec('amount', 'Amount', kind: 'money'),
        '12.345',
      ),
      isNotNull,
    );
    expect(
      validateField(
        const FormFieldSpec('date', 'Date', kind: 'date'),
        '2026-02-30',
      ),
      isNotNull,
    );
  });
  test(
    'all roles have separate navigation and excluded features stay absent',
    () {
      for (final role in UserRole.values) {
        final pages = pagesFor(role);
        expect(
          pages.map((p) => p.title),
          containsAll(['Messages', 'Notifications']),
        );
        expect(
          pages.any(
            (p) => p.title.contains('Insurance') || p.title.contains('Refund'),
          ),
          isFalse,
        );
      }
      expect(
        pagesFor(UserRole.headNurse).map((p) => p.title),
        contains('Nurse Assignment'),
      );
      expect(
        pagesFor(UserRole.billing).map((p) => p.title),
        contains('Invoices'),
      );
    },
  );
  for (final size in [const Size(390, 844), const Size(1440, 1000)]) {
    testWidgets('disconnected preview works at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const SupabaseConfigurationRequiredApp());
      await tester.tap(find.text('Preview workspaces'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Preview mode'), findsOneWidget);
      expect(find.text('No records yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
