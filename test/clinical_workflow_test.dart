import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/clinical_encounter_page.dart';
import 'package:flutter_application_1/core/repositories/clinical_workflow_repository.dart';

void main() {
  const encounter = {
    'encounter_id': 'encounter-1',
    'patient_name': 'Test Patient',
    'medical_record_number': 'MR-1',
    'chief_complaint': 'Recovery',
  };

  testWidgets('nurse can record fluid input but cannot request new orders', (
    tester,
  ) async {
    final gateway = _FakeClinicalWorkflowGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: ClinicalEncounterPage(
          encounter: encounter,
          workspaceRole: UserRole.nurse,
          gateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test Patient'), findsNWidgets(2));
    expect(find.text('Fluid input / output'), findsOneWidget);
    expect(find.text('Request lab test'), findsNothing);
    expect(find.text('Request medication change'), findsNothing);

    await tester.scrollUntilVisible(find.text('Record input'), 400);
    await tester.tap(find.text('Record input'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'IV fluids');
    await tester.enterText(find.byType(TextFormField).at(1), '500');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(gateway.lastFlowType, 'input');
    expect(gateway.lastFluidName, 'IV fluids');
    expect(gateway.lastVolumeMl, 500);
  });

  testWidgets('Head Nurse can request a lab test', (tester) async {
    final gateway = _FakeClinicalWorkflowGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: ClinicalEncounterPage(
          encounter: encounter,
          workspaceRole: UserRole.headNurse,
          gateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Request lab test'), 400);
    expect(find.text('Request lab test'), findsOneWidget);
    expect(find.text('Request medication change'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Record administration'), 400);
    expect(find.text('Record administration'), findsOneWidget);
  });

  testWidgets('Consultant can approve a pending clinical request', (
    tester,
  ) async {
    final gateway = _FakeClinicalWorkflowGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalRequestReviewPanel(
            encounterId: 'encounter-1',
            gateway: gateway,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Approve and order'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(gateway.reviewedRequest, 'request-1');
    expect(gateway.approvedRequest, isTrue);
  });
}

class _FakeClinicalWorkflowGateway implements ClinicalWorkflowGateway {
  String? lastFlowType;
  String? lastFluidName;
  double? lastVolumeMl;
  String? reviewedRequest;
  bool? approvedRequest;

  @override
  Future<AppResult<List<Map<String, dynamic>>>> listEncounters() async =>
      const AppSuccess([]);

  @override
  Future<AppResult<Map<String, dynamic>>> loadEncounter(
    String encounterId,
  ) async => const AppSuccess({
    'encounter': {'id': 'encounter-1', 'chief_complaint': 'Recovery'},
    'patient': {
      'full_name': 'Test Patient',
      'medical_record_number': 'MR-1',
      'gender': 'other',
    },
    'location': {
      'ward': 'Medical Ward',
      'room': '101',
      'bed': 'A',
      'admitted_at': 'Today',
    },
    'vitals': [],
    'notes': [],
    'fluids': [],
    'medications': [
      {
        'id': 'prescription-item-1',
        'medicine_name': 'Prescribed medicine',
        'strength_dose': '10 mg',
        'frequency': 'Once',
        'route': 'Injection',
        'duration': 'One dose',
        'administrations': [],
      },
    ],
    'requests': [
      {
        'id': 'request-1',
        'request_type': 'lab_test',
        'request_data': {},
        'reason': 'Clinical review',
        'status': 'pending',
        'requested_by': 'Head Nurse',
      },
    ],
  });

  @override
  Future<AppResult<List<Map<String, dynamic>>>> listLabTests() async =>
      const AppSuccess([
        {'id': 'test-1', 'name': 'Blood test'},
      ]);

  @override
  Future<AppResult<void>> recordVitals({
    required String encounterId,
    required Map<String, dynamic> values,
  }) async => const AppSuccess(null);

  @override
  Future<AppResult<void>> recordNote({
    required String encounterId,
    required String note,
  }) async => const AppSuccess(null);

  @override
  Future<AppResult<void>> recordFluid({
    required String encounterId,
    required String flowType,
    required String fluidName,
    required double volumeMl,
    required String notes,
  }) async {
    lastFlowType = flowType;
    lastFluidName = fluidName;
    lastVolumeMl = volumeMl;
    return const AppSuccess(null);
  }

  @override
  Future<AppResult<void>> recordMedicationAdministration({
    required String encounterId,
    required String prescriptionItemId,
    required String status,
    required String doseGiven,
    required String notes,
  }) async => const AppSuccess(null);

  @override
  Future<AppResult<void>> createRequest({
    required String encounterId,
    required String requestType,
    String? prescriptionItemId,
    String? labTestId,
    required Map<String, dynamic> requestData,
    required String reason,
  }) async => const AppSuccess(null);

  @override
  Future<AppResult<void>> reviewRequest({
    required String requestId,
    required bool approve,
    required String notes,
  }) async {
    reviewedRequest = requestId;
    approvedRequest = approve;
    return const AppSuccess(null);
  }
}
