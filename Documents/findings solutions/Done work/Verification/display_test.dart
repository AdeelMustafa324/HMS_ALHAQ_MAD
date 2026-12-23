import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/document_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/lab_report.dart';
import 'package:flutter_application_1/workspace/record_widgets.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart';

const sensitive = '4e30fb19-372b-47d9-9323-e961bbc04f70';
const data = {
  'id': sensitive,
  'registered_by': sensitive,
  'file_path': 'private/$sensitive/sample.pdf',
  'encounter_id': sensitive,
  'lab_result_id': sensitive,
  'full_name': 'Fictional Patient',
  'mr_number': 'MR-731',
  'allergy_status': 'unknown',
  'gender': 'female',
  'report_title': 'Test panel',
  'test_name': 'Test panel',
  'version_number': 1,
  'uploader_name': 'Synthetic Author',
  'uploaded_at': '2026-12-15T06:00:00Z',
  'released_at': '2026-12-14T06:00:00Z',
  'test_definition': {
    'approved': true,
    'components': [
      {'code': 'NUM', 'low': 1, 'high': 100},
    ],
  },
};
final hidden = RegExp(
  r'private/|sample\.pdf|registered by|file path|[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}',
  caseSensitive: false,
);

class Fixture implements DataGateway {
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
    if (['document_board', 'patients'].contains(table)) {
      return AppSuccess([HmsRecord(Map<String, dynamic>.of(data))]);
    }
    if (table == 'lab_result_values') {
      return AppSuccess([
        HmsRecord({
          ...data,
          'result_id': sensitive,
          'component_name': 'Numeric sample',
          'component_code': 'NUM',
          'value': '101',
          'unit': 'units',
          'reference_range': null,
          'flag': 'high',
        }),
      ]);
    }
    if (table == 'encounter_board') {
      final found = filters['id'] == 'current';
      return AppSuccess([
        HmsRecord({
          'id': found ? 'current' : 'missed',
          'queue_status': found ? 'waiting' : 'no_show',
          'can_recall': !found,
          'type': 'opd',
          'status': 'open',
          'doctor_id': 'physician',
          'full_name': 'Fictional Patient',
          'mr_number': 'MR-731',
          'token_number': found ? 82 : 31,
          'doctor_name': found ? 'Current Doctor' : 'Original Doctor',
        }),
      ]);
    }
    if (table == 'notification_summary') {
      return AppSuccess([
        HmsRecord({'unread': 0, 'critical': 0}),
      ]);
    }
    if (table == 'bed_board') {
      return AppSuccess([
        for (final bed in ['401A', '401C'])
          HmsRecord({
            'id': bed,
            'ward_name': 'West',
            'room_number': '401',
            'bed_number': bed,
            'bed_condition': 'In service',
            'occupancy': 'available',
            'category': 'general',
          }),
      ]);
    }
    if (table == 'invoice_dues' || table == 'receipt_board') {
      return AppSuccess([
        HmsRecord({
          'id': 'doc',
          'full_name': 'Fictional Patient',
          'mr_number': 'MR-731',
          if (table == 'invoice_dues')
            'invoice_number': 'INV-000123'
          else
            'receipt_number': 'RCPT-000123',
          'total': 100,
          'amount': 100,
          'due': 0,
          'paid': 100,
          'status': 'issued',
        }),
      ]);
    }
    return const AppSuccess([]);
  }

  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    if (action == 'print') return CommandSaved(sensitive);
    expect(action, 'recall');
    expect(payload['id'], 'missed');
    return CommandSaved('current', existingTicket: true);
  }

  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      throw UnimplementedError();
}

Future<void> open(WidgetTester t, UserRole role, String title) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(320, 640);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(
    MaterialApp(
      home: WorkspaceShell(
        gateway: Fixture(),
        profile: StaffProfile(
          id: 'fixture',
          username: 'fixture',
          fullName: 'Simulation',
          roles: [role],
          mustChangePassword: false,
        ),
        onLogout: () {},
      ),
    ),
  );
  await t.pumpAndSettle();
  if (find.text(title).evaluate().isEmpty) {
    await t.tap(find.byTooltip('Open navigation'));
    await t.pumpAndSettle();
    if (find.text(title).evaluate().isEmpty) {
      await t.scrollUntilVisible(
        find.text(title),
        240,
        scrollable: find
            .descendant(
              of: find.byType(Drawer),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.pumpAndSettle();
    }
    final target = find.text(title).last;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'D10 observe banner for the conflicting historical row returned by the board',
    (t) async {
      final encounter = HmsRecord({
        'full_name': 'Fictional Patient',
        'mr_number': 'MR-731',
        'type': 'opd',
        'allergy_status': 'none_known',
        'allergy_review': false,
        'allergy_pending': false,
      });
      await t.pumpWidget(
        MaterialApp(home: Scaffold(body: PatientBanner(encounter))),
      );
      final negative = find
          .bySemanticsLabel('No known allergies')
          .evaluate()
          .isNotEmpty;
      debugPrint(
        'D10 banner reports No known allergies for the board projection: $negative',
      );
      expect(find.text('Allergies:'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  test('U02 D08 inspect the output of the laboratory PDF renderer', () async {
    final pdf = File('build/verify-dec24/lab.pdf');
    await pdf.parent.create(recursive: true);
    final controller = DocumentController(
      Fixture(),
      printFile: (name, bytes) async {
        await pdf.writeAsBytes(bytes);
        return true;
      },
    );
    final page = pagesFor(UserRole.laboratory)
        .firstWhere((p) => p.table == 'released_reports');
    final result = await controller.printRecord(
      page,
      HmsRecord(Map<String, dynamic>.of(data)),
    );
    expect(result, isA<AppSuccess<void>>());
    final bundled = File('C:/Program Files/Git/ucrt64/bin/pdftotext.exe');
    final converter =
        Platform.environment['PDFTOTEXT'] ??
        (bundled.existsSync() ? bundled.path : 'pdftotext');
    final run = await Process.run(converter, ['-layout', pdf.path, '-']);
    expect(run.exitCode, 0);
    final text = run.stdout.toString().replaceAll(RegExp(r'\s+'), ' ');
    expect(text, contains('MR-731'));
    expect(text, contains('Numeric sample'));
    expect(text, isNot(matches(hidden)));
    debugPrint(
      'D08 PDF reports missing range for numeric definition: ${text.contains("No approved range")}',
    );
  });
  for (final role in UserRole.values) {
    for (final page in pagesFor(
      role,
    ).where((p) => ['patients', 'document_board'].contains(p.table))) {
      testWidgets(
        'U02 ${role.name} ${page.title} hides paths and keys in details and copy',
        (t) async {
          String? copied;
          final messenger = t.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(SystemChannels.platform, (
            call,
          ) async {
            if (call.method == 'Clipboard.setData') {
              copied = call.arguments['text'];
            }
            if (call.method == 'Clipboard.hasStrings') return {'value': false};
            return null;
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(
              SystemChannels.platform,
              null,
            ),
          );
          await open(t, role, page.title);
          final menu = find.byTooltip('Record actions').first;
          await t.ensureVisible(menu);
          await t.tap(menu);
          await t.pumpAndSettle();
          await t.tap(find.text('View details').first);
          await t.pumpAndSettle();
          final area = find.byType(SelectionArea);
          expect(area, findsOneWidget);
          final text = t
              .widgetList<RichText>(
                find.descendant(of: area, matching: find.byType(RichText)),
              )
              .map((w) => w.text.toPlainText())
              .join(' ');
          expect(text, contains('MR-731'));
          expect(text, isNot(matches(hidden)));
          expect(find.bySemanticsLabel(hidden), findsNothing);
          final target = find
              .descendant(of: area, matching: find.byType(RichText))
              .first;
          await t.tap(target);
          for (final key in [
            LogicalKeyboardKey.keyA,
            LogicalKeyboardKey.keyC,
          ]) {
            await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
            await t.sendKeyEvent(key);
            await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
            await t.pumpAndSettle();
          }
          expect(copied, contains('MR-731'));
          expect(copied, isNot(matches(hidden)));
          expect(t.takeException(), isNull);
        },
      );
    }
  }
  testWidgets('D08 observe missing text when approved numeric limits exist', (
    t,
  ) async {
    final report = HmsRecord({
      'test_name': 'Training panel',
      'version_number': 1,
      'test_definition': {
        'approved': true,
        'components': [
          {'code': 'NUM', 'low': 1, 'high': 100},
        ],
      },
      'components': [
        {
          'component_name': 'Numeric sample',
          'component_code': 'NUM',
          'value': '101',
          'unit': 'units',
          'flag': 'high',
          'reference_range': null,
        },
      ],
    });
    await t.pumpWidget(MaterialApp(home: Scaffold(body: LabValues(report))));
    expect(find.textContaining('Low 1'), findsOneWidget);
    expect(find.textContaining('High 100'), findsOneWidget);
    final contradictory = find.text('No approved range').evaluate().isNotEmpty;
    debugPrint(
      'D08 shows "No approved range" alongside approved numeric limits: $contradictory',
    );
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'F09 second desk can open the active ticket after duplicate recall',
    (t) async {
      await open(t, UserRole.receptionist, 'Visits and Queue');
      Future<void> press(String label) async {
        final button = find.text(label).last;
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
      }

      await press('Recall');
      await t.enterText(find.byType(TextField).last, 'Returned to reception');
      await press('Save');
      expect(find.text('Active ticket found'), findsOneWidget);
      await press('Open visit');
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('Visit details')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.textContaining('82', findRichText: true),
        ),
        findsWidgets,
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('U11 both bed numbers appear in separate phone titles', (
    t,
  ) async {
    await open(t, UserRole.receptionist, 'Bed Board');
    for (final bed in ['401A', '401C']) {
      expect(find.text('West · Bed $bed'), findsOneWidget);
    }
    expect(t.takeException(), isNull);
  });
  for (final invoice in [true, false]) {
    final title = invoice ? 'Invoices' : 'Collect Payment';
    testWidgets(
      'U03 single reference and visible patient on $title at 320 px',
      (t) async {
        await open(
          t,
          invoice ? UserRole.billing : UserRole.receptionist,
          title,
        );
        for (final text in [
          invoice ? 'INV-000123' : 'RCPT-000123',
          'Fictional Patient',
          'MR-731',
        ]) {
          final item = find.textContaining(text);
          expect(item, findsOneWidget);
          expect(t.getRect(item).right, lessThanOrEqualTo(320));
          expect(t.getRect(item).bottom, lessThanOrEqualTo(640));
        }
        expect(t.takeException(), isNull);
      },
    );
  }
}
