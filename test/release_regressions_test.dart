import 'dart:typed_data';

import 'package:flutter_application_1/core/repositories/document_repository.dart';
import 'package:flutter_application_1/workspace/document_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'print_assets.dart';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/auth_repository.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/core/repositories/draft_store.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/workspace/workspace_controller.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart';

class AuthClient implements sb.GoTrueClient {
  int calls = 0;
  bool fail = false;
  @override
  sb.User? currentUser = const sb.User(
    id: 'fixture',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01',
  );
  @override
  Future<void> signOut({sb.SignOutScope scope = sb.SignOutScope.local}) async {
    calls++;
    currentUser = null;
    if (fail) throw const sb.AuthException('offline');
  }

  @override
  Future<sb.UserResponse> getUser([String? jwt]) async =>
      throw const sb.AuthException('offline');
  @override
  Future<sb.AuthResponse> signInWithPassword({
    String? email,
    String? phone,
    required String password,
    String? captchaToken,
  }) async => sb.AuthResponse(user: currentUser);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MemoryStore implements DraftStore {
  final data = <String, String>{};
  bool fail = false;
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async {
    if (fail) throw Exception('disk');
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

class Capture implements DataGateway {
  final calls = <Map<String, dynamic>>[];
  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      command('security', action, payload);
  bool fail = false;
  @override
  bool get connected => true;
  @override
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async => AppSuccess([
    for (final id in ['A', 'B'])
      if (filters.entries.every(
        (e) => {'id': id, 'queue_rank': 0}[e.key] == e.value,
      ))
        HmsRecord({
          'id': id,
          'full_name': 'Patient $id',
          'mr_number': 'MR-$id',
        }),
  ]);
  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    calls.add({'command': action, ...payload});
    return fail ? const AppFailure('Retry') : const AppSuccess(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> openForm(
  WidgetTester tester,
  Capture gateway,
  WorkAction action, {
  HmsRecord? row,
  MemoryStore? store,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1200, 1400);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = WorkspaceController(gateway);
  addTearDown(controller.dispose);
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
                schema: 'clinical',
                record: row,
                draftOwner: 'staff',
                draftStore: store ?? MemoryStore(),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tap(tester, 'Open');
}

Future<void> tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

class Receipts extends Capture {
  @override
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async {
    final record = switch (table) {
      'receipt_review' => {
        'id': 'receipt',
        'full_name': 'Test Patient',
        'mr_number': 'MR-1',
        'receipt_number': 'RCPT-1',
        'amount': '30.00',
        'allocated': '30.00',
        'advance': '0.00',
        'net_received': '30.00',
        'refunded': 0,
        'reversed': 0,
        'allocations': [
          {'invoice_number': 'INV-1', 'amount': '30.00'},
        ],
      },
      _ => throw StateError(table),
    };
    return AppSuccess([HmsRecord(record)]);
  }
}

class PickerGateway extends Capture {
  bool scheduled = false;
  Map<String, dynamic> lastFilters = {};
  String lastTable = '';
  @override
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async {
    lastTable = table;
    lastFilters = filters;
    if (table == 'item_board') {
      return AppSuccess([
        HmsRecord({
          'id': 'item',
          'order_type': 'medication',
          'medication_name': 'DEMO',
          'dose': 'fixture',
          'route': 'test',
          if (scheduled) 'starts_at': '2026-12-21T05:00:00Z',
        }),
      ]);
    }
    if (table == 'invoice_review') {
      return AppSuccess([
        HmsRecord({
          'id': 'inv',
          'invoice_number': 'INV-000001',
          'full_name': 'Patient A',
          'mr_number': 'MR-A',
          'draft_revision': 7,
          'status': 'draft',
          'total': '12.50',
          'lines': [
            {'description': 'DEMO line', 'line_total': '12.50'},
          ],
        }),
      ]);
    }
    if (table == 'draft_order_choices') {
      return AppSuccess([
        for (final kind in ['medication', 'lab'])
          HmsRecord({
            'id': kind,
            'display_name': 'Order $kind',
            'full_name': 'Patient A',
            'mr_number': 'MR-A',
            'encounter_id': 'A',
            'order_type': kind,
          }),
      ]);
    }
    if (table == 'result_board') {
      return AppSuccess([
        HmsRecord({
          'id': 'report',
          'display_name': 'Sample',
          'mr_number': 'MR-A',
          'test_definition': {
            'approved': true,
            'components': [
              {'code': 'X', 'name': 'Fixture', 'low': 0},
              {'code': 'Y', 'name': 'Control'},
            ],
          },
        }),
      ]);
    }
    return super.list(
      schema,
      table,
      filters: filters,
      offset: offset,
      search: search,
    );
  }
}

void main() {
  loadTestPrintAssets();
  testWidgets(
    'editing task instructions preserves an existing billable service',
    (t) async {
      final gateway = Capture();
      await openForm(
        t,
        gateway,
        itemsPage.actions.firstWhere((a) => a.command == 'edit_order_item'),
        row: HmsRecord({
          'id': 'item',
          'encounter_id': 'A',
          'order_type': 'nursing_task',
          'service_id': 'svc',
          'instructions': 'Task',
        }),
      );
      await t.enterText(find.byType(TextFormField).first, 'Updated task');
      await tap(t, 'Save');
      expect(gateway.calls.single['service_id'], 'svc');
      expect(gateway.calls.single['instructions'], 'Updated task');
    },
  );
  final staffActions = pagesFor(UserRole.administrator)
      .expand((p) => p.actions);
  final create = staffActions.firstWhere((a) => a.command == 'create-staff');
  testWidgets(
    'Add staff rejects incompatible roles, bad phone and overlong edits before any request',
    (t) async {
      final gateway = Capture();
      await openForm(t, gateway, create);
      final fields = find.byType(TextFormField);
      FilterChip chip(String name) =>
          t.widget<FilterChip>(find.widgetWithText(FilterChip, name));
      await t.enterText(fields.at(0), 'Test Person');
      await t.enterText(fields.at(1), 'Staff.Test');
      await tap(t, 'Administrator');
      for (final other in UserRole.values.skip(1)) {
        expect(chip(other.label).onSelected, isNull);
      }
      await tap(t, 'Administrator');
      await tap(t, 'Receptionist');
      expect(chip('Doctor').onSelected, isNull);
      await tap(t, 'Billing');
      await t.enterText(fields.at(2), 'X' * 33);
      await t.pumpAndSettle();
      expect(t.widget<TextFormField>(fields.at(2)).controller!.text, isEmpty);
      await t.enterText(fields.at(3), 'rrrrr2dw');
      await t.pumpAndSettle();
      expect(t.widget<TextFormField>(fields.at(3)).controller!.text, isEmpty);
      expect(find.textContaining('Edit rejected.'), findsNWidgets(2));
      await tap(t, 'Save');
      expect(gateway.calls, isEmpty);
      await t.enterText(fields.at(2), 'EMP-019');
      await t.enterText(fields.at(3), '0300-1234567');
      await t.pumpAndSettle();
      await tap(t, 'Save');
      expect(gateway.calls.single['roles'], ['receptionist', 'billing']);
      expect(gateway.calls.single['phone'], '+923001234567');
      expect(gateway.calls.single['username'], 'staff.test');
      expect(gateway.calls.single['employee_code'], 'EMP-019');
    },
  );

  testWidgets(
    'Edit staff keeps the previous phone until a rejected replacement is resolved',
    (t) async {
      final gateway = Capture();
      await openForm(
        t,
        gateway,
        staffActions.firstWhere((a) => a.command == 'update_profile'),
        row: HmsRecord({
          'id': 'other',
          'roles': ['nurse'],
          'full_name': 'Test Nurse',
          'phone': '+923001234567',
        }),
      );
      await tap(t, 'Head Nurse');
      final phone = find.byType(TextFormField).last;
      await t.enterText(phone, '1234x');
      await t.pumpAndSettle();
      expect(t.widget<TextFormField>(phone).controller!.text, '+923001234567');
      await tap(t, 'Save');
      expect(gateway.calls, isEmpty);
      await t.tap(find.byTooltip('Keep the previous value'));
      await t.pumpAndSettle();
      await tap(t, 'Save');
      expect(gateway.calls.single['roles'], ['nurse', 'head_nurse']);
      expect(gateway.calls.single['phone'], '+923001234567');
    },
  );

  testWidgets('Doctor details required only for a doctor', (t) async {
    final gateway = Capture();
    await openForm(t, gateway, create);
    await t.enterText(find.byType(TextFormField).first, 'Test Person');
    await t.enterText(find.byType(TextFormField).at(1), 'test.staff');
    await tap(t, 'Doctor');
    await tap(t, 'Save');
    expect(gateway.calls, isEmpty);
    expect(find.text('Doctor specialization is required'), findsOneWidget);
    await tap(t, 'Doctor');
    await tap(t, 'Laboratory');
    await tap(t, 'Save');
    expect(gateway.calls.single.containsKey('specialization'), isFalse);
  });

  test('interrupted attachment survives reopening only for the same staff, visit and report', () async {
    final store = MemoryStore();
    final gateway = Capture()..fail = true;
    int uploads = 0;
    DocumentRepository repo(String owner) => DocumentRepository(
      gateway,
      store: store,
      owner: owner,
      storeFile: (_, _, _) async {
        uploads++;
      },
    );
    await repo('lab').upload(
      'visit',
      'lab_report',
      'private.pdf',
      Uint8List.fromList('%PDF-1.4\n%%EOF'.codeUnits),
      orderItemId: 'order',
      labResultId: 'report',
    );
    expect(store.data.values.single, isNot(contains('private.pdf')));
    for (final args in [
      ('other', 'visit', 'report'),
      ('lab', 'other', 'report'),
      ('lab', 'visit', 'other'),
    ]) {
      final other = repo(args.$1);
      await other.restoreAttachment(args.$2, report: args.$3, order: 'order');
      expect(other.awaitingConfirmation, isFalse);
    }
    gateway.fail = false;
    final reopened = repo('lab');
    await reopened.restoreAttachment('visit', report: 'report', order: 'order');
    expect(reopened.pendingType, 'lab_report');
    expect(await reopened.retryAttachment(), isA<AppSuccess<void>>());
    expect(uploads, 1);
    expect(gateway.calls.first, gateway.calls.last);
    expect(store.data, isEmpty);
  });
  testWidgets(
    'order signing waits for item review and requires a medication schedule',
    (t) async {
      final gw = PickerGateway();
      final action = ordersPage.actions.firstWhere(
        (a) => a.command == 'sign_order',
      );
      await openForm(
        t,
        gw,
        action,
        row: HmsRecord({
          'id': 'order',
          'encounter_id': 'A',
          'order_type': 'medication',
        }),
      );
      expect(find.textContaining('Set a schedule'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm'))
            .onPressed,
        isNull,
      );
      gw.scheduled = true;
      await tap(t, 'Retry values');
      expect(find.textContaining('fixture'), findsOneWidget);
      await tap(t, 'Confirm');
      expect(gw.calls.single['command'], 'sign_order');
    },
  );
  testWidgets('invoice confirmation shows the lines and current amount', (
    t,
  ) async {
    final action = pagesFor(UserRole.billing)
        .expand((p) => p.actions)
        .firstWhere((a) => a.command == 'issue_invoice');
    final gw = PickerGateway();
    await openForm(
      t,
      gw,
      action,
      row: HmsRecord({'id': 'inv', 'invoice_number': 'QA'}),
    );
    expect(find.textContaining('DEMO line'), findsOneWidget);
    expect(find.text('Total PKR 12.50'), findsOneWidget);
    await tap(t, 'Confirm');
    expect(gw.calls.single['command'], 'issue_invoice');
    expect(gw.calls.single['draft_revision'], 7);
    expect(gw.calls.single['reviewed_total'], '12.50');
  });
  Future<void> choose(WidgetTester tester, String name) async {
    await tester.tap(find.byTooltip('Choose $name'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'changing order isolates drafts, validates medication and limits lab services',
    (t) async {
      final gateway = PickerGateway();
      await openForm(t, gateway, itemsPage.actions.first);
      await choose(t, 'Draft order');
      await tap(t, 'Order medication');
      await tap(t, 'Save');
      expect(gateway.calls, isEmpty);
      expect(find.text('Dose is required'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).first, 'fixture');
      await choose(t, 'Draft order');
      await tap(t, 'Order lab');
      expect(find.text('fixture'), findsNothing);
      await choose(t, 'Service / lab test');
      expect(gateway.lastFilters, {'status': 'active', 'type': 'lab'});
      await tap(t, 'Cancel');
      await choose(t, 'Draft order');
      await tap(t, 'Order medication');
      expect(find.text('fixture'), findsOneWidget);
      await tap(t, 'Close and keep draft');
    },
  );
  testWidgets(
    'lab entry requires an approved component and clears the prior measurement',
    (t) async {
      final gateway = PickerGateway();
      final action = pagesFor(UserRole.laboratory)
          .expand((p) => p.actions)
          .singleWhere((a) => a.command == 'save_result_value');
      await openForm(t, gateway, action);
      await choose(t, 'Draft result');
      expect(gateway.lastFilters, {'status': 'draft', 'entered_by': 'staff'});
      await tap(t, 'Sample');
      await tap(t, 'Save');
      expect(gateway.calls, isEmpty);
      Future<void> component(String label) async {
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await tap(t, label);
      }

      await component('X / Fixture');
      await t.enterText(find.byType(TextFormField), 'NaN');
      await tap(t, 'Save');
      expect(gateway.calls, isEmpty);
      expect(find.text('Enter a finite numeric result'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), '11');
      await component('Y / Control');
      expect(find.text('11'), findsNothing);
      await t.enterText(find.byType(TextFormField), '8');
      await tap(t, 'Save');
      expect(gateway.calls.single['component_code'], 'Y');
      expect(gateway.calls.single['value'], '8');
    },
  );
  testWidgets(
    'cash advance can only select outstanding invoices of the paying patient',
    (t) async {
      final gateway = PickerGateway();
      await openForm(
        t,
        gateway,
        paymentsPage.actions.firstWhere((a) => a.command == 'allocate_payment'),
        row: HmsRecord({'id': 'pay', 'patient_id': 'A', 'amount': '50'}),
      );
      await choose(t, 'Invoice');
      expect(gateway.lastTable, 'outstanding_dues');
      expect(gateway.lastFilters, {'patient_id': 'A', 'status': 'issued'});
    },
  );
  test(
    'a report upload references the fixed visit, order and lab result',
    () async {
      final gateway = Capture();
      final repo = DocumentRepository(
        gateway,
        storeFile: (path, _, mime) async {
          expect(path, startsWith('visit/lab/item/'));
          expect(mime, 'application/pdf');
        },
      );
      await repo.upload(
        'visit',
        'lab_report',
        'qa.pdf',
        Uint8List.fromList('%PDF-1.4\n%%EOF'.codeUnits),
        orderItemId: 'item',
        labResultId: 'report',
      );
      expect(gateway.calls.single['lab_result_id'], 'report');
      expect(gateway.calls.single['order_item_id'], 'item');
    },
  );
  test('lab release and override require distinct author permissions', () {
    final actions = pagesFor(UserRole.laboratory).expand((p) => p.actions);
    bool visible(String cmd, String id) => canShowAction(
      actions.firstWhere((a) => a.command == cmd),
      HmsRecord({
        'entered_by': 'author',
        'status': 'verified',
        'result_status': 'draft',
      }),
      UserRole.laboratory,
      id,
    );
    expect(visible('release_result', 'author'), isFalse);
    expect(visible('release_result', 'verifier'), isTrue);
    expect(visible('override_result_flag', 'author'), isTrue);
    expect(visible('override_result_flag', 'verifier'), isFalse);
  });
  test(
    'metadata retry uses the same key and never uploads a second file',
    () async {
      final gateway = Capture()..fail = true;
      int uploads = 0;
      final repo = DocumentRepository(
        gateway,
        storeFile: (path, bytes, mime) async {
          expect(mime, 'application/pdf');
          uploads++;
        },
      );
      final bytes = Uint8List.fromList('%PDF-1.4\n%%EOF'.codeUnits);
      expect(
        await repo.upload(
          'encounter',
          'other',
          'invalid.pdf',
          Uint8List.fromList([1, 2, 3]),
        ),
        isA<AppFailure<void>>(),
      );
      expect(
        await repo.upload('encounter', 'other', 'invalid.exe', bytes),
        isA<AppFailure<void>>(),
      );
      expect(
        await repo.upload('encounter', 'lab_report', 'sample.pdf', bytes),
        isA<AppFailure<void>>(),
      );
      expect(uploads, 0);
      expect(
        await repo.upload('encounter', 'other', 'sample.pdf', bytes),
        isA<AppFailure<void>>(),
      );
      expect(repo.awaitingConfirmation, true);
      gateway.fail = false;
      expect(await repo.retryAttachment(), isA<AppSuccess<void>>());
      expect(repo.awaitingConfirmation, false);
      expect(gateway.calls, hasLength(2));
      expect(gateway.calls.first, gateway.calls.last);
      expect(uploads, 1);
    },
  );
  test(
    'receipt permission failures stop printing and cancellation is reported',
    () async {
      final gateway = Receipts()..fail = true;
      int prints = 0;
      final printer = DocumentController(
        gateway,
        printFile: (name, bytes) async {
          prints++;
          expect(String.fromCharCodes(bytes.take(4)), '%PDF');
          return false;
        },
      );
      final receipt = HmsRecord({
        'id': 'receipt',
        'patient_id': 'patient',
        'amount': '30.00',
        'receipt_number': 'RCPT-1',
      });
      expect(
        await printer.printRecord(paymentsPage, receipt),
        isA<AppFailure<void>>(),
      );
      expect(prints, 0);
      gateway.fail = false;
      final result = await printer.printRecord(paymentsPage, receipt);
      expect((result as AppFailure<void>).message, contains('cancelled'));
      expect(prints, 1);
    },
  );
  test(
    'repository signs out through the SDK once and reload has no session',
    () async {
      final auth = AuthClient();
      final repo = AuthRepository(auth: auth);
      expect(await repo.signOut(), isA<AppSuccess<void>>());
      expect(
        (await repo.restoreSession() as AppSuccess<StaffProfile?>).data,
        isNull,
      );
      expect(auth.calls, 1);
    },
  );
  test('sign-out failure returns recovery guidance once', () async {
    final auth = AuthClient()..fail = true;
    final result = await AuthRepository(auth: auth).signOut();
    expect((result as AppFailure<void>).message, contains('retry'));
    expect(auth.calls, 1);
  });
  for (final restore in [false, true]) {
    test(
      'profile failure reports unsuccessful cleanup, restore=$restore',
      () async {
        final auth = AuthClient()..fail = true;
        final repo = AuthRepository(auth: auth);
        final result = restore
            ? await repo.restoreSession()
            : await repo.signIn('fixture', 'synthetic');
        expect(
          (result as AppFailure<StaffProfile?>).message,
          contains('Sign-out could not'),
        );
        expect(auth.calls, 1);
      },
    );
  }
  for (final status in ['given', 'held', 'refused', 'missed']) {
    testWidgets('explicit $status outcome, no defaults, stable retry', (
      tester,
    ) async {
      final gateway = Capture();
      await openForm(
        tester,
        gateway,
        medicationsPage.actions.single,
        row: HmsRecord({
          'id': 'due-A',
          'status': 'overdue',
          'dose': 'prescribed',
          'medication_name': 'Fixture medication',
          'scheduled_at': '2026-12-01T10:00:00Z',
          'full_name': 'Patient A',
          'mr_number': 'MR-A',
          'encounter_id': 'A',
        }),
      );
      expect(
        find.textContaining('Prescribed dose: prescribed'),
        findsOneWidget,
      );
      expect(find.textContaining('15:00'), findsOneWidget);
      await tap(tester, 'Save');
      expect(find.text('Choose outcome'), findsOneWidget);
      expect(gateway.calls, isEmpty);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tap(tester, humanLabel(status));
      await tap(tester, 'Save');
      expect(gateway.calls, isEmpty);
      await tester.enterText(find.byType(TextFormField).first, '  ');
      await tap(tester, 'Save');
      expect(gateway.calls, isEmpty);
      await tester.enterText(
        find.byType(TextFormField).first,
        'deliberate entry',
      );
      gateway.fail = true;
      await tap(tester, 'Save');
      gateway.fail = false;
      await tap(tester, 'Save');
      expect(gateway.calls, hasLength(2));
      expect(gateway.calls.first, gateway.calls.last);
      expect(gateway.calls.first, containsPair('id', 'due-A'));
      expect(gateway.calls.first['status'], status);
      expect(
        gateway.calls.first['dose'],
        status == 'given' ? 'deliberate entry' : null,
      );
      expect(
        gateway.calls.first['reason'],
        status == 'given' ? null : 'deliberate entry',
      );
    });
  }
  testWidgets(
    'new clinical drafts remain on their own visit through switching and reopening',
    (tester) async {
      final store = MemoryStore();
      await openForm(
        tester,
        Capture(),
        notesPage(true).actions.first,
        store: store,
      );
      Future<void> visit(String id) async {
        await tester.tap(find.byTooltip('Choose Visit'));
        await tester.pumpAndSettle();
        await tap(tester, 'Patient $id');
      }

      expect(find.byType(TextFormField), findsNothing);
      await visit('A');
      await tester.enterText(find.byType(TextFormField), 'Only A');
      await visit('B');
      expect(find.text('Only A'), findsNothing);
      await tester.enterText(find.byType(TextFormField), 'Only B');
      await tap(tester, 'Close and keep draft');
      expect(store.data, hasLength(2));
      await tap(tester, 'Open');
      await visit('A');
      expect(find.text('Only A'), findsOneWidget);
      await visit('B');
      expect(find.text('Only B'), findsOneWidget);
      store.fail = true;
      await tester.enterText(find.byType(TextFormField), 'Unsaved B');
      await visit('A');
      expect(find.text('Unsaved B'), findsOneWidget);
      expect(find.textContaining('could not be saved locally'), findsOneWidget);
      store.fail = false;
      await tap(tester, 'Close and keep draft');
    },
  );
  test(
    'role menus enforce task, note, payment, draft and print restrictions',
    () {
      List<String> commands(UserRole role) =>
          pagesFor(role)
              .expand((p) => p.actions)
              .map((a) => a.command)
              .toList();
      expect(commands(UserRole.doctor), isNot(contains('complete_task')));
      expect(
        commands(UserRole.doctor),
        containsAll(['update_doctor', 'book_appointment']),
      );
      expect(
        commands(UserRole.nurse),
        containsAll([
          'complete_task',
          'correct_allergy',
          'correct_vitals',
          'correct_medication_outcome',
        ]),
      );
      expect(
        noteFields(true)[1].options,
        equals(['nursing', 'progress', 'handover']),
      );
      expect(
        commands(UserRole.billing),
        containsAll([
          'record_payment',
          'allocate_payment',
          'remove_invoice_line',
        ]),
      );
      final billing = pagesFor(UserRole.billing);
      final print = billing
          .firstWhere((p) => p.table == 'invoice_dues')
          .actions
          .last;
      final remove = billing
          .firstWhere((p) => p.table == 'line_board')
          .actions
          .first;
      for (final status in ['draft', 'issued', 'void']) {
        final row = HmsRecord({'status': status});
        expect(
          canShowAction(print, row, UserRole.billing, 'id'),
          status != 'draft',
        );
        expect(
          canShowAction(
            remove,
            row,
            UserRole.billing,
            'id',
            invoiceStatus: status,
          ),
          status == 'draft',
        );
      }
    },
  );
  test('diagnoses round-trip and numeric validation', () {
    const input = 'primary: Fixture A\nsecondary: Fixture B';
    expect(validateField(diagnosisField, input), isNull);
    expect(
      initialFieldText(diagnosisField, normalizeField(diagnosisField, input)),
      input,
    );
    expect(normalizeField(diagnosisField, ''), isEmpty);
    expect(validateField(diagnosisField, 'primary: '), isNotNull);
    final weight = vitalsPage.actions.last.fields.firstWhere(
      (f) => f.key == 'weight_kg',
    );
    for (final invalid in ['-1', '0', 'NaN', 'Infinity']) {
      expect(validateField(weight, invalid), isNotNull);
    }
    expect(normalizeField(weight, '62.5'), 62.5);
  });
}
