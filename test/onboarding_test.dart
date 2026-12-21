import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/main.dart';
import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/auth_repository.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/workspace/workspace_controller.dart';

class Account implements AuthGateway {
  bool done = false, loggedOut = false;
  StaffProfile? restored;
  bool offline = false;
  int logoutCount = 0;
  @override
  Future<AppResult<StaffProfile?>> restoreSession() async =>
      AppSuccess(restored);
  @override
  Future<AppResult<StaffProfile>> signIn(
    String username,
    String password,
  ) async => const AppSuccess(
    StaffProfile(
      id: 'id',
      username: 'fixture',
      fullName: '',
      roles: [],
      mustChangePassword: true,
    ),
  );
  @override
  Future<AppResult<void>> completeFirstLogin(
    String username,
    String password,
  ) async {
    done = username == 'new.name';
    return const AppSuccess(null);
  }

  @override
  Future<AppResult<void>> changeOwnPassword(String password) async =>
      const AppSuccess(null);
  @override
  Future<AppResult<void>> signOut() async {
    logoutCount++;
    if (offline) {
      return const AppFailure(
        'Unable to confirm sign-out. Check your connection.',
      );
    }
    loggedOut = true;
    return const AppSuccess(null);
  }
}

class AdminGateway implements DataGateway {
  @override
  bool get connected => true;
  @override
  Future<AppResult<void>> staff(
    String action,
    Map<String, dynamic> payload,
  ) async {
    expect(action, 'create-staff');
    expect(payload.containsKey('password'), false);
    return const IssuedCredentials('fixture', 'synthetic');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final action in ['Log out', 'Change password', 'Complete setup']) {
    testWidgets(
      '$action closes the workspace and reports session cleanup failure',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final auth = Account()
          ..offline = true
          ..restored = StaffProfile(
            id: 'id',
            username: 'fixture',
            fullName: 'Fixture',
            roles: const [UserRole.billing],
            mustChangePassword: action == 'Complete setup',
          );
        await tester.pumpWidget(HospitalManagementApp(authGateway: auth));
        await tester.pumpAndSettle();
        if (action == 'Complete setup') {
          final fields = find.byType(TextFormField);
          await tester.enterText(fields.first, 'new.name');
          await tester.enterText(fields.at(1), 'replacement');
          await tester.enterText(fields.last, 'replacement');
        }
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        if (action == 'Change password') {
          final inputs = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          );
          await tester.enterText(inputs.first, 'replacement');
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
          expect(find.text('Passwords do not match'), findsOneWidget);
          expect(auth.logoutCount, 0);
          await tester.enterText(inputs.last, 'replacement');
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
        }
        expect(auth.logoutCount, 1);
        expect(
          find.textContaining('Unable to confirm sign-out'),
          findsOneWidget,
        );
        expect(find.textContaining('Account ready'), findsNothing);
        expect(find.text('Sign in'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'username sign-in, setup rules, mismatch and signed-out success',
    (tester) async {
      final auth = Account();
      await tester.pumpWidget(HospitalManagementApp(authGateway: auth));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.first, 'fixture');
      await tester.enterText(fields.last, 'synthetic');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reserved names'), findsOneWidget);
      await tester.enterText(fields.first, 'New.Name');
      await tester.enterText(fields.at(1), 'replacement');
      await tester.enterText(fields.last, 'mismatch');
      await tester.ensureVisible(find.text('Complete setup'));
      await tester.tap(find.text('Complete setup'));
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(auth.done, false);
      await tester.enterText(fields.last, 'replacement');
      await tester.ensureVisible(find.text('Complete setup'));
      await tester.tap(find.text('Complete setup'));
      await tester.pumpAndSettle();
      expect(auth.done && auth.loggedOut, true);
      expect(
        find.text(
          'Account ready. Sign in with your new username and password.',
        ),
        findsOneWidget,
      );
    },
  );
  testWidgets('admin issues and copies credentials once', (tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = WorkspaceController(AdminGateway());
    final action = pagesFor(UserRole.administrator)
        .firstWhere((p) => p.table == 'profiles')
        .actions
        .firstWhere((a) => a.command == 'create-staff');
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => WorkflowForm(
                  action: action,
                  controller: controller,
                  schema: 'security',
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Test Person');
    await tester.enterText(find.byType(TextFormField).at(1), 'fixture');
    await tester.tap(find.text('Receptionist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('One-time credentials'), findsOneWidget);
    for (final label in ['Username', 'One-time password']) {
      await tester.tap(find.byTooltip('Copy $label'));
      await tester.pump();
      expect(copied == (label == 'Username' ? 'fixture' : 'synthetic'), true);
    }
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('One-time credentials'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
