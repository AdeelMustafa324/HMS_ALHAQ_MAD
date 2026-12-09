// Public entry point for the Supabase-backed Al-Haq HMS Admin module.
export 'admin_routes.dart';
export 'pages/admin_shell.dart';
export 'pages/admin_pages.dart';
export 'pages/doctors_registry_page.dart';
export 'pages/admin_records_page.dart';
export 'pages/clinical_staff_page.dart';
export 'models/staff_member.dart';
export 'models/staff_account_draft.dart';
export 'models/admin_record_definition.dart';
export 'models/doctor.dart';
export 'models/room_unit.dart';
export 'models/insurance_provider.dart';
export 'models/dashboard_stats.dart';
export 'models/activity_log_entry.dart';
export 'controllers/admin_dashboard_controller.dart';
export 'controllers/admin_records_controller.dart';
export 'controllers/staff_controller.dart';

import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/repositories/admin_repository.dart';
import 'admin_routes.dart';
import 'controllers/admin_dashboard_controller.dart';
import 'controllers/admin_records_controller.dart';
import 'controllers/staff_controller.dart';
import 'models/admin_record_definition.dart';
import 'models/staff_account_draft.dart';
import 'models/staff_member.dart';
import 'pages/admin_pages.dart';
import 'pages/doctors_registry_page.dart';
import 'pages/admin_records_page.dart';
import 'pages/clinical_staff_page.dart';
import 'pages/admin_shell.dart';

class AdminModuleShowcase extends StatefulWidget {
  const AdminModuleShowcase({super.key, this.adminName = '', this.onLogout});

  final String adminName;
  final VoidCallback? onLogout;

  @override
  State<AdminModuleShowcase> createState() => _AdminModuleShowcaseState();
}

class _AdminModuleShowcaseState extends State<AdminModuleShowcase> {
  static const _repository = AdminRepository();
  static const _definitions = <String, AdminRecordDefinition>{
    AdminRoutes.doctors: AdminRecordDefinition(
      title: 'Doctors',
      description: 'Live doctor registry records.',
      table: 'doctors',
      orderBy: 'full_name',
      columns: {
        'full_name': 'Doctor Name',
        'category': 'Category',
        'specialization': 'Specialization',
        'status': 'Status',
      },
      fields: [
        AdminRecordField(name: 'full_name', label: 'Doctor full name'),
        AdminRecordField(name: 'category', label: 'Category'),
        AdminRecordField(name: 'specialization', label: 'Specialization'),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'active',
          options: ['active', 'on_leave', 'inactive'],
        ),
      ],
    ),
    AdminRoutes.rooms: AdminRecordDefinition(
      title: 'Rooms',
      description: 'Room availability, ward placement, wings and rates.',
      table: 'rooms',
      orderBy: 'room_number',
      columns: {
        'room_number': 'Room #',
        'room_type': 'Type',
        'wards': 'Ward',
        'wing': 'Wing',
        'daily_rate': 'Bed Fee / Day',
        'status': 'Status',
      },
      fields: [
        AdminRecordField(name: 'room_number', label: 'Room number'),
        AdminRecordField(name: 'room_type', label: 'Room type'),
        AdminRecordField(
          name: 'ward_id',
          label: 'Ward',
          referenceTable: 'wards',
          referenceLabelColumn: 'name',
        ),
        AdminRecordField(name: 'wing', label: 'Wing / area', required: false),
        AdminRecordField(
          name: 'daily_rate',
          label: 'Daily fee per bed (Rs.)',
          numeric: true,
          initialValue: '0',
        ),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'available',
          options: ['available', 'occupied', 'maintenance', 'inactive'],
        ),
      ],
    ),
    AdminRoutes.wards: AdminRecordDefinition(
      title: 'Wards',
      description:
          'Set up General bed wards or Room Wards with daily per-bed fees.',
      table: 'wards',
      orderBy: 'name',
      columns: {
        'name': 'Ward',
        'ward_type': 'Ward Type',
        'room_count': 'Rooms',
        'bed_count': 'Beds',
        'daily_fee': 'Bed Fee',
        'status': 'Status',
      },
      fields: [
        AdminRecordField(name: 'name', label: 'Ward name'),
        AdminRecordField(
          name: 'ward_type',
          label: 'Ward type',
          options: ['General', 'Room Ward'],
        ),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'active',
          options: ['active', 'inactive', 'maintenance'],
        ),
      ],
    ),
    AdminRoutes.insurance: AdminRecordDefinition(
      title: 'Insurance Providers',
      description: 'Insurance provider records.',
      table: 'insurance_providers',
      orderBy: 'name',
      columns: {
        'name': 'Provider Name',
        'contact_info': 'Contact Info',
        'status': 'Status',
      },
      fields: [
        AdminRecordField(name: 'name', label: 'Provider name'),
        AdminRecordField(
          name: 'contact_info',
          label: 'Contact information',
          required: false,
        ),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'active',
          options: ['active', 'inactive'],
        ),
      ],
    ),
    AdminRoutes.labCatalogue: AdminRecordDefinition(
      title: 'Lab Test Catalogue',
      description: 'Configured test names and specimens. Clinical ranges are not entered here.',
      table: 'lab_tests',
      orderBy: 'name',
      columns: {
        'code': 'Test Code',
        'name': 'Investigation',
        'specimen': 'Specimen',
        'status': 'Status',
      },
      fields: [
        AdminRecordField(name: 'code', label: 'Test code'),
        AdminRecordField(name: 'name', label: 'Investigation'),
        AdminRecordField(
          name: 'fee_schedule_id',
          label: 'Fee schedule',
          required: false,
          referenceTable: 'fee_schedules',
          referenceLabelColumn: 'service_name',
        ),
        AdminRecordField(name: 'specimen', label: 'Specimen', required: false),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'active',
          options: ['active', 'inactive'],
        ),
      ],
    ),
    AdminRoutes.labParameters: AdminRecordDefinition(
      title: 'Lab Parameters',
      description: 'Enter the units and ranges approved for this test. Pending ranges do not generate flags.',
      table: 'lab_test_parameters',
      orderBy: 'name',
      columns: {
        'name': 'Parameter',
        'unit': 'Unit',
        'reference_low': 'Reference low',
        'reference_high': 'Reference high',
        'clinical_verification_required': 'Review pending',
      },
      fields: [
        AdminRecordField(
          name: 'lab_test_id',
          label: 'Test',
          referenceTable: 'lab_tests',
        ),
        AdminRecordField(name: 'name', label: 'Parameter name'),
        AdminRecordField(name: 'unit', label: 'Unit', required: false),
        AdminRecordField(
          name: 'reference_low',
          label: 'Reference low',
          numeric: true,
          required: false,
        ),
        AdminRecordField(
          name: 'reference_high',
          label: 'Reference high',
          numeric: true,
          required: false,
        ),
        AdminRecordField(
          name: 'critical_low',
          label: 'Critical low',
          numeric: true,
          required: false,
        ),
        AdminRecordField(
          name: 'critical_high',
          label: 'Critical high',
          numeric: true,
          required: false,
        ),
        AdminRecordField(
          name: 'clinical_verification_required',
          label: 'Clinical verification still required?',
          initialValue: 'true',
          options: ['true', 'false'],
        ),
      ],
    ),
    AdminRoutes.feeSchedules: AdminRecordDefinition(
      title: 'Fee Schedules',
      description: 'Live service fees and effective dates.',
      table: 'fee_schedules',
      orderBy: 'effective_from',
      columns: {
        'fee_code': 'Fee Code',
        'service_name': 'Service',
        'amount': 'Amount',
        'effective_from': 'Effective From',
        'effective_until': 'Effective Until',
        'status': 'Status',
      },
      fields: [
        AdminRecordField(name: 'fee_code', label: 'Fee code'),
        AdminRecordField(name: 'service_name', label: 'Service'),
        AdminRecordField(
          name: 'amount',
          label: 'Amount',
          numeric: true,
          initialValue: '0',
        ),
        AdminRecordField(
          name: 'effective_from',
          label: 'Effective from (YYYY-MM-DD)',
        ),
        AdminRecordField(
          name: 'effective_until',
          label: 'Effective until (YYYY-MM-DD, optional)',
          required: false,
        ),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'active',
          options: ['active', 'inactive'],
        ),
      ],
    ),
    AdminRoutes.procedureChecklist: AdminRecordDefinition(
      title: 'Procedure Checklists',
      description: 'Procedure checklist definitions.',
      table: 'procedure_checklists',
      orderBy: 'procedure_name',
      columns: {
        'code': 'Checklist Code',
        'procedure_name': 'Procedure',
        'status': 'Status',
      },
      fields: [
        AdminRecordField(name: 'code', label: 'Checklist code'),
        AdminRecordField(name: 'procedure_name', label: 'Procedure name'),
        AdminRecordField(
          name: 'fee_schedule_id',
          label: 'Fee schedule',
          required: false,
          referenceTable: 'fee_schedules',
          referenceLabelColumn: 'service_name',
        ),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'active',
          options: ['active', 'inactive'],
        ),
      ],
    ),
    AdminRoutes.auditLog: AdminRecordDefinition(
      title: 'Audit Log',
      description: 'Append-only audit records for database changes.',
      table: 'audit_logs',
      orderBy: 'occurred_at',
      columns: {
        'occurred_at': 'Time',
        'actor_username': 'User',
        'action': 'Action',
        'table_name': 'Table',
        'record_id': 'Record ID',
        'changed_columns': 'Changed Columns',
      },
    ),
    AdminRoutes.printLog: AdminRecordDefinition(
      title: 'Print Log',
      description: 'Recorded document print events.',
      table: 'print_logs',
      orderBy: 'printed_at',
      columns: {
        'printed_at': 'Time',
        'document_type': 'Document',
        'patient_id': 'Patient ID',
        'encounter_id': 'Encounter ID',
        'printed_by': 'Printed By',
      },
    ),
    AdminRoutes.reports: AdminRecordDefinition(
      title: 'Operational Reports',
      description: 'Daily encounter, payment, and laboratory aggregates.',
      table: 'admin_operational_report_summary',
      orderBy: 'report_date',
      columns: {
        'report_date': 'Date',
        'encounter_count': 'Encounters',
        'collected_amount': 'Collected Amount',
        'lab_order_count': 'Lab Orders',
      },
    ),
  };

  String _selectedRoute = AdminRoutes.dashboard;
  String? _pendingDoctorStaffId;
  String? _pendingClinicalRole;
  late final StaffController _staffController = StaffController(_repository);
  late final AdminDashboardController _dashboardController =
      AdminDashboardController(_repository);
  final Map<String, AdminRecordsController> _recordControllers = {};

  @override
  void initState() {
    super.initState();
    _staffController.load();
    _dashboardController.load();
  }

  @override
  void dispose() {
    _staffController.dispose();
    _dashboardController.dispose();
    for (final controller in _recordControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _navigateTo(String route) => setState(() => _selectedRoute = route);

  AdminRecordsController _recordsController(String route) =>
      _recordControllers.putIfAbsent(
        route,
        () => AdminRecordsController(_repository, _definitions[route]!),
      );

  Future<StaffMember?> _addStaff(StaffAccountDraft draft) async {
    final result = await _staffController.add(draft);
    final message = switch (result) {
      AppSuccess<StaffMember>() => 'Staff account created.',
      AppFailure<StaffMember>(:final message) => message,
    };
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    return switch (result) {
      AppSuccess<StaffMember>(:final data) => data,
      AppFailure<StaffMember>() => null,
    };
  }

  void _openDoctorRegistryForStaff(StaffMember member) {
    setState(() {
      _pendingDoctorStaffId = member.id;
      _selectedRoute = AdminRoutes.doctors;
    });
  }

  void _clearPendingDoctorAccount() {
    if (_pendingDoctorStaffId == null) return;
    setState(() => _pendingDoctorStaffId = null);
  }

  void _openClinicalStaffForRole(String role) {
    setState(() {
      _pendingClinicalRole = role;
      _selectedRoute = AdminRoutes.clinicalStaff;
    });
  }

  void _clearPendingClinicalRole() {
    if (_pendingClinicalRole == null) return;
    setState(() => _pendingClinicalRole = null);
  }

  Future<void> _resetPassword(StaffMember member, String password) async {
    _showStaffResult(await _staffController.resetPassword(member, password));
  }

  Future<void> _setStaffStatus(StaffMember member, String status) async {
    _showStaffResult(await _staffController.setStatus(member, status));
  }

  Future<void> _deleteStaff(StaffMember member) async {
    _showStaffResult(await _staffController.delete(member));
  }

  void _showStaffResult(AppResult<void> result) {
    if (!mounted) return;
    final message = switch (result) {
      AppSuccess<void>() => 'Staff account updated.',
      AppFailure<void>(:final message) => message,
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildPage() {
    if (_selectedRoute == AdminRoutes.clinicalStaff) {
      return ClinicalStaffPage(
        repository: _repository,
        initialCreateRole: _pendingClinicalRole,
        onInitialRoleHandled: _clearPendingClinicalRole,
      );
    }
    if (_selectedRoute == AdminRoutes.staff) {
      return AnimatedBuilder(
        animation: _staffController,
        builder: (context, _) => StaffPage(
          staffList: _staffController.staff,
          isLoading: _staffController.isLoading,
          errorMessage: _staffController.errorMessage,
          onRetry: _staffController.load,
          roleOptions: const [
            'admin',
            'consultant',
            'receptionist',
            'lab',
            'nurse',
            'head_nurse',
            'medical_officer',
          ],
          onSearchChanged: _staffController.search,
          onAddStaff: _addStaff,
          onResetPassword: _resetPassword,
          onSetStaffStatus: _setStaffStatus,
          onDeleteStaff: _deleteStaff,
          onOpenDoctorRegistry: _openDoctorRegistryForStaff,
          onOpenClinicalStaff: _openClinicalStaffForRole,
        ),
      );
    }
    if (_selectedRoute == AdminRoutes.doctors) {
      return DoctorsRegistryPage(
        key: const ValueKey(AdminRoutes.doctors),
        repository: _repository,
        preselectedStaffId: _pendingDoctorStaffId,
        onPreselectionHandled: _clearPendingDoctorAccount,
      );
    }
    if (_selectedRoute == AdminRoutes.dashboard) {
      return AnimatedBuilder(
        animation: _dashboardController,
        builder: (context, _) => DashboardPage(
          stats: _dashboardController.stats,
          consultantLoad: _dashboardController.consultantLoad,
          officerLoad: _dashboardController.officerLoad,
          activities: _dashboardController.activities,
          isLoading: _dashboardController.isLoading,
          errorMessage: _dashboardController.errorMessage,
          onRetry: _dashboardController.load,
        ),
      );
    }
    return AdminRecordsPage(
      key: ValueKey(_selectedRoute),
      controller: _recordsController(_selectedRoute),
    );
  }

  @override
  Widget build(BuildContext context) => AdminShell(
    selectedRoute: _selectedRoute,
    adminName: widget.adminName,
    onNavigate: _navigateTo,
    onLogout: widget.onLogout,
    child: _buildPage(),
  );
}
