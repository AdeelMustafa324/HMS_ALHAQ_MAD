// Consultant data access boundary for the logged-in doctor's assigned encounters.
import '../app_result.dart';
import '../supabase_client.dart';
import 'repository_base.dart';

final class ConsultantRepository extends RepositoryBase {
  const ConsultantRepository();

  Future<AppResult<Map<String, dynamic>?>> resolveDoctor() async {
    final userId = supabaseClient.auth.currentUser?.id;
    if (userId == null) {
      return const AppFailure('Sign in to load consultant records.');
    }

    try {
      final profile = await supabaseClient
          .from('staff_profiles')
          .select('role, status')
          .eq('id', userId)
          .maybeSingle();
      if (profile == null ||
          profile['role'] != 'consultant' ||
          profile['status'] != 'active') {
        return const AppFailure('An active consultant account is required.');
      }

      final doctor = await supabaseClient
          .from('doctors')
          .select('id, full_name, category, specialization, status')
          .eq('staff_profile_id', userId)
          .maybeSingle();
      if (doctor == null) return const AppSuccess(null);
      if (doctor['status'] != 'active') {
        return const AppFailure('The linked doctor profile is not active.');
      }
      return AppSuccess(Map<String, dynamic>.from(doctor));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Stream<List<Map<String, dynamic>>> watchQueue(String doctorId) =>
      supabaseClient
          .from('encounters')
          .stream(primaryKey: ['id'])
          .eq('doctor_id', doctorId)
          .order('started_at', ascending: true)
          .asyncMap((_) async {
            final rows = await supabaseClient
                .from('encounters')
                .select(
                  'id, patient_id, doctor_id, token_number, encounter_type, chief_complaint, status, started_at, patients(id, medical_record_number, full_name, gender, phone)',
                )
                .eq('doctor_id', doctorId)
                .order('started_at', ascending: true);
            return List<Map<String, dynamic>>.from(rows);
          });

  Future<AppResult<List<Map<String, dynamic>>>> loadQueue(
    String doctorId,
  ) async {
    try {
      final rows = await supabaseClient
          .from('encounters')
          .select(
            'id, patient_id, doctor_id, token_number, encounter_type, chief_complaint, status, started_at, patients(id, medical_record_number, full_name, gender, phone)',
          )
          .eq('doctor_id', doctorId)
          .order('started_at', ascending: true);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> loadHistory({
    required String doctorId,
    required String patientId,
  }) async {
    try {
      final rows = await supabaseClient
          .from('encounters')
          .select(
            'id, token_number, encounter_type, chief_complaint, status, started_at, consultation_notes(medical_history, clinical_examination, provisional_diagnosis, treatment_plan, follow_up_remarks), triage_vitals(blood_pressure, pulse_rate, temperature, weight_kg)',
          )
          .eq('doctor_id', doctorId)
          .eq('patient_id', patientId)
          .order('started_at', ascending: false);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>>> loadConsultation(
    String encounterId,
  ) async {
    try {
      final row = await supabaseClient
          .from('encounters')
          .select(
            'id, chief_complaint, patients(full_name, medical_record_number, gender, phone), triage_vitals(blood_pressure, pulse_rate, temperature, weight_kg), consultation_notes(medical_history, clinical_examination, provisional_diagnosis, treatment_plan, follow_up_remarks)',
          )
          .eq('id', encounterId)
          .single();
      return AppSuccess(row);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> loadLabTests() async {
    try {
      final rows = await supabaseClient
          .from('lab_tests')
          .select('id, name, specimen')
          .eq('status', 'active')
          .order('name');
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> loadPrescriptions(
    String encounterId,
  ) async {
    try {
      final rows = await supabaseClient
          .from('prescriptions')
          .select('id, issued_at, prescription_items(*)')
          .eq('encounter_id', encounterId)
          .order('issued_at', ascending: false);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> loadLabResults(
    String encounterId,
  ) async {
    try {
      final rows = await supabaseClient
          .from('lab_orders')
          .select(
            'id, status, ordered_at, lab_tests(name), lab_results(parameter_name, result_value, flag, observations)',
          )
          .eq('encounter_id', encounterId)
          .order('ordered_at', ascending: false);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, List<Map<String, dynamic>>>>>
  loadFeeAndRooms() async {
    try {
      final fees = await supabaseClient
          .from('fee_schedules')
          .select('id, service_name, amount')
          .eq('status', 'active')
          .order('service_name');
      final rooms = await supabaseClient
          .from('rooms')
          .select(
            'id, room_number, room_type, daily_rate, status, wards(name), '
            'beds(id, bed_number, daily_rate, status)',
          )
          .eq('status', 'available')
          .order('room_number');
      return AppSuccess({
        'fees': List<Map<String, dynamic>>.from(fees),
        'rooms': List<Map<String, dynamic>>.from(rooms),
      });
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>?>> loadDecision(
    String encounterId,
  ) async {
    try {
      final row = await supabaseClient
          .from('consultant_encounter_decisions')
          .select()
          .eq('encounter_id', encounterId)
          .maybeSingle();
      return AppSuccess(row == null ? null : Map<String, dynamic>.from(row));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>?>> loadDocument({
    required String encounterId,
    required String documentType,
  }) async {
    try {
      final row = await supabaseClient
          .from('consultant_documents')
          .select('id, content')
          .eq('encounter_id', encounterId)
          .eq('document_type', documentType)
          .maybeSingle();
      return AppSuccess(row == null ? null : Map<String, dynamic>.from(row));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> saveConsultation({
    required String encounterId,
    required Map<String, dynamic> vitals,
    required Map<String, dynamic> note,
  }) async {
    try {
      await supabaseClient.rpc(
        'save_consultation',
        params: {
          'target_encounter': encounterId,
          'vitals_data': vitals,
          'note_data': note,
        },
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> savePrescription({
    required String encounterId,
    required List<Map<String, String>> items,
  }) async {
    try {
      await supabaseClient.rpc(
        'save_consultant_prescription',
        params: {'target_encounter': encounterId, 'items_data': items},
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> saveLabOrders({
    required String encounterId,
    required String doctorId,
    required List<String> testIds,
  }) async {
    try {
      await supabaseClient
          .from('lab_orders')
          .upsert(
            testIds
                .map(
                  (testId) => {
                    'encounter_id': encounterId,
                    'lab_test_id': testId,
                    'ordered_by': doctorId,
                  },
                )
                .toList(),
            onConflict: 'encounter_id,lab_test_id',
          );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> saveDecision({
    required String encounterId,
    required String doctorId,
    required String? feeScheduleId,
    required bool feeWaived,
    required String routingDecision,
    required String? roomId,
    required String reason,
  }) async {
    try {
      await supabaseClient.from('consultant_encounter_decisions').upsert({
        'encounter_id': encounterId,
        'doctor_id': doctorId,
        'fee_schedule_id': feeScheduleId,
        'fee_waived': feeWaived,
        'routing_decision': routingDecision,
        'room_id': roomId,
        'reason': reason,
      }, onConflict: 'encounter_id');
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> saveDocument({
    required String encounterId,
    required String doctorId,
    required String documentType,
    required String content,
  }) async {
    try {
      await supabaseClient.from('consultant_documents').upsert({
        'encounter_id': encounterId,
        'doctor_id': doctorId,
        'document_type': documentType,
        'content': content,
      }, onConflict: 'encounter_id,document_type');
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }
}
