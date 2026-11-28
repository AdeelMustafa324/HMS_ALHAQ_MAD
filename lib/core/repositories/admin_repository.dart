// Admin data access boundary; staff credential operations are Edge Function-only.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../admin/models/staff_account_draft.dart';
import '../../admin/models/admin_record_definition.dart';
import '../../admin/models/staff_member.dart';
import '../app_result.dart';
import '../supabase_client.dart';
import 'repository_base.dart';

final class AdminRepository extends RepositoryBase {
  const AdminRepository();

  static const _adminTables = <String, Set<String>>{
    'doctors': {'full_name', 'category', 'specialization', 'status'},
    'rooms': {'room_number', 'room_type', 'daily_rate', 'status'},
    'insurance_providers': {'name', 'contact_info', 'status'},
    'lab_tests': {'code', 'name', 'specimen', 'status'},
    'fee_schedules': {
      'fee_code',
      'service_name',
      'amount',
      'effective_from',
      'effective_until',
      'status',
    },
    'procedure_checklists': {'code', 'procedure_name', 'status'},
    'audit_logs': {},
    'print_logs': {},
    'admin_operational_report_summary': {},
  };

  static const _adminSelects = <String, String>{
    'doctors': 'id, full_name, category, specialization, status',
    'rooms': 'id, room_number, room_type, daily_rate, status',
    'insurance_providers': 'id, name, contact_info, status',
    'lab_tests': 'id, code, name, specimen, status',
    'fee_schedules': 'id, fee_code, service_name, amount, effective_from, effective_until, status',
    'procedure_checklists': 'id, code, procedure_name, status',
    'audit_logs': 'id, actor_username, action, table_name, record_id, changed_columns, occurred_at',
    'print_logs':
        'id, document_type, printed_by, patient_id, encounter_id, printed_at',
    'admin_operational_report_summary':
        'report_date, encounter_count, collected_amount, lab_order_count',
    'admin_dashboard_summary':
        'registrations_today, occupancy_rate, revenue_today, active_ot_cases',
    'admin_doctor_load': 'doctor_id, doctor_name, category, encounters_today',
  };

  static const _adminSearchColumns = <String, List<String>>{
    'doctors': ['full_name', 'category', 'specialization', 'status'],
    'rooms': ['room_number', 'room_type', 'status'],
    'insurance_providers': ['name', 'contact_info', 'status'],
  };

  Future<AppResult<List<Map<String, dynamic>>>> listAdminRecords(
    String table, {
    String? orderBy,
    bool ascending = false,
    String? searchQuery,
  }) async {
    final columns = _adminSelects[table];
    if (columns == null) {
      return AppFailure('This Admin data source is not available.');
    }
    try {
      final query = searchQuery?.trim() ?? '';
      final searchColumns = _adminSearchColumns[table];
      if (query.isNotEmpty && searchColumns != null) {
        final matches = <String, Map<String, dynamic>>{};
        for (final column in searchColumns) {
          final rows = await supabaseClient
              .from(table)
              .select(columns)
              .ilike(column, '%$query%');
          for (final row in rows) {
            matches[row['id'] as String] = Map<String, dynamic>.from(row);
          }
        }
        final rows = matches.values.toList();
        if (orderBy != null && orderBy.isNotEmpty) {
          rows.sort((left, right) {
            final comparison = (left[orderBy]?.toString() ?? '').compareTo(
              right[orderBy]?.toString() ?? '',
            );
            return ascending ? comparison : -comparison;
          });
        }
        return AppSuccess(rows);
      }
      final rows = orderBy == null || orderBy.isEmpty
          ? await supabaseClient.from(table).select(columns)
          : await supabaseClient
                .from(table)
                .select(columns)
                .order(orderBy, ascending: ascending);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listDoctors() async {
    try {
      final rows = await supabaseClient
          .from('doctors')
          .select('*, staff_profiles(id, username, full_name, role, status)')
          .order('full_name');
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listAvailableConsultants()
  async {
    try {
      final profiles = await supabaseClient
          .from('staff_profiles')
          .select('id, username, full_name, role, status')
          .eq('role', 'consultant')
          .eq('status', 'active')
          .order('full_name');
      final linkedRows = await supabaseClient
          .from('doctors')
          .select('staff_profile_id')
          .not('staff_profile_id', 'is', null);
      final linkedIds = linkedRows
          .map((row) => row['staff_profile_id'] as String?)
          .whereType<String>()
          .toSet();
      return AppSuccess(
        List<Map<String, dynamic>>.from(profiles)
            .where((profile) => !linkedIds.contains(profile['id']))
            .toList(),
      );
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listConsultantAccounts() async {
    try {
      final rows = await supabaseClient
          .from('staff_profiles')
          .select('id, username, full_name, role, status')
          .eq('role', 'consultant')
          .order('full_name');
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<String>>> listDoctorColumns() async {
    try {
      final rows = await supabaseClient.rpc('admin_doctor_columns');
      return AppSuccess(List<String>.from(rows as List));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>>> saveDoctor({
    String? doctorId,
    required Map<String, dynamic> values,
    String? existingStaffId,
    StaffAccountDraft? newLogin,
  }) async {
    String? createdStaffId;
    try {
      var staffId = existingStaffId;
      if (newLogin != null) {
        final response = await supabaseClient.functions.invoke(
          'create-staff',
          body: {
            'username': newLogin.username,
            'full_name': newLogin.fullName,
            'password': newLogin.password,
            'role': 'consultant',
            'status': 'active',
          },
        );
        final responseData = response.data;
        if (responseData is! Map ||
            responseData['staff'] is! Map ||
            (responseData['staff'] as Map)['id'] is! String) {
          throw const FormatException(
            'The account service did not return a staff account.',
          );
        }
        staffId = (responseData['staff'] as Map)['id'] as String;
        createdStaffId = staffId;
      }

      final payload = <String, dynamic>{
        ...values,
        'staff_profile_id': staffId,
      };
      final row = doctorId == null
          ? await supabaseClient.from('doctors').insert(payload).select().single()
          : await supabaseClient
              .from('doctors')
              .update(payload)
              .eq('id', doctorId)
              .select()
              .single();
      return AppSuccess(Map<String, dynamic>.from(row));
    } on Exception catch (error) {
      if (createdStaffId != null) {
        try {
          await supabaseClient.functions.invoke(
            'delete-staff',
            body: {'staff_id': createdStaffId},
          );
        } on Exception catch (cleanupError) {
          return AppFailure(
            'The doctor profile could not be saved, and the newly created '
            'login could not be removed. Ask an administrator to review it.',
            cause: cleanupError,
          );
        }
      }
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>>> createAdminRecord(
    String table,
    Map<String, dynamic> values,
  ) async {
    final allowedFields = _adminTables[table];
    if (allowedFields == null || allowedFields.isEmpty) {
      return AppFailure('This Admin data source is read-only.');
    }
    if (!_containsOnlyFields(values, allowedFields)) {
      return AppFailure('The submitted fields are not valid for this record.');
    }
    try {
      final row = await supabaseClient
          .from(table)
          .insert(values)
          .select(_adminSelects[table]!)
          .single();
      return AppSuccess(row);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>>> updateAdminRecord(
    String table,
    String id,
    Map<String, dynamic> values,
  ) async {
    final allowedFields = _adminTables[table];
    if (allowedFields == null ||
        allowedFields.isEmpty ||
        !_containsOnlyFields(values, allowedFields)) {
      return AppFailure('The submitted record cannot be updated.');
    }
    try {
      final row = await supabaseClient
          .from(table)
          .update(values)
          .eq('id', id)
          .select(_adminSelects[table]!)
          .single();
      return AppSuccess(row);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> deleteAdminRecord(String table, String id) async {
    final allowedFields = _adminTables[table];
    if (allowedFields == null || allowedFields.isEmpty) {
      return AppFailure('This Admin data source is read-only.');
    }
    try {
      await supabaseClient.from(table).delete().eq('id', id);
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> saveRecord(
    AdminRecordDefinition definition,
    Map<String, dynamic> values, {
    String? id,
  }) async {
    final result = id == null
        ? await createAdminRecord(definition.table, values)
        : await updateAdminRecord(definition.table, id, values);
    return switch (result) {
      AppSuccess<Map<String, dynamic>>() => const AppSuccess(null),
      AppFailure<Map<String, dynamic>>(:final message, :final cause) =>
        AppFailure(message, cause: cause),
    };
  }

  bool _containsOnlyFields(
    Map<String, dynamic> values,
    Set<String> allowedFields,
  ) => values.isNotEmpty && values.keys.every(allowedFields.contains);

  Future<AppResult<List<StaffMember>>> listStaff() async {
    try {
      final linkedRows = await supabaseClient
          .from('doctors')
          .select('staff_profile_id')
          .not('staff_profile_id', 'is', null);
      final linkedIds = linkedRows
          .map((row) => row['staff_profile_id'] as String?)
          .whereType<String>()
          .toSet();
      final records = await supabaseClient
          .from('staff_profiles')
          .select('id, username, full_name, role, status, last_login_at')
          .order('full_name');
      return AppSuccess(
        records.map((record) {
          final member = StaffMember.fromJson(record);
          return member.copyWith(
            hasDoctorProfile:
                member.role == 'consultant' && linkedIds.contains(member.id),
          );
        }).toList(),
      );
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<StaffMember>> createStaff(StaffAccountDraft draft) async {
    try {
      final response = await supabaseClient.functions.invoke(
        'create-staff',
        body: {
          'username': draft.username,
          'full_name': draft.fullName,
          'password': draft.password,
          'role': draft.role,
          'status': draft.status,
        },
      );
      final data = response.data;
      if (data is! Map || data['staff'] is! Map) {
        throw const FormatException(
          'The account service did not return the new staff profile.',
        );
      }
      return AppSuccess(
        StaffMember.fromJson(Map<String, dynamic>.from(data['staff'] as Map)),
      );
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> resetStaffPassword(String staffId, String password) =>
      _invokeStaffFunction('reset-password', {
        'staff_id': staffId,
        'password': password,
      });

  Future<AppResult<void>> setStaffStatus(String staffId, String status) =>
      _invokeStaffFunction('set-staff-status', {
        'staff_id': staffId,
        'status': status,
      });

  Future<AppResult<void>> deleteStaff(String staffId) =>
      _invokeStaffFunction('delete-staff', {'staff_id': staffId});

  Future<AppResult<void>> _invokeStaffFunction(
    String functionName,
    Map<String, dynamic> body,
  ) async {
    try {
      await supabaseClient.functions.invoke(functionName, body: body);
      return const AppSuccess(null);
    } on FunctionException catch (error) {
      return AppFailure(
        'Staff account operation failed. Please try again.',
        cause: error,
      );
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }
}
