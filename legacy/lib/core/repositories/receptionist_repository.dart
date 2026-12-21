// Reception access to patient, encounter, room, billing, claim, and print tables.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_result.dart';
import '../patient_identity.dart';
import '../supabase_client.dart';
import 'repository_base.dart';

final class ReceptionistRepository extends RepositoryBase {
  const ReceptionistRepository();

  String? get currentStaffId => supabaseClient.auth.currentUser?.id;

  Future<List<Map<String, dynamic>>> listInvoiceReceipts(
    String invoiceId,
  ) async => await supabaseClient
      .from('payments')
      .select('id, amount, payment_mode, status, event_type, paid_at')
      .eq('invoice_id', invoiceId)
      .order('paid_at', ascending: false);

  Future<String> addCharge(
    String id,
    String key,
    String label,
    String amount,
  ) => supabaseClient.rpc<String>(
    'add_manual_charge',
    params: {
      'target_invoice': id,
      'request_id': key,
      'label': label,
      'charge': amount,
    },
  );

  Future<List<Map<String, dynamic>>> cashierInvoices(String search) async {
    var query = supabaseClient.from('cashier_invoices').select();
    if (search.isNotEmpty) {
      query = isMedicalRecordNumber(search)
          ? query.eq('medical_record_number', search.toUpperCase())
          : query.eq('invoice_number', search);
    }
    return await query.order('issued_at', ascending: false).limit(100);
  }

  Future<String> settleInvoice(
    String id,
    String key,
    String kind,
    String amount,
    String method,
  ) => supabaseClient.rpc<String>(
    'settle_invoice',
    params: {
      'target_invoice': id,
      'request_id': key,
      'event_kind': kind,
      'entered_amount': amount,
      'tender': method,
    },
  );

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
    String identifier,
  ) async {
    try {
      final byMr = isMedicalRecordNumber(identifier);
      final value = byMr
          ? identifier.trim().toUpperCase()
          : canonicalNationalId(identifier);
      if (value == null) {
        return const AppFailure('Enter a CNIC, B-Form or MR number.');
      }
      final rows = await supabaseClient
          .from('patients')
          .select(
            'id, medical_record_number, full_name, guardian_name, guardian_relation, national_id, phone, gender, city, address, created_at',
          )
          .eq(byMr ? 'medical_record_number' : 'national_id', value)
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

  Future<AppResult<Map<String, dynamic>>> registerPatient({
    required String requestKey,
    required String? bedId,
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
      final receipt = await supabaseClient.rpc<Map<String, dynamic>>(
        'register_patient_encounter',
        params: {
          'request_key': requestKey,
          'patient_details': patient,
          'complaint': chiefComplaint,
          'visit_type': encounterType,
          'assigned_doctor': doctorId,
          'selected_bed': bedId,
        },
      );
      return AppSuccess(receipt);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listAvailableBeds() async {
    try {
      final rows = await supabaseClient
          .from('beds')
          .select('id, bed_number, rooms(room_number, wards(name))')
          .eq('status', 'available')
          .order('bed_number');
      return AppSuccess(rows);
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

  Stream<List<Map<String, dynamic>>> watchTokenQueue(DateTime since) =>
      supabaseClient
          .from('encounters')
          .stream(primaryKey: ['id'])
          .gte('started_at', since.toUtc().toIso8601String())
          .asyncMap((_) async {
            final rows = await supabaseClient.rpc<List<dynamic>>(
              'active_reception_queue',
            );
            return List<Map<String, dynamic>>.from(rows);
          });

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
