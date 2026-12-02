import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/auth_repository.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/main.dart';

void main() {
  testWidgets('missing Supabase configuration shows setup instructions', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SupabaseConfigurationRequiredApp());

    expect(find.text('Supabase setup required'), findsOneWidget);
    expect(find.textContaining('SUPABASE_URL'), findsOneWidget);
    expect(find.textContaining('service-role key'), findsOneWidget);
  });

  test('clinical staff role names are recognized for routing', () {
    expect(UserRoleLabel.parse('nurse'), UserRole.nurse);
    expect(UserRoleLabel.parse('head_nurse'), UserRole.headNurse);
    expect(UserRoleLabel.parse('medical_officer'), UserRole.medicalOfficer);
  });

  testWidgets(
    'authenticated first-login account is gated for password change',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const HospitalManagementApp(authGateway: _FakeAuthGateway()),
      );
      await tester.pumpAndSettle();

      expect(find.text('AL-HAQ HMS'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(0), 'admin');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'temporary-test-value',
      );
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(
        find.text('A password change is required before accessing the HMS.'),
        findsOneWidget,
      );
    },
  );
}

class _FakeAuthGateway implements AuthGateway {
  const _FakeAuthGateway();

  @override
  Future<AppResult<StaffProfile?>> restoreSession() async =>
      const AppSuccess(null);

  @override
  Future<AppResult<StaffProfile>> signIn(
    String username,
    String password,
  ) async => const AppSuccess(
    StaffProfile(
      id: 'test-admin-id',
      username: 'admin',
      fullName: 'Test Admin',
      role: UserRole.administrator,
      mustChangePassword: true,
    ),
  );

  @override
  Future<AppResult<void>> changeOwnPassword(String password) async =>
      const AppSuccess(null);

  @override
  Future<AppResult<void>> signOut() async => const AppSuccess(null);
}
