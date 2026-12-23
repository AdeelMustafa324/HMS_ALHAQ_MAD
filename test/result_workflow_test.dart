import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/lab_report.dart';
import 'package:flutter_application_1/workspace/record_widgets.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/workspace/workspace_controller.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart';

typedef _Rows = AppResult<List<HmsRecord>>;

HmsRecord _report(int revision, {String status = 'draft'}) => HmsRecord({
  'id': 'report',
  'encounter_id': 'visit',
  'full_name': 'Fictional Patient',
  'mr_number': 'MR-SIM',
  'entered_by': 'author',
  'status': status,
  'version_number': 1,
  'review_revision': revision,
  'complete': true,
  'test_name': 'Training',
  'test_definition': {
    'approved': true,
    'components': [
      {'code': 'TR'},
    ],
  },
  'components': [
    {
      'component_name': 'Training value',
      'component_code': 'TR',
      'result_id': 'report',
      'value': revision == 7 ? '246' : '81',
      'unit': 'units',
      if (revision > 7) ...{
        'flag': 'critical_low',
        'override_reason': 'Fictional override',
      },
    },
  ],
});

_Rows _counts(int critical) => AppSuccess([
  HmsRecord({'unread': 0, 'critical': critical}),
]);

class _Gateway implements DataGateway {
  final writes = <Map<String, dynamic>>[];
  final reads = <Map<String, dynamic>>[];
  Future<_Rows> Function(String table)? load;
  String? failure;
  Completer<void>? hold;
  @override
  bool get connected => true;
  @override
  Future<_Rows> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async {
    reads.add({'schema': schema, 'table': table, ...filters});
    if (load != null) return load!(table);
    return const AppSuccess([]);
  }

  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    writes.add({'schema': schema, 'action': action, ...payload});
    if (hold != null) await hold!.future;
    if (failure != null) return AppFailure(failure!);
    return CommandSaved('report');
  }

  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      throw UnimplementedError();
}

void _phone(WidgetTester t) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(320, 640);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
}

Future<void> _press(WidgetTester t, String text) async {
  final target = find.text(text).last;
  await t.ensureVisible(target);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _form(
  WidgetTester t,
  _Gateway gateway,
  WorkAction action, {
  String schema = 'laboratory',
  HmsRecord? row,
}) async {
  _phone(t);
  final controller = WorkspaceController(gateway);
  addTearDown(controller.dispose);
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => WorkflowForm(
                action: action,
                schema: schema,
                controller: controller,
                record: row ?? _report(1),
                draftOwner: 'verifier',
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await _press(t, 'Open');
}

Future<void> _shell(
  WidgetTester t,
  _Gateway gateway, {
  double scale = 1,
}) async {
  _phone(t);
  await t.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: WorkspaceShell(
        gateway: gateway,
        profile: const StaffProfile(
          id: 'doctor',
          username: 'doctor',
          fullName: 'Training doctor',
          roles: [UserRole.doctor],
          mustChangePassword: false,
        ),
        onLogout: () {},
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test('U05 logs a new state once, without including staff-entered text', () {
    final log = <String>[];
    final previous = debugPrint;
    addTearDown(() => debugPrint = previous);
    debugPrint = (message, {wrapWidth}) => log.add(message ?? '');
    for (final key in ['status', 'queue_status']) {
      expect(staffValue(key, 'awaiting_final_check'), 'Awaiting Final Check');
    }
    expect(staffValue('message', 'do_not_share'), 'do_not_share');
    expect(staffValue('status', 'admission_approved'), 'Admission Approved');
    expect(log, ['Unmapped workflow state: awaiting_final_check']);
  });

  test('U05 controlled labels retain clinical abbreviations and leave free text alone', () {
    for (final role in UserRole.values) {
      for (final page in pagesFor(role)) {
        for (final action in page.actions) {
          for (final code in [
            ...action.states,
            ...action.fields.expand((f) => f.options),
          ]) {
            expect(humanLabel(code), isNot(contains('_')), reason: page.title);
          }
        }
      }
    }
    expect(staffValue('status', 'future_status'), 'Future Status');
    expect(staffValue('content', 'eGFR_check'), 'eGFR_check');
    expect(staffValue('allergy_status', 'none_known'), 'No known allergies');
    expect(staffValue('order_type', 'nursing_task'), 'Nursing Task');
    expect(staffValue('priority', 'stat'), 'STAT');
    expect(staffValue('type', 'ipd'), 'IPD');
  });

  test('U06 picker distinguishes people from visits and converts midnight in Karachi', () {
    final row = HmsRecord({
      'full_name': 'Example Patient',
      'mr_number': 'MR-123',
      'type': 'opd',
      'department_name': 'Medicine',
      'token_number': 7,
      'status': 'open',
      'created_at': '2026-05-01T14:11:00.000Z',
      'started_at': '2026-05-01T19:01:07.123+00:00',
    });
    expect(pickerSummary('patient.patients', row), 'MR-123');
    final summary = pickerSummary('patient.encounter_board', row);
    expect(summary, contains('Medicine / OPD'));
    expect(summary, contains('Token 7 / Visit 2026-05-02 00:01 Karachi'));
    expect(summary, isNot(contains('T19:')));
    expect(selectionLabel(row), 'Example Patient / MR-123');
  });

  for (final admission in [false, true]) {
    final kind = admission ? 'Admission awaiting a bed' : 'Patient';
    testWidgets('U06 $kind picker at 320 px keeps MR and hides raw metadata', (
      t,
    ) async {
      final gateway = _Gateway();
      final row = HmsRecord({
        'id': 'selected',
        'full_name': 'Example Patient',
        'display_name': 'Example Patient 2026-05-01T19:01:07.123+00:00',
        'mr_number': 'MR-345',
        'created_at': '2026-05-01T19:01:07.123+00:00',
        if (admission) ...{
          'type': 'ipd',
          'status': 'admitted',
          'approved_at': '2026-05-01T19:01:07.123+00:00',
          'token_number': 5,
          'department_name': 'Medicine',
          'expected_ward_type': 'icu',
          'admission_urgency': 'urgent',
        },
      });
      gateway.load = (table) async => AppSuccess([row]);
      final page = admission ? allocationsPage : visitPage;
      await _form(
        t,
        gateway,
        page.actions.first,
        schema: page.schema,
        row: HmsRecord({}),
      );
      await t.tap(find.byTooltip('Choose $kind'));
      await t.pumpAndSettle();
      await t.tap(find.byType(TextField).last);
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(find.textContaining('MR-345'), findsOneWidget);
      expect(find.textContaining('T19:'), findsNothing);
      expect(find.textContaining('Token 5'), findsNothing);
      if (admission) {
        expect(find.textContaining('Medicine / ICU / Urgent'), findsOneWidget);
        expect(
          find.textContaining('Approved 2026-05-02 00:01 Karachi'),
          findsOneWidget,
        );
      }
      await t.tap(find.text('Example Patient'));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.text('Example Patient / MR-345'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'U06 visit picker keeps MR and Karachi time visible with the keyboard open',
    (t) async {
      final gateway = _Gateway();
      final visit = HmsRecord({
        'id': 'visit',
        'full_name': 'Example Patient',
        'mr_number': 'MR-123',
        'type': 'opd',
        'department_name': 'Medicine',
        'token_number': 7,
        'status': 'open',
        'started_at': '2026-05-01T19:01:07.123+00:00',
      });
      gateway.load = (_) async => AppSuccess([visit]);
      await _form(
        t,
        gateway,
        ordersPage.actions.first,
        schema: 'clinical',
        row: HmsRecord({}),
      );
      await t.tap(find.byTooltip('Choose Visit'));
      await t.pumpAndSettle();
      await t.tap(find.byType(TextField).last);
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(find.textContaining('MR-123 / Medicine'), findsOneWidget);
      expect(find.textContaining('00:01 Karachi'), findsOneWidget);
      expect(find.textContaining('.123+00'), findsNothing);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Example Patient'));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.textContaining('Example Patient / MR-123'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'U04 alerts are distinguishable by icon and semantics in high contrast',
    (t) async {
      _phone(t);
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const MediaQuery(
              data: MediaQueryData(
                highContrast: true,
                textScaler: TextScaler.linear(1.6),
              ),
              child: Scaffold(
                body: Wrap(
                  children: [
                    StatusChip('emergency'),
                    StatusChip('routine'),
                    StatusChip('overdue'),
                    StatusChip('scheduled'),
                    StatusChip('critical_high'),
                    StatusChip('known'),
                    StatusChip('maintenance'),
                    StatusChip('in service'),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        for (final label in [
          'Emergency',
          'Routine',
          'Overdue',
          'Scheduled',
          'Critical High',
          'Reported allergy',
          'Maintenance',
          'In service',
        ]) {
          expect(find.bySemanticsLabel(label), findsOneWidget);
        }
        expect(find.byIcon(Icons.emergency_outlined), findsOneWidget);
        expect(find.byIcon(Icons.alarm_on_outlined), findsOneWidget);
        expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
        expect(find.byIcon(Icons.build_outlined), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'U09 compact admission has one identity, a bed and no queue token',
    (t) async {
      const name = 'Fictional Patient With A Long Family Name';
      final gateway = _Gateway();
      gateway.load = (table) async => table == 'encounter_board'
          ? AppSuccess([
              HmsRecord({
                'id': 'stay',
                'full_name': name,
                'mr_number': 'MR-456',
                'type': 'ipd',
                'status': 'admitted',
                'bed_number': 'A7',
                'ward_name': 'West Ward',
                'priority': 'routine',
                'queue_status': 'waiting',
                'token_number': 9,
                'waiting_minutes': 72,
                'doctor_id': 'doctor',
              }),
            ])
          : _counts(0);
      await _shell(t, gateway, scale: 1.4);
      for (final width in [320.0, 360.0, 390.0]) {
        t.view.physicalSize = Size(width, 800);
        await t.pumpAndSettle();
        expect(find.text(name), findsOneWidget);
        expect(find.textContaining('MR-456'), findsOneWidget);
        expect(find.textContaining('Token 9'), findsNothing);
        expect(find.textContaining('Elapsed'), findsNothing);
        expect(find.textContaining('West Ward · Bed A7'), findsOneWidget);
        expect(find.bySemanticsLabel('Waiting'), findsNothing);
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'U04 U09 outpatient card and desktop row retain priority and patient identity',
    (t) async {
      const name = 'Example With A Very Long Family Name';
      final gateway = _Gateway();
      gateway.load = (table) async => table == 'encounter_board'
          ? AppSuccess([
              HmsRecord({
                'id': 'waiting',
                'full_name': name,
                'mr_number': 'MR-987',
                'type': 'opd',
                'status': 'open',
                'priority': 'emergency',
                'queue_status': 'waiting',
                'token_number': 3,
                'waiting_minutes': 12,
                'doctor_id': 'doctor',
              }),
            ])
          : _counts(0);
      await _shell(t, gateway, scale: 1.4);
      for (final width in [320.0, 360.0, 390.0, 1440.0]) {
        t.view.physicalSize = Size(width, 800);
        await t.pumpAndSettle();
        expect(find.text(name), findsOneWidget);
        expect(find.textContaining('MR-987'), findsOneWidget);
        expect(find.byIcon(Icons.emergency_outlined), findsOneWidget);
        if (width < 600) {
          expect(find.textContaining('Token 3'), findsOneWidget);
          expect(find.textContaining('Elapsed   12 min'), findsOneWidget);
          final action = find.text('Call patient');
          await t.ensureVisible(action);
          await t.pumpAndSettle();
          expect(action.hitTestable(), findsOneWidget);
          expect(t.getRect(action).right, lessThanOrEqualTo(width));
        } else {
          expect(find.byType(DataTable), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'U12 handover shows both nurses, allows cancel and guards a double tap',
    (t) async {
      final gateway = _Gateway();
      final row = HmsRecord({
        'id': 'note',
        'full_name': 'Example Patient',
        'mr_number': 'MR-456',
        'author_name': 'Nurse A',
        'recipient_name': 'Nurse B',
        'content': 'Evening handover',
        'note_type': 'handover',
      });
      await _form(
        t,
        gateway,
        const WorkAction('Accept handover', 'accept_handover', confirm: true),
        schema: 'clinical',
        row: row,
      );
      expect(find.textContaining('Nurse A'), findsOneWidget);
      expect(find.textContaining('Nurse B'), findsOneWidget);
      expect(find.textContaining('replace the outgoing nurse'), findsOneWidget);
      await _press(t, 'Cancel');
      expect(gateway.writes, isEmpty);
      await _press(t, 'Open');
      gateway.hold = Completer<void>();
      await t.tap(find.text('Accept care'));
      await t.tap(find.text('Accept care'));
      await t.pump();
      expect(gateway.writes, hasLength(1));
      gateway.hold!.complete();
      await t.pumpAndSettle();
      expect(gateway.writes.single['action'], 'accept_handover');
      expect(t.takeException(), isNull);
    },
  );

  const verify = WorkAction('Verify result', 'verify_result', confirm: true);
  testWidgets(
    'U12 cancel and double-tap verification send only the reviewed version once',
    (t) async {
      final gateway = _Gateway();
      gateway.load = (_) async => AppSuccess([_report(7)]);
      await _form(t, gateway, verify);
      expect(find.text('Fictional Patient'), findsOneWidget);
      expect(find.textContaining('MR-SIM'), findsOneWidget);
      expect(find.text('Training · Version 1'), findsOneWidget);
      expect(find.textContaining('Release is a separate step'), findsOneWidget);
      await _press(t, 'Cancel');
      expect(gateway.writes, isEmpty);
      await _press(t, 'Open');
      gateway.hold = Completer<void>();
      await t.tap(find.text('Verify version 1'));
      await t.tap(find.text('Verify version 1'));
      await t.pump();
      expect(gateway.writes.single['review_revision'], 7);
      gateway.hold!.complete();
      await t.pumpAndSettle();
      expect(gateway.writes.single['action'], 'verify_result');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'F01 stale confirmation discards the token, reloads and requires a second explicit confirmation',
    (t) async {
      final gateway = _Gateway();
      final refreshed = Completer<_Rows>();
      gateway.load = (table) async {
        expect(table, 'review_snapshot');
        return gateway.writes.isEmpty
            ? AppSuccess([_report(7)])
            : refreshed.future;
      };
      gateway.failure = 'This result changed. Read the values again.';
      await _form(t, gateway, verify);
      expect(find.text('246 units'), findsOneWidget);
      await t.tap(find.text('Verify version 1'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(gateway.writes.single['review_revision'], 7);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      gateway.failure = null;
      refreshed.complete(AppSuccess([_report(8)]));
      await t.pumpAndSettle();
      expect(find.text('246 units'), findsNothing);
      expect(find.text('81 units'), findsOneWidget);
      expect(find.textContaining('Fictional override'), findsOneWidget);
      expect(gateway.writes, hasLength(1));
      await _press(t, 'Confirm updated values');
      expect(gateway.writes.last['review_revision'], 8);
      expect(
        gateway.writes.first['request_id'],
        isNot(gateway.writes.last['request_id']),
      );
      expect(gateway.reads, hasLength(2));
      expect(gateway.reads.last['encounter_id'], 'visit');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F01 a revoked snapshot blocks confirmation even when the queue still lists a draft',
    (t) async {
      final gateway = _Gateway();
      gateway.load = (_) async => AppSuccess([
        HmsRecord({..._report(7).values, 'entered_by': 'verifier'}),
      ]);
      await _form(t, gateway, verify);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(find.text('246 units'), findsNothing);
      expect(gateway.writes, isEmpty);
    },
  );

  test('F19 refuse wrong visit, mixed components, duplicates and missing access on each report open', () async {
    final gateway = _Gateway();
    final report = _report(8, status: 'released');
    for (final rows in <List<HmsRecord>>[
      [],
      [report, report],
      [
        HmsRecord({...report.values, 'encounter_id': 'different'}),
      ],
      [
        HmsRecord({
          ...report.values,
          'components': [
            {...report.values['components'].first, 'result_id': 'other'},
          ],
        }),
      ],
    ]) {
      gateway.load = (_) async => AppSuccess(rows);
      expect(
        await readLabReport(
          gateway,
          'report',
          encounterId: 'visit',
          released: true,
        ),
        isA<AppFailure<HmsRecord>>(),
      );
    }
    expect(gateway.reads, hasLength(4));
    expect(gateway.reads.last, {
      'schema': 'common',
      'table': 'report_details',
      'id': 'report',
      'encounter_id': 'visit',
    });
  });

  testWidgets(
    'F04 result owner is visit-scoped and cleared if the decision changes',
    (t) async {
      final gateway = _Gateway();
      gateway.load = (table) async => AppSuccess(switch (table) {
        'review_snapshot' => [_report(8, status: 'released')],
        'result_owner_choices' => [
          HmsRecord({
            'id': 'doctor',
            'display_name': 'Doctor A · Treating doctor',
            'encounter_id': 'visit',
          }),
        ],
        _ => <HmsRecord>[],
      });
      await _form(
        t,
        gateway,
        resultsPage.actions.firstWhere((a) => a.command == 'review_result'),
        schema: 'common',
      );
      expect(find.byTooltip('Choose Follow-up owner'), findsNothing);
      await _press(t, 'Review and follow-up action');
      await _press(t, 'Repeat Test');
      final choose = find.byTooltip('Choose Follow-up owner');
      await t.ensureVisible(choose);
      await t.tap(choose);
      await t.pumpAndSettle();
      expect(gateway.reads.last['encounter_id'], 'visit');
      expect(gateway.reads.last['table'], 'result_owner_choices');
      await _press(t, 'Doctor A · Treating doctor');
      await _press(t, 'Save');
      expect(gateway.writes, isEmpty);
      await _press(t, 'Repeat Test');
      await _press(t, 'No Action');
      await _press(t, 'Save');
      expect(gateway.writes.single['action'], 'no_action');
      expect(gateway.writes.single['followup_owner_id'], isNull);
      expect(gateway.writes.single['due_at'], isNull);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F30 retain the last critical count, retry and ignore an old summary on a narrow phone',
    (t) async {
      final gateway = _Gateway();
      final old = Completer<_Rows>();
      var attempt = 0;
      gateway.load = (table) async {
        if (table != 'notification_summary') return const AppSuccess([]);
        return switch (++attempt) {
          1 => old.future,
          2 => _counts(2),
          3 => const AppFailure<List<HmsRecord>>('Timeout'),
          4 => const AppSuccess<List<HmsRecord>>([]),
          _ => _counts(0),
        };
      };
      await _shell(t, gateway, scale: 1.5);
      await t.tap(find.byTooltip('Refresh records'));
      await t.pumpAndSettle();
      expect(find.text('Critical pending · 2'), findsOneWidget);
      old.complete(_counts(0));
      await t.pumpAndSettle();
      expect(find.text('Critical pending · 2'), findsOneWidget);
      await t.tap(find.byTooltip('Refresh records'));
      await t.pumpAndSettle();
      expect(find.textContaining('Last known count'), findsOneWidget);
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      await t.pumpAndSettle();
      expect(find.textContaining('Refresh failed'), findsOneWidget);
      expect(find.byTooltip('Retry alert count'), findsOneWidget);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Retry alert count'));
      await t.pumpAndSettle();
      expect(find.textContaining('Critical pending · 2'), findsOneWidget);
      await t.tap(find.byTooltip('Retry alert count'));
      await t.pumpAndSettle();
      expect(find.textContaining('Critical pending'), findsNothing);
      expect(find.byTooltip('Retry alert count'), findsNothing);
    },
  );

  testWidgets(
    'F16 and F30 a resolved alert is rechecked before acting and cannot be repeated',
    (t) async {
      final gateway = _Gateway();
      var resolved = false;
      gateway.load = (table) async => switch (table) {
        'notification_summary' => _counts(resolved ? 0 : 1),
        'notification_board' => AppSuccess([
          HmsRecord({
            'id': 'notice',
            'type': 'critical_result',
            'full_name': 'Training patient',
            'mr_number': 'MR-Test',
            'critical_pending': !resolved,
            'can_review': !resolved,
            'work_type': 'report',
            'work_id': 'report',
            'encounter_id': 'visit',
            'task_state': resolved ? 'resolved' : 'open',
            'task_status': resolved
                ? 'Already acknowledged'
                : 'Critical pending',
          }),
        ]),
        _ => const AppSuccess<List<HmsRecord>>([]),
      };
      await _shell(t, gateway);
      await _press(t, 'Critical pending · 1');
      expect(find.text('Critical alert'), findsOneWidget);
      expect(gateway.reads.any((r) => r['critical_pending'] == true), isTrue);
      resolved = true;
      await _press(t, 'Acknowledge');
      expect(
        gateway.reads.any(
          (r) => r['table'] == 'notification_board' && r['id'] == 'notice',
        ),
        isTrue,
      );
      expect(gateway.writes, isEmpty);
      expect(find.textContaining('Critical pending · 1'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
