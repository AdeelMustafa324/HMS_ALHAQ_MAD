import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/auth_repository.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/main.dart';
import 'package:flutter_application_1/receptionist/token_queue_view.dart';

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

  test(
    'token queue includes only active visits on the hospital-local date',
    () {
      final rows = [
        {
          'encounter_type': 'opd',
          'status': 'waiting',
          'started_at': '2026-12-07T00:30:00+05:00',
        },
        {
          'encounter_type': 'emergency',
          'status': 'in_consultation',
          'started_at': '2026-12-06T23:59:00+05:00',
        },
        {
          'encounter_type': 'opd',
          'status': 'completed',
          'started_at': '2026-12-07T08:00:00+05:00',
        },
        {
          'encounter_type': 'inpatient',
          'status': 'waiting',
          'started_at': '2026-12-07T08:00:00+05:00',
        },
      ];

      final active = activeTokenEncountersForToday(
        rows,
        now: DateTime.utc(2026, 12, 7, 10),
      );

      expect(active, hasLength(1));
      expect(active.single['status'], 'waiting');
    },
  );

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
