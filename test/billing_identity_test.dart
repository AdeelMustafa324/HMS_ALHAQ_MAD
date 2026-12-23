import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/billing_document.dart';
import 'package:flutter_application_1/core/repositories/document_repository.dart';
import 'package:flutter_application_1/core/repositories/draft_store.dart';
import 'package:flutter_application_1/core/repositories/hospital_settings.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/workspace/workspace_controller.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart';

const key = 'de900bab-7be4-4322-b27d-84f74f1bff5b';
const mr = 'MR-2026-007777';
final visit = HmsRecord({
  'id': key,
  'full_name': 'Current Patient',
  'mr_number': mr,
  'status': 'open',
});
final order = HmsRecord({
  'id': 'order',
  'encounter_id': key,
  'full_name': 'Original Patient',
  'mr_number': mr,
  'status': 'draft',
  'ordered_by': 'doc',
  'order_type': 'procedure',
});
typedef Read = AppResult<List<HmsRecord>>;

class _Gateway implements DataGateway {
  final calls = <Map<String, dynamic>>[];
  final writes = <Map<String, dynamic>>[];
  final pending = <Completer<Read>>[];
  bool delayed = false, denied = false, stale = false;
  HmsRecord patient = visit;
  HmsRecord invoice = HmsRecord({
    'id': 'invoice',
    'invoice_number': 'INV-000123',
    'status': 'draft',
    'full_name': 'Current Patient',
    'mr_number': mr,
    'draft_revision': 7,
    'total': '1500.00',
    'lines': [
      {
        'description': 'Visit fee',
        'unit_price': 1500,
        'line_total': 1500,
        'quantity': 1,
        'discount': 0,
        'tax': 0,
      },
    ],
  });
  @override
  bool get connected => true;
  @override
  Future<Read> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async {
    calls.add({'table': table, ...filters});
    if (table == 'patient_allergies') {
      return AppSuccess([
        HmsRecord({'id': 'x', 'patient_id': key, 'allergen': 'Practice'}),
      ]);
    }
    if (table == 'patients' && delayed) {
      final result = Completer<Read>();
      pending.add(result);
      return result.future;
    }
    if (denied &&
        ['patients', 'encounter_board', 'patient_documents'].contains(table)) {
      return const AppFailure('Access denied');
    }
    return AppSuccess(switch (table) {
      'patients' || 'encounter_board' => [patient],
      'order_directory' => [order],
      'item_board' => [
        HmsRecord({'service_name': 'Practice procedure', 'quantity': 1}),
      ],
      'invoice_review' => [invoice],
      _ => <HmsRecord>[],
    });
  }

  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    writes.add({'action': action, ...payload});
    if (stale) {
      stale = false;
      invoice = HmsRecord({
        ...invoice.values,
        'draft_revision': 8,
        'total': '1400.00',
        'lines': [
          {'description': 'Revised fee', 'discount': 100, 'line_total': 1400},
        ],
      });
      return const AppFailure(
        'The draft changed. Review the updated invoice before issuing.',
      );
    }
    return const CommandSaved('ok');
  }

  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      throw UnimplementedError();
}

class _Local implements DraftStore {
  final values = <String, String>{};
  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

Future<void> _openForm(
  WidgetTester t,
  _Gateway g,
  String command,
  HmsRecord record,
) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 800);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final c = WorkspaceController(g);
  addTearDown(c.dispose);
  final page = command == 'sign_order'
      ? ordersPage
      : pagesFor(UserRole.billing).firstWhere((p) => p.table == 'invoice_dues');
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            child: const Text('Open'),
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => WorkflowForm(
                controller: c,
                action: page.actions.firstWhere((a) => a.command == command),
                schema: page.schema,
                record: record,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

void main() {
  test(
    'F06/U01 refresh, late and denied lookups never render a patient key',
    () async {
      final g = _Gateway()..delayed = true;
      final c = WorkspaceController(g);
      addTearDown(c.dispose);
      Future<void> refresh() => c.load(
        'patient',
        'patient_allergies',
        reset: false,
        columns: ['patient_id'],
      );
      await refresh();
      expect(c.display('patient_id', key), 'Loading name…');
      expect(c.confirmed(c.rows.single, ['patient_id']), isFalse);
      await refresh();
      g.pending[1].complete(AppSuccess([visit]));
      await Future<void>.delayed(Duration.zero);
      g.pending[0].complete(
        AppSuccess([
          HmsRecord({...visit.values, 'full_name': 'Superseded'}),
        ]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.display('patient_id', key), 'Current Patient · $mr');
      expect(c.confirmed(c.rows.single, ['patient_id']), isTrue);
      g
        ..delayed = false
        ..denied = true;
      await refresh();
      await Future<void>.delayed(Duration.zero);
      expect(c.display('patient_id', key), 'Name unavailable');
      expect(c.display('registered_by', key), 'Name unavailable');
      expect(c.display('uploaded_by', key), 'Name unavailable');
      expect(c.confirmed(c.rows.single, ['patient_id']), isFalse);
      g.denied = false;
      await refresh();
      await Future<void>.delayed(Duration.zero);
      expect(c.confirmed(c.rows.single, ['patient_id']), isTrue);
      c.invalidate();
      expect(c.labels, isEmpty);
      expect(
        HmsRecord({'id': key, 'display_name': 'Record $key'}).label,
        'Name unavailable',
      );
    },
  );
  test(
    'F06 joined order reads do not fan out into separate encounter lookups',
    () async {
      final g = _Gateway(), c = WorkspaceController(g);
      addTearDown(c.dispose);
      await c.load('clinical', ordersPage.table, columns: ordersPage.columns);
      expect(g.calls.length, 1);
      expect(c.confirmed(c.rows.single, ordersPage.columns), isTrue);
      expect(
        c.confirmed(
          HmsRecord({...order.values, 'mr_number': null}),
          ordersPage.columns,
        ),
        isFalse,
      );
    },
  );
  testWidgets(
    'F06 signing blocks missing identity and rechecks after corrections',
    (t) async {
      final g = _Gateway()..denied = true;
      await _openForm(t, g, 'sign_order', order);
      expect(find.textContaining('Patient unavailable'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm'))
            .onPressed,
        isNull,
      );
      expect(find.textContaining(key), findsNothing);
      expect(find.textContaining('Original Patient'), findsNothing);
      g.denied = false;
      await t.tap(find.textContaining('Patient unavailable'));
      await t.pumpAndSettle();
      expect(find.text('Current Patient'), findsOneWidget);
      g.patient = HmsRecord({
        ...visit.values,
        'full_name': 'Corrected Patient',
      });
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      expect(g.writes, isEmpty);
      expect(find.text('Corrected Patient'), findsOneWidget);
      expect(find.textContaining('Patient details changed'), findsOneWidget);
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      expect(g.writes.single['reviewed_visit'], {
        'id': key,
        'full_name': 'Corrected Patient',
        'mr_number': mr,
      });
    },
  );
  testWidgets(
    'F21 retry reads new lines and requires a second explicit confirmation',
    (t) async {
      final g = _Gateway()..stale = true;
      await _openForm(t, g, 'issue_invoice', g.invoice);
      expect(find.text('Total PKR 1500.00'), findsOneWidget);
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      expect(g.writes.single['draft_revision'], 7);
      expect(find.text('Total PKR 1400.00'), findsOneWidget);
      expect(find.textContaining('Revised fee'), findsOneWidget);
      await t.tap(find.text('Issue updated invoice'));
      await t.pumpAndSettle();
      expect(g.writes.last['reviewed_total'], '1400.00');
      expect(g.writes.last['draft_revision'], 8);
      expect(g.writes.last['request_id'], isNot(g.writes.first['request_id']));
      expect(g.calls.map((c) => c['table']), [
        'invoice_review',
        'invoice_review',
      ]);
    },
  );
  test('F21 one read includes all lines and rejects invalid reviews', () async {
    final g = _Gateway();
    g.invoice = HmsRecord({
      ...g.invoice.values,
      'lines': List.generate(
        63,
        (i) => {'description': 'Line $i', 'line_total': 1},
      ),
      'total': 63,
    });
    final snapshot = await readBillingDocument(
      g,
      'invoice',
      draft: true,
    ) as AppSuccess<HmsRecord>;
    expect(billingLines(snapshot.data), hasLength(63));
    expect(g.calls, hasLength(1));
    for (final patch in [
      {'draft_revision': null},
      {'mr_number': ''},
      {'status': 'abandoned'},
      {'invoice_number': key},
      {'lines': null},
    ]) {
      g.invoice = HmsRecord({...snapshot.data.values, ...patch});
      expect(
        await readBillingDocument(g, 'invoice', draft: true),
        isA<AppFailure<HmsRecord>>(),
      );
    }
  });
  test('U01 invalid joined labels are withheld and text surrounding a key stays readable', () {
    final controller = WorkspaceController(_Gateway());
    addTearDown(controller.dispose);
    for (final values in [
      {'full_name': key, 'mr_number': mr},
      {'full_name': 'Current Patient', 'mr_number': key},
      {'full_name': 'Current Patient', 'mr_number': ' '},
    ]) {
      final row = HmsRecord({...values, 'encounter_id': key});
      expect(controller.confirmed(row, ordersPage.columns), isFalse);
      expect(selectionLabel(row), isNot(contains(key)));
      expect(row.patientName, isNot(contains(key)));
      expect(row.mrNumber, isNot(contains(key)));
    }
    expect(
      controller.display('content', 'Review $key today'),
      'Review [reference hidden] today',
    );
  });
  test('F23 only another billing user can decide pending requests', () {
    final page = pagesFor(UserRole.billing)
        .firstWhere((p) => p.table == 'approval_board');
    final pending = HmsRecord({
      'id': key,
      'requested_by': 'first',
      'status': 'pending',
    });
    for (final action in page.actions) {
      expect(
        canShowAction(action, pending, UserRole.billing, 'first'),
        isFalse,
      );
      expect(
        canShowAction(action, pending, UserRole.receptionist, 'second'),
        isFalse,
      );
      expect(
        canShowAction(action, pending, UserRole.billing, 'second'),
        isTrue,
      );
      expect(
        canShowAction(
          action,
          HmsRecord({...pending.values, 'status': 'approved'}),
          UserRole.billing,
          'second',
        ),
        isFalse,
      );
    }
    expect(
      workflowError(
        'request_correction',
        {'amount': 501},
        record: {'amount': 500},
      ),
      isNotNull,
    );
  });
  test('U02 per-page details exclude new technical fields and denied opens request access again', () async {
    for (final page in [documentsPage, patientPage, ordersPage]) {
      final details = staffDetailFields(page);
      for (final field in [
        'id',
        'registered_by',
        'file_path',
        'request_id',
        'lab_result_id',
        'claim_key',
      ]) {
        expect(details, isNot(contains(field)));
      }
    }
    final g = _Gateway()..denied = true;
    final repo = DocumentRepository(g);
    final document = HmsRecord({
      'id': 'file',
      'encounter_id': key,
      'file_path': '$key/private.pdf',
    });
    for (int i = 0; i < 2; i++) {
      final result = await repo.signedUrl(document) as AppFailure<String>;
      expect(result.message, isNot(contains(key)));
      expect(g.calls.last, {
        'table': 'patient_documents',
        'id': 'file',
        'encounter_id': key,
      });
    }
    expect(g.calls, hasLength(2));
  });
  test(
    'U15 server values win, inferred and device-only settings stay distinct',
    () async {
      final local = _Local(), settings = HospitalSettings(local);
      final missing = await settings.populate('rooms', {'id': 'room'});
      expect(missing['setting_source'], 'default');
      expect(settingNotice(HmsRecord(missing)), contains('suggested default'));
      await settings.remember('save_room', {'bed_capacity': 7}, {'id': 'room'});
      final fallback = await settings.populate('rooms', {'id': 'room'});
      expect(fallback['bed_capacity'], 7);
      expect(
        settingNotice(HmsRecord(fallback)),
        contains('only on this device'),
      );
      final shared = await settings.populate('rooms', {
        'id': 'room',
        'bed_capacity': 3,
      });
      expect(shared['bed_capacity'], 3);
      expect(settingNotice(HmsRecord(shared)), isEmpty);
      await settings.remember(
        'save_department',
        {'department_type': 'support'},
        {'id': 'dept'},
      );
      final department = await settings.populate('departments', {
        'id': 'dept',
        'department_type': 'clinical',
      });
      expect(department['department_type'], 'clinical');
      expect(settingNotice(HmsRecord(department)), isEmpty);
    },
  );
}
