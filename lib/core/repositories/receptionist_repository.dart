// Reception access to patient, encounter, room, billing, claim, and print tables.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_result.dart';
import '../supabase_client.dart';
import 'repository_base.dart';

final class ReceptionistRepository extends RepositoryBase {
  const ReceptionistRepository();

  String? get currentStaffId => supabaseClient.auth.currentUser?.id;

  Future<AppResult<List<Map<String, dynamic>>>> listRows(
    String table,
    String columns, {
    String orderBy = 'created_at',
    bool ascending = false,
  }) async {
    try {
      final selectedColumns = columns
          .split(',')
          .map((field) => field.trim())
          .toList();
      final projectionColumns = selectedColumns
          .map(
            (field) => table == 'invoices' && field == 'invoice_items'
                ? 'invoice_items(description, quantity, unit_amount, line_total)'
                : field,
          )
          .toList();
      final projection = selectedColumns.contains('id')
          ? projectionColumns.join(', ')
          : 'id, ${projectionColumns.join(', ')}';
      final rows = await supabaseClient
          .from(table)
          .select(projection)
          .order(orderBy, ascending: ascending);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> lookupPatient(
    String nationalId,
  ) async {
    try {
      final rows = await supabaseClient
          .from('patients')
          .select(
            'id, medical_record_number, full_name, guardian_name, guardian_relation, national_id, phone, gender, city, address, created_at',
          )
          .eq('national_id', nationalId.trim())
          .limit(1);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listVisits(
    String patientId,
  ) async {
    try {
      final rows = await supabaseClient
          .from('encounters')
          .select('id, token_number, encounter_type, status, started_at')
          .eq('patient_id', patientId)
          .order('started_at', ascending: false);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> createEncounter({
    required String patientId,
    String? doctorId,
    String chiefComplaint = 'Follow-up consultation',
  }) async {
    final staffId = currentStaffId;
    if (staffId == null) {
      return const AppFailure('Sign in before creating an encounter.');
    }
    try {
      await supabaseClient.from('encounters').insert({
        'patient_id': patientId,
        'receptionist_id': staffId,
        'doctor_id': doctorId,
        'encounter_type': 'opd',
        'chief_complaint': chiefComplaint,
      });
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listDoctors() async {
    try {
      final rows = await supabaseClient
          .from('doctors')
          .select('id, full_name, category, specialization, status')
          .eq('status', 'active')
          .order('full_name');
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> registerPatient({
    required Map<String, dynamic> patient,
    required String chiefComplaint,
    required String encounterType,
    required String? doctorId,
  }) async {
    final staffId = currentStaffId;
    if (staffId == null) {
      return const AppFailure('Sign in before registering a patient.');
    }
    try {
      final inserted = await supabaseClient
          .from('patients')
          .insert({...patient, 'created_by': staffId})
          .select('id')
          .single();
      try {
        await supabaseClient.from('encounters').insert({
          'patient_id': inserted['id'],
          'receptionist_id': staffId,
          'doctor_id': doctorId,
          'encounter_type': encounterType,
          'chief_complaint': chiefComplaint,
        });
      } on Exception catch (error) {
        return AppFailure(
          'Patient record was saved, but encounter creation failed. Retry by adding an encounter.',
          cause: error,
        );
      }
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> createRecord(
    String table,
    Map<String, dynamic> values,
  ) async {
    final staffId = currentStaffId;
    if (staffId == null) {
      return const AppFailure('Sign in before saving a receptionist record.');
    }
    final attributedValues = Map<String, dynamic>.from(values);
    switch (table) {
      case 'invoices':
        attributedValues['created_by'] = staffId;
      case 'encounters':
        attributedValues['receptionist_id'] = staffId;
      case 'payments':
        attributedValues['received_by'] = staffId;
      case 'insurance_claims':
        attributedValues['submitted_by'] = staffId;
      case 'generated_documents':
        attributedValues['generated_by'] = staffId;
      case 'print_logs':
        attributedValues['printed_by'] = staffId;
      case 'admissions':
        attributedValues['admitted_by'] = staffId;
    }
    try {
      await supabaseClient.from(table).insert(attributedValues);
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> updateRecord(
    String table,
    String id,
    Map<String, dynamic> values,
  ) async {
    try {
      final updated = await supabaseClient
          .from(table)
          .update(values)
          .eq('id', id)
          .select('id')
          .maybeSingle();
      if (updated == null) {
        return const AppFailure(
          'No matching record was updated or your role is not permitted to change it.',
        );
      }
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> deleteRecord(String table, String id) async {
    try {
      final deleted = await supabaseClient
          .from(table)
          .delete()
          .eq('id', id)
          .select('id')
          .maybeSingle();
      if (deleted == null) {
        return const AppFailure(
          'No matching record was deleted or your role is not permitted to delete it.',
        );
      }
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Stream<List<Map<String, dynamic>>> watchTokenQueue() => supabaseClient
      .from('encounters')
      .stream(primaryKey: ['id'])
      .order('started_at', ascending: true);

  Stream<List<Map<String, dynamic>>> watchBedAvailability() => supabaseClient
      .from('beds')
      .stream(primaryKey: ['id'])
      .order('bed_number', ascending: true);

  Future<AppResult<List<Map<String, dynamic>>>> loadEncounterPatient(
    String encounterId,
  ) async {
    try {
      final rows = await supabaseClient
          .from('encounters')
          .select('id, patient_id, patients(*)')
          .eq('id', encounterId)
          .limit(1);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on PostgrestException catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }
}
