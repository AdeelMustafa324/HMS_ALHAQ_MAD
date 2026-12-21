import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'print_assets.dart';

import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/repositories/draft_store.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/workflow_form.dart';
import 'package:flutter_application_1/workspace/workspace_controller.dart';
import 'package:flutter_application_1/workspace/visit_printing.dart';
import 'package:flutter_application_1/workspace/history_dashboard.dart';

class MemoryDraftStore implements DraftStore {
  final values = <String, String>{};
  Completer<void>? holdWrite;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    await holdWrite?.future;
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class CompletionGateway implements DataGateway {
  final payloads = <Map<String, dynamic>>[];
  bool saveSucceeds = false;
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
    if (table == 'encounter_board') {
      return AppSuccess([
        HmsRecord({
          'id': 'visit',
          'patient_id': 'patient',
          'full_name': 'Synthetic patient',
          'mr_number': 'MR-TEST',
          'doctor_id': 'doctor',
          'department_id': 'department',
        }),
      ]);
    }
    if (table == 'clinical_notes') {
      return AppSuccess([
        HmsRecord({
          'id': 'signed',
          'note_type': 'consultation',
          'content': 'Signed fixture',
          'signed_at': '2026-12-15T06:00:00Z',
        }),
        HmsRecord({
          'id': 'draft',
          'note_type': 'consultation',
          'content': 'DO NOT PRINT DRAFT',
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
    payloads.add(Map.of(payload));
    return saveSucceeds
        ? const AppSuccess(null)
        : const AppFailure('Try again');
  }

  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      command('security', action, payload);
}

void main() {
  loadTestPrintAssets();
  test('draft namespace separates staff, projects and records', () {
    final base = draftKey(
      'project-a',
      'doctor-a',
      'clinical',
      'save_note',
      'record-a',
    );
    expect(
      base,
      isNot(
        draftKey('project-a', 'doctor-b', 'clinical', 'save_note', 'record-a'),
      ),
    );
    expect(
      base,
      isNot(
        draftKey('project-b', 'doctor-a', 'clinical', 'save_note', 'record-a'),
      ),
    );
    expect(
      base,
      isNot(
        draftKey('project-a', 'doctor-a', 'clinical', 'save_note', 'record-b'),
      ),
    );
  });
  test('confirmed save cleanup waits for pending autosave and cannot resurrect data', () async {
    final store = MemoryDraftStore()..holdWrite = Completer<void>();
    final session = DraftSession(store, 'key');
    session.update({'content': 'Synthetic draft'});
    final writing = session.flush();
    final clearing = session.clear();
    store.holdWrite!.complete();
    await writing;
    await clearing;
    expect(store.values, isEmpty);
    session.update({'content': 'Late callback'});
    await session.flush();
    expect(store.values, isEmpty);
    session.dispose();
  });
  testWidgets(
    'clinical draft survives reopening and clears only after confirmed save',
    (tester) async {
      final store = MemoryDraftStore();
      final gateway = CompletionGateway();
      final controller = WorkspaceController(gateway);
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => WorkflowForm(
                      action: const WorkAction(
                        'Write note',
                        'save_note',
                        fields: [
                          FormFieldSpec(
                            'content',
                            'Clinical note',
                            kind: 'multiline',
                          ),
                        ],
                      ),
                      controller: controller,
                      schema: 'clinical',
                      record: HmsRecord({'id': 'note'}),
                      draftOwner: 'doctor',
                      draftStore: store,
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
      }

      await open();
      await tester.enterText(
        find.byType(TextFormField),
        'Synthetic recoverable note',
      );
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(store.values, hasLength(1));
      final request = jsonDecode(store.values.values.single)['request_id'];
      await tester.tap(find.text('Close and keep draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic recoverable note'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(store.values, hasLength(1));
      expect(gateway.payloads.last['request_id'], request);
      gateway.saveSucceeds = true;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.values, isEmpty);
      expect(gateway.payloads.last['request_id'], request);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
  test('consultation loading excludes unsigned notes', () async {
    final response = await loadVisitPrintData(
      CompletionGateway(),
      'visit',
      consultation: true,
    );
    final notes = (response as AppSuccess<VisitPrintData>).data.notes;
    expect(notes.map((n) => n.text('content')), ['Signed fixture']);
  });
  test('token and long consultation produce reviewable PDF artifacts', () async {
    final visit = HmsRecord({
      'id': 'visit',
      'full_name': 'نمونہ مریض',
      'mr_number': 'MR-TEST-0001',
      'token_number': 42,
      'type': 'opd',
      'priority': 'routine',
      'allergy_status': 'unknown',
      'started_at': '2026-12-15T06:00:00Z',
    });
    final notes = [
      HmsRecord({
        'id': 'note',
        'note_type': 'consultation',
        'signed_at': '2026-12-15T06:05:00Z',
        'content':
            'BEGIN SIGNED NOTE\nیہ صرف ایک نمونہ ہے۔\n${List.filled(120, 'Synthetic consultation text for pagination and wrapping. This is not a medical recommendation.').join('\n')}\nEND SIGNED NOTE',
      }),
    ];
    final data = VisitPrintData(
      visit,
      'Synthetic doctor',
      'Synthetic department',
      notes,
    );
    const output = 'build/print_samples';
    if (!kIsWeb) await Directory(output).create(recursive: true);
    for (final consultation in [false, true]) {
      final bytes = await buildVisitPdf(data, consultation: consultation);
      expect(utf8.decode(bytes.take(4).toList()), '%PDF');
      if (!kIsWeb) {
        await File('$output/${consultation ? 'consultation' : 'token'}.pdf')
            .writeAsBytes(bytes);
      }
    }
  });
  testWidgets('populated dashboard and timeline fit a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardPanel(
            gateway: CompletionGateway(),
            preview: false,
            metrics: [
              HmsRecord({
                'id': 'visits',
                'metric': 'Visits today',
                'value': 123,
              }),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('123'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EncounterTimeline(
            gateway: CompletionGateway(),
            patient: HmsRecord({
              'id': 'visit',
              'patient_id': 'patient',
              'full_name': 'Synthetic patient',
              'mr_number': 'MR-TEST',
              'allergy_status': 'known',
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No history yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
