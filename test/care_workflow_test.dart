import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/care_widgets.dart';
import 'package:flutter_application_1/workspace/record_widgets.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/workspace/workspace_controller.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart';

const _key = 'c597fa18-b084-476d-8213-70ff943c4614';
final _visit = HmsRecord({
  'id': _key,
  'full_name': 'Fictional Patient',
  'mr_number': 'MR-2026-001011',
  'type': 'opd',
  'started_at': '2026-09-15T19:01:00Z',
  'token_number': 8,
  'status': 'open',
  'doctor_id': 'doctor',
  'queue_status': 'in_consultation',
});
final _order = HmsRecord({
  'id': 'draft-key',
  'order_type': 'nursing_task',
  'encounter_id': _key,
  'status': 'draft',
  'ordered_by': 'doctor',
});

class _Gateway implements DataGateway {
  final writes = <Map<String, dynamic>>[];
  final reads = <Map<String, dynamic>>[];
  List<HmsRecord> items = [];
  bool existing = false;
  @override
  bool get connected => true;
  @override
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async {
    reads.add({'table': table, 'offset': offset, 'search': search, ...filters});
    return AppSuccess(switch (table) {
      'encounter_board' => [_visit],
      'item_board' => items,
      'nursing_tasks' when offset == 0 => [_visit],
      _ => <HmsRecord>[],
    });
  }

  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    writes.add({'action': action, 'schema': schema, ...payload});
    return CommandSaved('draft-key', existingTicket: existing);
  }

  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      throw UnimplementedError();
}

void _small(WidgetTester t) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(320, 640);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
}

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label).last;
  await t.ensureVisible(target);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _open(
  WidgetTester t,
  _Gateway gateway,
  WorkAction action, {
  HmsRecord? row,
  (String, HmsRecord)? pin,
  String schema = 'clinical',
  bool exception = false,
  void Function(CommandSaved, Map<String, dynamic>)? onSaved,
}) async {
  _small(t);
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
                controller: controller,
                schema: schema,
                record: row,
                pinned: pin,
                documentationException: exception,
                onSaved: onSaved,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await _tap(t, 'Open');
}

void main() {
  test('F14 admissions are placed by urgency and approval time', () {
    expect(recordOrdering('awaiting_bed'), [
      ('placement_rank', true),
      ('approved_at', true),
      ('id', true),
    ]);
    expect(pagesFor(UserRole.receptionist), contains(awaitingBedPage));
    expect(pagesFor(UserRole.billing), isNot(contains(awaitingBedPage)));
  });
  test(
    'F03 history distinguishes corrected values from the original record',
    () {
      expect(doseFieldLabel('dose'), 'Original dose');
      expect(doseFieldLabel('verified_dose'), 'Verified dose');
      expect(doseFieldLabel('administered_at'), 'Original time given');
      expect(doseFieldLabel('verified_time'), 'Verified time given');
      expect(
        medicationHistoryPage.columns,
        containsAll([
          'status',
          'effective_outcome',
          'dose',
          'verified_dose',
          'administered_at',
          'verified_time',
        ]),
      );
    },
  );
  test(
    'F07/F08/F12 only eligible slots and recallable no-shows get actions',
    () {
      bool available(
        WorkPage page,
        String action,
        Map<String, dynamic> values,
      ) => canShowAction(
        page.actions.firstWhere((a) => a.command == action),
        HmsRecord(values),
        UserRole.receptionist,
        'desk',
      );
      for (final allowed in [true, false]) {
        final booking = {
          'status': 'scheduled',
          'can_check_in': allowed,
          'expired': !allowed,
        };
        expect(available(appointmentsPage, 'check_in', booking), allowed);
        expect(
          available(appointmentsPage, 'missed_appointment', booking),
          !allowed,
        );
        final visit = {
          'status': 'open',
          'queue_status': 'no_show',
          'can_recall': allowed,
        };
        expect(available(visitPage, 'recall', visit), allowed);
        expect(available(visitPage, 'reassign', visit), isFalse);
        expect(available(visitPage, 'close_no_show', visit), isTrue);
        expect(
          available(visitPage, 'close_no_show', {
            ...visit,
            'status': 'cancelled',
          }),
          isFalse,
        );
      }
    },
  );
  test(
    'U10 order precedence and active filter distinguish unsigned drafts',
    () {
      for (final source in [
        'nursing_tasks',
        'pending_orders',
        'order_directory',
      ]) {
        expect(recordOrdering(source), [
          if (source == 'order_directory') ('work_rank', true),
          ('priority_rank', true),
          ('scheduled_at', true),
          ('created_at', true),
          ('id', true),
        ]);
      }
      expect(careFilters('order_directory', 'doctor')['Active'], {
        'active_order': true,
      });
      expect(careFilters('encounter_board', 'headNurse')['Needs nurse'], {
        'needs_nurse': true,
      });
      expect(recordOrdering('scheduled_doses').first, ('scheduled_at', true));
    },
  );
  test(
    'F09 duplicate receipts reach the caller without exposing internal keys',
    () async {
      final gateway = _Gateway()..existing = true;
      final c = WorkspaceController(gateway);
      addTearDown(c.dispose);
      final receipt = await c.save('patient', 'create_encounter', {
        'patient_id': _key,
      });
      expect((receipt as CommandSaved).existingTicket, isTrue);
      expect(receipt.id, 'draft-key');
      expect(c.display('patient_id', _key), 'Name unavailable');
      expect(selectionLabel(HmsRecord({'id': _key})), 'Name unavailable');
    },
  );
  test(
    'U10 finishing the last filtered item returns to the previous page',
    () async {
      final gateway = _Gateway();
      final c = WorkspaceController(gateway)..offset = 50;
      addTearDown(c.dispose);
      await c.load(
        'clinical',
        'nursing_tasks',
        reset: false,
        columns: nursingTasksPage.columns,
        search: 'Patient',
        filters: {'priority': 'urgent'},
      );
      expect(c.offset, 0);
      expect(c.rows.single.id, _key);
      expect(gateway.reads.map((r) => r['offset']), [50, 0]);
      expect(
        gateway.reads.every(
          (r) => r['priority'] == 'urgent' && r['search'] == 'Patient',
        ),
        isTrue,
      );
      expect(c.loading, isFalse);
    },
  );
  testWidgets(
    'F05/F31 warning labels and visit context fit a 320px phone with large text',
    (t) async {
      _small(t);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    PatientBanner(
                      HmsRecord({
                        ..._visit.values,
                        'allergy_status': 'known',
                        'allergy_pending': true,
                        'triage_review': true,
                      }),
                    ),
                    PatientBanner(
                      HmsRecord({
                        ..._visit.values,
                        'allergy_status': 'unknown',
                        'allergy_review': true,
                      }),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final chips = t
          .widgetList<StatusChip>(find.byType(StatusChip))
          .map((c) => c.status);
      expect(
        chips,
        containsAll([
          'Reported allergy, details pending',
          'Review triage',
          'Unknown, review needed',
        ]),
      );
      expect(find.textContaining('Token 8'), findsNWidgets(2));
      expect(find.textContaining('2026-09-16 00:01 Karachi'), findsNWidgets(2));
      expect(find.textContaining(_key), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('U08 a pinned order creates a draft for exactly that encounter', (
    t,
  ) async {
    final g = _Gateway();
    CommandSaved? receipt;
    await _open(
      t,
      g,
      ordersPage.actions.first,
      pin: ('encounter_id', _visit),
      onSaved: (saved, submitted) {
        receipt = saved;
        expect(submitted['encounter_id'], _key);
      },
    );
    expect(find.textContaining('MR-2026-001011'), findsOneWidget);
    expect(find.textContaining(_key), findsNothing);
    await _tap(t, 'Save');
    expect(g.writes.single['encounter_id'], _key);
    expect(g.writes.single.containsKey('id'), isFalse);
    expect(receipt?.id, 'draft-key');
  });
  testWidgets('U08 signing is disabled until every medication has a schedule', (
    t,
  ) async {
    final g = _Gateway()
      ..items = [
        HmsRecord({
          'order_type': 'medication',
          'medication_name': 'Training medicine',
        }),
      ];
    final sign = ordersPage.actions.firstWhere(
      (a) => a.command == 'sign_order',
    );
    await _open(
      t,
      g,
      sign,
      row: HmsRecord({..._order.values, 'order_type': 'medication'}),
    );
    expect(
      find.textContaining('Set a schedule for every medication'),
      findsOneWidget,
    );
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm'))
          .onPressed,
      isNull,
    );
    expect(g.writes, isEmpty);
  });
  testWidgets(
    'F13 signing shows both planned times in Karachi and saves one draft',
    (t) async {
      final g = _Gateway()
        ..items = [
          HmsRecord({
            'order_type': 'nursing_task',
            'previous_item_id': _key,
            'previous_time': '2026-12-10T18:00:00Z',
            'scheduled_at': '2026-12-10T19:15:00Z',
            'instructions': 'Test task',
          }),
        ];
      await _open(
        t,
        g,
        ordersPage.actions.firstWhere((a) => a.command == 'sign_order'),
        row: _order,
      );
      expect(
        find.textContaining('Previous time   2026-12-10 23:00'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Replacement time   2026-12-11 00:15'),
        findsOneWidget,
      );
      expect(
        g.reads.singleWhere((r) => r['table'] == 'item_board')['order_id'],
        'draft-key',
      );
      await _tap(t, 'Confirm');
      expect(g.writes.single['id'], 'draft-key');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'F13 an early completion requires an explanation and retains the scheduled item',
    (t) async {
      final g = _Gateway();
      await _open(
        t,
        g,
        nursingTasksPage.actions.first,
        row: HmsRecord({
          'id': 'task-id',
          'encounter_id': _key,
          'scheduled_at': DateTime.now()
              .toUtc()
              .add(const Duration(days: 1))
              .toIso8601String(),
          'priority': 'stat',
        }),
      );
      await _tap(t, 'Confirm');
      expect(g.writes, isEmpty);
      expect(
        find.textContaining('early completion is required'),
        findsOneWidget,
      );
      await t.enterText(
        find.byType(TextFormField).first,
        'Early for a recorded reason',
      );
      await _tap(t, 'Confirm');
      expect(g.writes.single['id'], 'task-id');
      expect(g.writes.single['reason'], 'Early for a recorded reason');
    },
  );
  testWidgets(
    'F10 documentation exceptions cannot submit an empty justification',
    (t) async {
      final g = _Gateway();
      final finish = pagesFor(UserRole.doctor).first.actions
          .firstWhere((a) => a.command == 'complete_visit');
      await _open(
        t,
        g,
        finish,
        row: _visit,
        schema: 'patient',
        exception: true,
      );
      await _tap(t, 'Confirm');
      expect(g.writes, isEmpty);
      expect(
        find.textContaining('Documentation exception is required'),
        findsOneWidget,
      );
      await t.enterText(
        find.byType(TextFormField).last,
        'Local test exception',
      );
      await _tap(t, 'Confirm');
      expect(g.writes.single['documentation_reason'], 'Local test exception');
      expect(g.writes.single.containsKey('requested_for'), isFalse);
    },
  );
  testWidgets(
    'F07 check-in requires the original booking revision and shows who and when',
    (t) async {
      final g = _Gateway();
      final arrival = appointmentsPage.actions.firstWhere(
        (a) => a.command == 'check_in',
      );
      await _open(
        t,
        g,
        arrival,
        schema: 'patient',
        row: HmsRecord({
          'id': 'appointment',
          'mr_number': 'MR-33',
          'full_name': 'Second Patient',
          'revision': 3,
          'booked_doctor': 'Dr Example',
          'scheduled_at': '2026-12-10T19:05:00Z',
          'service_name': 'Visit',
        }),
      );
      expect(find.textContaining('Dr Example'), findsOneWidget);
      expect(find.textContaining('2026-12-11 00:05'), findsOneWidget);
      await _tap(t, 'Check in');
      expect(g.writes.single['revision'], 3);
      expect(g.writes.single['id'], 'appointment');
    },
  );
}
