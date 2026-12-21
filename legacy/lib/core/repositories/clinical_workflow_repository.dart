// Assignment-scoped clinical charting and prescriber review data boundary.
import '../app_result.dart';
import '../supabase_client.dart';

abstract interface class ClinicalWorkflowGateway {
  Future<AppResult<List<Map<String, dynamic>>>> listEncounters();
  Future<AppResult<Map<String, dynamic>>> loadEncounter(String encounterId);
  Future<AppResult<List<Map<String, dynamic>>>> listLabTests();
  Future<AppResult<void>> recordVitals({
    required String encounterId,
    required Map<String, dynamic> values,
  });
  Future<AppResult<void>> recordNote({
    required String encounterId,
    required String note,
  });
  Future<AppResult<void>> recordFluid({
    required String encounterId,
    required String flowType,
    required String fluidName,
    required double volumeMl,
    required String notes,
  });
  Future<AppResult<void>> recordMedicationAdministration({
    required String encounterId,
    required String prescriptionItemId,
    required String status,
    required String doseGiven,
    required String notes,
  });
  Future<AppResult<void>> createRequest({
    required String encounterId,
    required String requestType,
    String? prescriptionItemId,
    String? labTestId,
    required Map<String, dynamic> requestData,
    required String reason,
  });
  Future<AppResult<void>> reviewRequest({
    required String requestId,
    required bool approve,
    required String notes,
  });
}

final class ClinicalWorkflowRepository implements ClinicalWorkflowGateway {
  const ClinicalWorkflowRepository();

  @override
  Future<AppResult<List<Map<String, dynamic>>>> listEncounters() async {
    try {
      final response = await supabaseClient.rpc(
        'list_clinical_staff_encounters',
      );
      return AppSuccess(_maps(response));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<Map<String, dynamic>>> loadEncounter(
    String encounterId,
  ) async {
    try {
      final response = await supabaseClient.rpc(
        'load_clinical_encounter_workflow',
        params: {'target_encounter': encounterId},
      );
      if (response is! Map) {
        throw const FormatException('The clinical record response is invalid.');
      }
      return AppSuccess(Map<String, dynamic>.from(response));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<List<Map<String, dynamic>>>> listLabTests() async {
    try {
      final response = await supabaseClient
          .from('lab_tests')
          .select('id, name, specimen')
          .eq('status', 'active')
          .order('name');
      return AppSuccess(_maps(response));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> recordVitals({
    required String encounterId,
    required Map<String, dynamic> values,
  }) async {
    try {
      await supabaseClient.rpc(
        'record_nursing_vitals',
        params: {
          'target_encounter': encounterId,
          'blood_pressure_value': values['blood_pressure'],
          'pulse_rate_value': values['pulse_rate'],
          'temperature_value': values['temperature'],
          'weight_kg_value': values['weight_kg'],
        },
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> recordNote({
    required String encounterId,
    required String note,
  }) async {
    try {
      await supabaseClient.rpc(
        'record_nursing_note',
        params: {'target_encounter': encounterId, 'note_value': note},
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> recordFluid({
    required String encounterId,
    required String flowType,
    required String fluidName,
    required double volumeMl,
    required String notes,
  }) async {
    try {
      await supabaseClient.rpc(
        'record_nursing_fluid_entry',
        params: {
          'target_encounter': encounterId,
          'flow_type_value': flowType,
          'fluid_name_value': fluidName,
          'volume_ml_value': volumeMl,
          'notes_value': notes,
        },
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> recordMedicationAdministration({
    required String encounterId,
    required String prescriptionItemId,
    required String status,
    required String doseGiven,
    required String notes,
  }) async {
    try {
      await supabaseClient.rpc(
        'record_medication_administration',
        params: {
          'target_encounter': encounterId,
          'target_prescription_item': prescriptionItemId,
          'status_value': status,
          'dose_given_value': doseGiven,
          'notes_value': notes,
        },
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> createRequest({
    required String encounterId,
    required String requestType,
    String? prescriptionItemId,
    String? labTestId,
    required Map<String, dynamic> requestData,
    required String reason,
  }) async {
    try {
      await supabaseClient.rpc(
        'create_clinical_order_request',
        params: {
          'target_encounter': encounterId,
          'request_type_value': requestType,
          'target_prescription_item': prescriptionItemId,
          'target_lab_test': labTestId,
          'request_data_value': requestData,
          'reason_value': reason,
        },
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> reviewRequest({
    required String requestId,
    required bool approve,
    required String notes,
  }) async {
    try {
      await supabaseClient.rpc(
        'review_clinical_order_request',
        params: {
          'target_request': requestId,
          'approve': approve,
          'decision_notes_value': notes,
        },
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  List<Map<String, dynamic>> _maps(Object? value) {
    if (value is! List) {
      throw const FormatException('The clinical records response is invalid.');
    }
    return value
        .map((row) {
          if (row is! Map) {
            throw const FormatException(
              'A clinical record in the response is invalid.',
            );
          }
          return Map<String, dynamic>.from(row);
        })
        .toList();
  }
}
