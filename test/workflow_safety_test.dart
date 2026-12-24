import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/setup_choices.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/workspace/workspace_controller.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart';

typedef Loader = Future<AppResult<List<HmsRecord>>> Function(
  String table,
  int offset,
);

class FakeGateway implements DataGateway {
  FakeGateway(this.loader);
  final Loader loader;
  final calls = <Map<String, dynamic>>[];
  @override
  bool get connected => true;
  @override
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) => loader(table, offset);
  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    calls.add(Map.of(payload));
    return const AppFailure('Connection interrupted. Retry.');
  }

  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      command('security', action, payload);
}

void main() {
  test('department edits check active services on every page', () async {
    final department = HmsRecord({
      'id': 'a',
      'status': 'active',
      'department_type': 'laboratory',
    });
    final gateway = FakeGateway((table, offset) async {
      if (table == 'wards') return const AppSuccess([]);
      expect(table, 'services');
      return AppSuccess(
        offset == 0
            ? List.filled(50, HmsRecord({'type': 'other'}))
            : [
                HmsRecord({'type': 'lab'}),
              ],
      );
    });
    Future<String?> check(String type, String status) => checkSetup(
      gateway,
      'save_department',
      {'department_type': type, 'status': status},
      department,
    );
    expect(await check('support', 'active'), contains('services'));
    expect(await check('laboratory', 'inactive'), contains('services'));
    expect(await check('laboratory', 'active'), isNull);
  });

  test('scheduled dose initializes in Karachi and rejects invalid seconds', () {
    const field = FormFieldSpec(
      'scheduled_at',
      'Scheduled time',
      kind: 'datetime',
    );
    final initial = initialFieldText(field, '2026-12-15T06:30:00.000Z');
    expect(initial, '2026-12-15 11:30:00');
    expect(validateField(field, initial), isNull);
    expect(normalizeField(field, initial), '2026-12-15T11:30:00+05:00');
    expect(validateField(field, '2026-12-15 11:30:99'), isNotNull);
  });

  test('queue ordering prioritizes emergencies and pins critical alerts', () {
    expect(recordOrdering('encounter_board').take(2), [
      ('queue_rank', true),
      ('priority_rank', true),
    ]);
    expect(recordOrdering('notification_board').first, (
      'critical_pending',
      false,
    ));
    expect(recordOrdering('payment_allocations'), [
      ('payment_id', true),
      ('invoice_id', true),
    ]);
  });

  test('switching pages discards an older response', () async {
    final oldPage = Completer<AppResult<List<HmsRecord>>>();
    final gateway = FakeGateway(
      (table, offset) async => table == 'old'
          ? oldPage.future
          : AppSuccess([
              HmsRecord({'id': 'new'}),
            ]),
    );
    final controller = WorkspaceController(gateway);
    final pending = controller.load('patient', 'old');
    await controller.load('patient', 'new');
    oldPage.complete(
      AppSuccess([
        HmsRecord({'id': 'old'}),
      ]),
    );
    await pending;
    expect(controller.rows.single.id, 'new');
    controller.dispose();
  });

  testWidgets(
    'verification rejects a partial snapshot and reloads all 51 components together',
    (tester) async {
      var failSecondPage = true;
      final offsets = <int>[];
      final gateway = FakeGateway((table, offset) async {
        expect(table, 'review_snapshot');
        offsets.add(offset);
        return AppSuccess([
          HmsRecord({
            'id': 'report',
            'status': 'draft',
            'review_revision': 8,
            'complete': true,
            'entered_by': 'author',
            'full_name': 'Synthetic Patient',
            'mr_number': 'MR-Test',
            'version_number': 1,
            'test_definition': {
              'components': List.generate(51, (i) => {'code': 'C$i'}),
            },
            'components': List.generate(
              failSecondPage ? 50 : 51,
              (i) => {
                'id': 'value-$i',
                'result_id': 'report',
                'component_code': 'C$i',
                'component_name': 'Component $i',
                'value': '1',
              },
            ),
          }),
        ]);
      });
      final controller = WorkspaceController(gateway);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkflowForm(
              action: const WorkAction(
                'Verify result',
                'verify_result',
                confirm: true,
              ),
              schema: 'laboratory',
              controller: controller,
              record: HmsRecord({'id': 'report'}),
            ),
          ),
        ),
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('The report is incomplete'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      failSecondPage = false;
      await tester.tap(find.text('Retry values'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      expect(offsets, [0, 0]);
      expect(find.text('Component 50 · C50'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('retry keeps the same request identity after ambiguous failure', (
    tester,
  ) async {
    final gateway = FakeGateway((table, offset) async => const AppSuccess([]));
    final controller = WorkspaceController(gateway);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkflowForm(
            action: const WorkAction('Call patient', 'call'),
            schema: 'patient',
            controller: controller,
            record: HmsRecord({'id': 'encounter'}),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Call patient'));
    await tester.pumpAndSettle();
    expect(find.text('Connection interrupted. Retry.'), findsOneWidget);
    await tester.tap(find.text('Call patient'));
    await tester.pumpAndSettle();
    expect(gateway.calls, hasLength(2));
    expect(gateway.calls[0]['request_id'], gateway.calls[1]['request_id']);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  for (final size in [const Size(390, 844), const Size(1440, 1000)]) {
    testWidgets('all role workspaces render at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final role in UserRole.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: WorkspaceShell(
              key: ValueKey(role),
              preview: true,
              onLogout: () {},
              profile: StaffProfile(
                id: 'preview',
                username: 'preview',
                fullName: 'Preview',
                roles: [role],
                mustChangePassword: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No records yet'), findsOneWidget, reason: role.label);
        expect(tester.takeException(), isNull, reason: role.label);
      }
    });
  }
}
