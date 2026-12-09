import 'dart:convert';
import 'dart:typed_data';

// Admin data access boundary; staff credential operations are Edge Function-only.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../admin/models/staff_account_draft.dart';
import '../../admin/models/admin_record_definition.dart';
import '../../admin/models/staff_member.dart';
import '../app_result.dart';
import '../patient_identity.dart';
import '../supabase_client.dart';
import 'repository_base.dart';

final class AdminRepository extends RepositoryBase {
  const AdminRepository();

  static const _adminTables = <String, Set<String>>{
    'lab_test_parameters': {
      'lab_test_id',
      'name',
      'unit',
      'reference_low',
      'reference_high',
      'critical_low',
      'critical_high',
      'clinical_verification_required',
    },
    'doctors': {'full_name', 'category', 'specialization', 'status'},
    'rooms': {
      'ward_id',
      'room_number',
      'room_type',
      'wing',
      'daily_rate',
      'status',
    },
    'wards': {'name', 'ward_type', 'status'},
    'insurance_providers': {'name', 'contact_info', 'status'},
    'lab_tests': {'code', 'name', 'specimen', 'status', 'fee_schedule_id'},
    'fee_schedules': {
      'fee_code',
      'service_name',
      'amount',
      'effective_from',
      'effective_until',
      'status',
    },
    'procedure_checklists': {
      'code',
      'procedure_name',
      'status',
      'fee_schedule_id',
    },
    'audit_logs': {},
    'print_logs': {},
    'admin_operational_report_summary': {},
  };

  static const _adminSelects = <String, String>{
    'lab_test_parameters': 'id, lab_test_id, name, unit, reference_low, reference_high, critical_low, critical_high, clinical_verification_required',
    'doctors': 'id, full_name, category, specialization, status',
    'rooms': 'id, room_number, room_type, ward_id, wing, daily_rate, status, wards(name)',
    'wards': 'id, name, ward_type, status',
    'insurance_providers': 'id, name, contact_info, status',
    'lab_tests': 'id, code, name, specimen, status, fee_schedule_id',
    'fee_schedules': 'id, fee_code, service_name, amount, effective_from, effective_until, status',
    'procedure_checklists': 'id, code, procedure_name, status, fee_schedule_id',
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
    'rooms': ['room_number', 'room_type', 'wing', 'status'],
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
    if (table == 'wards') {
      return _listWardRecords(
        ascending: ascending,
        orderBy: orderBy,
        searchQuery: searchQuery,
      );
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

  Future<AppResult<List<Map<String, dynamic>>>> _listWardRecords({
    required bool ascending,
    String? orderBy,
    String? searchQuery,
  }) async {
    try {
      final rows = await supabaseClient
          .from('wards')
          .select(
            'id, name, ward_type, status, '
            'rooms(room_number, beds(id, daily_rate))',
          )
          .order(orderBy ?? 'name', ascending: ascending);
      final records = List<Map<String, dynamic>>.from(rows).map((ward) {
        final rooms = List<Map<String, dynamic>>.from(
          (ward['rooms'] as List? ?? const []).map(
            (room) => Map<String, dynamic>.from(room as Map),
          ),
        );
        final beds = rooms
            .expand(
              (room) => (room['beds'] as List? ?? const []).map(
                (bed) => Map<String, dynamic>.from(bed as Map),
              ),
            )
            .toList();
        final fees =
            beds
                .map((bed) => num.tryParse(bed['daily_rate'].toString()) ?? 0)
                .toSet()
                .toList()
              ..sort();
        final feeSummary = switch (fees.length) {
          0 => '—',
          1 => 'Rs. ${fees.single.toStringAsFixed(2)} / bed / day',
          _ =>
            'Rs. ${fees.first.toStringAsFixed(2)}–'
                '${fees.last.toStringAsFixed(2)} / bed / day',
        };
        return {
          'id': ward['id'],
          'name': ward['name'],
          'ward_type': ward['ward_type'],
          'room_count': ward['ward_type'] == 'General' ? '—' : rooms.length,
          'bed_count': beds.length,
          'daily_fee': feeSummary,
          'status': ward['status'],
        };
      }).toList();
      final query = searchQuery?.trim().toLowerCase() ?? '';
      return AppSuccess(
        query.isEmpty
            ? records
            : records
                  .where(
                    (ward) => '${ward['name']} ${ward['ward_type']}'
                        .toLowerCase()
                        .contains(query),
                  )
                  .toList(),
      );
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> createWardWithCapacity(
    Map<String, dynamic> wardData,
  ) async {
    try {
      await supabaseClient.rpc(
        'admin_create_ward_with_capacity',
        params: {'ward_data': wardData},
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listReferenceOptions(
    String table, {
    String? selectedId,
  }) async {
    if (!const {'wards', 'fee_schedules', 'lab_tests'}.contains(table)) {
      return const AppFailure('This reference data source is not available.');
    }
    try {
      final label = table == 'fee_schedules' ? 'service_name' : 'name';
      final rows = await supabaseClient
          .from(table)
          .select('id, $label')
          .eq('status', 'active')
          .order(label);
      final options = List<Map<String, dynamic>>.from(rows);
      if (selectedId != null &&
          !options.any((option) => option['id'] == selectedId)) {
        final selected = await supabaseClient
            .from(table)
            .select('id, $label')
            .eq('id', selectedId)
            .maybeSingle();
        if (selected != null) options.add(selected);
      }
      return AppSuccess(options);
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
      final doctors = List<Map<String, dynamic>>.from(rows);
      if (doctors.isEmpty) return AppSuccess(doctors);
      final privateRows = await supabaseClient
          .from('doctor_registry_private')
          .select('doctor_id, date_of_birth, cnic, license_document_path')
          .inFilter(
            'doctor_id',
            doctors.map((doctor) => doctor['id'] as String).toList(),
          );
      final privateByDoctor = {
        for (final row in privateRows)
          row['doctor_id'] as String: Map<String, dynamic>.from(row),
      };
      return AppSuccess([
        for (final doctor in doctors)
          {...doctor, ...?privateByDoctor[doctor['id'] as String]},
      ]);
    } on Exception catch (error) {
      return AppFailure(
        _schemaSetupMessage(
          error,
          feature: 'Doctors Registry private fields',
          migration: '012_doctor_records_and_weekly_shifts.sql',
        ),
        cause: error,
      );
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> listDoctorDepartments() async {
    try {
      final rows = await supabaseClient
          .from('departments')
          .select('id, name')
          .eq('status', 'active')
          .order('name');
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> saveDoctorPrivateDetails({
    required String doctorId,
    required String? dateOfBirth,
    required String? cnic,
    Uint8List? licenseBytes,
    String? licenseFileName,
  }) async {
    String? uploadedPath;
    final cnicError = validateOptionalNationalId(cnic);
    if (cnicError != null) return AppFailure(cnicError);
    try {
      final current = await supabaseClient
          .from('doctor_registry_private')
          .select('license_document_path')
          .eq('doctor_id', doctorId)
          .maybeSingle();
      final oldPath = current?['license_document_path'] as String?;
      var licensePath = oldPath;
      if (licenseBytes != null && licenseFileName != null) {
        final extension = licenseFileName.split('.').last.toLowerCase();
        final contentType = switch (extension) {
          'pdf' => 'application/pdf',
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          _ => throw const FormatException(
            'Choose a PDF, JPG, JPEG, or PNG licence file.',
          ),
        };
        final safeName = licenseFileName.replaceAll(
          RegExp(r'[^A-Za-z0-9._-]'),
          '_',
        );
        uploadedPath =
            '$doctorId/${DateTime.now().toUtc().millisecondsSinceEpoch}-$safeName';
        await supabaseClient.storage
            .from('doctor-licenses')
            .uploadBinary(
              uploadedPath,
              licenseBytes,
              fileOptions: FileOptions(contentType: contentType),
            );
        licensePath = uploadedPath;
      }

      await supabaseClient.from('doctor_registry_private').upsert({
        'doctor_id': doctorId,
        'date_of_birth': dateOfBirth,
        'cnic': canonicalNationalId(cnic ?? ''),
        'license_document_path': licensePath,
      });

      uploadedPath = null;
      if (oldPath != null && oldPath != licensePath) {
        try {
          await supabaseClient.storage.from('doctor-licenses').remove([
            oldPath,
          ]);
        } on Exception catch (error) {
          return AppFailure(
            'Private doctor details were saved, but the replaced licence '
            'file could not be removed. Ask an administrator to review it.',
            cause: error,
          );
        }
      }
      return const AppSuccess(null);
    } on Exception catch (error) {
      if (uploadedPath != null) {
        try {
          await supabaseClient.storage.from('doctor-licenses').remove([
            uploadedPath,
          ]);
        } on Exception catch (cleanupError) {
          return AppFailure(
            'Private doctor details could not be saved, and the uploaded '
            'document could not be removed. Ask an administrator to review it.',
            cause: cleanupError,
          );
        }
      }
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<String>> doctorLicenseUrl(String path) async {
    try {
      final url = await supabaseClient.storage
          .from('doctor-licenses')
          .createSignedUrl(path, 60);
      return AppSuccess(url);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>>
  listAvailableConsultants() async {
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
      return AppFailure(
        _schemaSetupMessage(
          error,
          feature: 'Doctors Registry',
          migration: '009_doctor_account_linking.sql',
        ),
        cause: error,
      );
    }
  }

  Future<AppResult<Map<String, dynamic>>> saveDoctor({
    String? doctorId,
    required Map<String, dynamic> values,
    String? existingStaffId,
    StaffAccountDraft? newLogin,
  }) async {
    String? createdStaffId;
    String? createdDoctorId;
    try {
      final expectedRole = _isMedicalOfficer(values['category'])
          ? 'medical_officer'
          : 'consultant';
      if (newLogin != null && newLogin.role != expectedRole) {
        throw const FormatException(
          'The login role must match the selected doctor type.',
        );
      }

      Map<String, dynamic> row;
      if (newLogin != null && newLogin.role == 'medical_officer') {
        final departmentId = values['department_id'] as String?;
        if (departmentId == null || departmentId.isEmpty) {
          throw const FormatException(
            'Choose an active department for a Medical Officer.',
          );
        }
        final doctorValues = <String, dynamic>{
          ...values,
          'staff_profile_id': null,
        };
        row = doctorId == null
            ? Map<String, dynamic>.from(
                await supabaseClient
                    .from('doctors')
                    .insert(doctorValues)
                    .select()
                    .single(),
              )
            : Map<String, dynamic>.from(
                await supabaseClient
                    .from('doctors')
                    .update(doctorValues)
                    .eq('id', doctorId)
                    .select()
                    .single(),
              );
        if (doctorId == null) createdDoctorId = row['id'] as String;

        final response = await supabaseClient.functions.invoke(
          'create-staff',
          body: {
            'username': newLogin.username,
            'full_name': newLogin.fullName,
            'password': newLogin.password,
            'role': 'medical_officer',
            'status': 'active',
            'department_id': departmentId,
            'assignments': [
              {
                'department_id': departmentId,
                'doctor_id': row['id'],
                'is_active': true,
                'shifts': const [],
              },
            ],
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
        createdStaffId = (responseData['staff'] as Map)['id'] as String;
        row = Map<String, dynamic>.from(
          await supabaseClient
              .from('doctors')
              .update({'staff_profile_id': createdStaffId})
              .eq('id', row['id'] as String)
              .select()
              .single(),
        );
      } else {
        if (existingStaffId != null) {
          final account = await supabaseClient
              .from('staff_profiles')
              .select('role')
              .eq('id', existingStaffId)
              .single();
          if (account['role'] != expectedRole) {
            throw const FormatException(
              'The selected login role does not match the doctor type.',
            );
          }
        }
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
        row = Map<String, dynamic>.from(
          doctorId == null
              ? await supabaseClient
                    .from('doctors')
                    .insert(payload)
                    .select()
                    .single()
              : await supabaseClient
                    .from('doctors')
                    .update(payload)
                    .eq('id', doctorId)
                    .select()
                    .single(),
        );
      }

      return AppSuccess(row);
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
      if (createdDoctorId != null) {
        try {
          await supabaseClient
              .from('doctors')
              .delete()
              .eq('id', createdDoctorId);
        } on Exception catch (cleanupError) {
          return AppFailure(
            'The doctor login failed and its unlinked registry entry could '
            'not be removed. Ask an administrator to review it.',
            cause: cleanupError,
          );
        }
      }
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  bool _isMedicalOfficer(Object? category) => const {
    'mo',
    'medical officer',
  }.contains(category?.toString().trim().toLowerCase());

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
          'contact_phone': draft.contactPhone,
          'department_id': draft.departmentId,
          'assignments': draft.assignments,
        },
      );
      final data = response.data;
      if (data is! Map || data['staff'] is! Map) {
        throw const FormatException(
          'The account service did not return the new staff profile.',
        );
      }
      final staff = StaffMember.fromJson(
        Map<String, dynamic>.from(data['staff'] as Map),
      );
      if (const {
        'nurse',
        'head_nurse',
        'medical_officer',
      }.contains(draft.role)) {
        final savedAssignments = await supabaseClient
            .from('clinical_staff_assignments')
            .select(
              'id, assignment_role, ward_id, bed_range_start_id, '
              'bed_range_end_id',
            )
            .eq('staff_profile_id', staff.id)
            .eq('assignment_role', draft.role);
        final rows = List<Map<String, dynamic>>.from(savedAssignments);
        if (rows.length != draft.assignments.length) {
          return AppFailure(
            'The account service reported success, but the saved clinical '
            'assignments could not be verified. Do not submit this account '
            'again; refresh the directory and check whether it exists.',
          );
        }
        if (rows.any((row) => row['ward_id'] == null)) {
          return AppFailure(
            'The account was created, but its ward assignment was not saved. '
            'Do not submit this account again; refresh the directory and '
            'check whether it exists.',
          );
        }
        if (draft.role == 'nurse' &&
            rows.any(
              (row) =>
                  row['bed_range_start_id'] == null ||
                  row['bed_range_end_id'] == null,
            )) {
          return const AppFailure(
            'The account was created, but its Nurse ward bed range is '
            'incomplete. Do not submit the account again; edit its assignment '
            'or ask an administrator to review it.',
          );
        }
      }
      return AppSuccess(staff);
    } on FunctionException catch (error) {
      return AppFailure(_staffFunctionError(error), cause: error);
    } on Exception catch (error) {
      return AppFailure(_staffCreateError(error), cause: error);
    }
  }

  String _staffCreateError(Exception error) {
    if (error is PostgrestException || error is AuthException) {
      return userFriendlyError(error);
    }
    if (error is FormatException) return error.message;
    final message = error.toString().trim();
    return message.isEmpty
        ? 'Unable to save the staff account. Please try again.'
        : message;
  }

  Future<AppResult<Map<String, List<Map<String, dynamic>>>>>
  loadClinicalStaffDirectory() async {
    try {
      final results = await Future.wait([
        supabaseClient
            .from('staff_profiles')
            .select(
              'id, username, full_name, role, status, last_login_at, '
              'department_id, contact_phone, '
              'clinical_staff_assignments!'
              'clinical_staff_assignments_staff_profile_id_fkey('
              '*, clinical_staff_shifts(*))',
            )
            .inFilter('role', const ['nurse', 'head_nurse', 'medical_officer'])
            .order('full_name'),
        supabaseClient
            .from('departments')
            .select('id, name')
            .eq('status', 'active')
            .order('name'),
        supabaseClient.from('wards').select('id, name').eq('status', 'active'),
        supabaseClient
            .from('rooms')
            .select('id, ward_id, room_number, status')
            .order('room_number'),
        supabaseClient
            .from('beds')
            .select(
              'id, room_id, bed_number, status, '
              'rooms!inner(ward_id, room_number, status)',
            )
            .order('bed_number'),
        supabaseClient
            .from('doctors')
            .select(
              'id, department_id, full_name, category, specialization, status',
            )
            .eq('status', 'active')
            .order('full_name'),
        supabaseClient
            .from('staff_profiles')
            .select(
              'id, full_name, username, '
              'status, '
              'clinical_staff_assignments!'
              'clinical_staff_assignments_staff_profile_id_fkey('
              'ward_id, assignment_role, is_active)',
            )
            .eq('role', 'head_nurse')
            .order('full_name'),
      ]);
      List<Map<String, dynamic>> maps(int index) =>
          List<Map<String, dynamic>>.from(results[index] as List);
      final beds =
          maps(4).map((bed) {
            final room = Map<String, dynamic>.from(bed['rooms'] as Map);
            return {
              ...bed,
              'ward_id': room['ward_id'],
              'room_number': room['room_number'],
              'room_status': room['status'],
              'assignment_label':
                  'Room ${room['room_number']} / Bed ${bed['bed_number']}',
            };
          }).toList()..sort((left, right) {
            int numberPart(Object? value) =>
                int.tryParse(
                  value.toString().replaceAll(RegExp(r'[^0-9]'), ''),
                ) ??
                0;
            final leftRoom = left['room_number'] as String;
            final rightRoom = right['room_number'] as String;
            final roomComparison = numberPart(leftRoom)
                .compareTo(numberPart(rightRoom));
            if (roomComparison != 0) return roomComparison;
            final roomNameComparison = leftRoom.compareTo(rightRoom);
            if (roomNameComparison != 0) return roomNameComparison;
            final leftBed = left['bed_number'].toString();
            final rightBed = right['bed_number'].toString();
            final bedComparison = numberPart(leftBed)
                .compareTo(numberPart(rightBed));
            return bedComparison != 0
                ? bedComparison
                : leftBed.compareTo(rightBed);
          });
      return AppSuccess({
        'staff': maps(0),
        'departments': maps(1),
        'wards': maps(2),
        'rooms': maps(3),
        'beds': beds,
        'doctors': maps(5),
        'head_nurses': maps(6),
      });
    } on Exception catch (error) {
      return AppFailure(
        _schemaSetupMessage(
          error,
          feature: 'Clinical Staff Management',
          migration:
              '010_clinical_staff_accounts.sql and '
              '012_doctor_records_and_weekly_shifts.sql and '
              '014_nurse_bed_ranges_and_head_nurse_ward.sql',
        ),
        cause: error,
      );
    }
  }

  Future<AppResult<void>> saveClinicalStaffAssignments({
    required String staffId,
    required String fullName,
    required String? contactPhone,
    required String? departmentId,
    required List<Map<String, dynamic>> assignments,
  }) async {
    try {
      await supabaseClient.rpc(
        'save_clinical_staff_assignments',
        params: {
          'target_staff': staffId,
          'staff_data': {
            'full_name': fullName,
            'contact_phone': contactPhone,
            'department_id': departmentId,
          },
          'assignment_data': assignments,
        },
      );
      return const AppSuccess(null);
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
      return AppFailure(_staffFunctionError(error), cause: error);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  String _staffFunctionError(FunctionException error) {
    Object? details = error.details;
    if (details is String) {
      final rawDetails = details;
      try {
        details = jsonDecode(rawDetails);
      } on FormatException {
        if (rawDetails.trim().isNotEmpty) return rawDetails;
      }
    }
    if (details is Map) {
      final message = details['error'] ?? details['message'];
      if (message is String && message.trim().isNotEmpty) return message;
    }
    if (details is String && details.trim().isNotEmpty) return details;
    final reason = error.reasonPhrase;
    if (reason != null && reason.trim().isNotEmpty) {
      return 'Staff account operation failed (${error.status}): $reason';
    }
    return 'Staff account operation failed with status ${error.status}.';
  }

  String _schemaSetupMessage(
    Exception error, {
    required String feature,
    required String migration,
  }) {
    final details = error.toString().toLowerCase();
    if (details.contains('schema cache') ||
        details.contains('does not exist') ||
        details.contains('could not find a relationship')) {
      return '$feature needs a database schema update. Apply $migration '
          'in the Supabase SQL Editor, then refresh the page. If the migration '
          'is already applied, reload the PostgREST schema cache and retry.';
    }
    return userFriendlyError(error);
  }
}
