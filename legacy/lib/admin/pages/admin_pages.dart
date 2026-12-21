// Frontend-only Admin pages; all records and callbacks arrive through constructors.
import 'package:flutter/material.dart';

import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_strings.dart';
import '../core/constants/app_text_styles.dart';
import '../core/widgets/admin_widgets.dart';
import '../models/staff_account_draft.dart';
import '../models/staff_member.dart';
import '../models/doctor.dart';
import '../models/room_unit.dart';
import '../models/insurance_provider.dart';
import '../models/dashboard_stats.dart';
import '../models/activity_log_entry.dart';

/// Dashboard page displaying supplied metrics and activity.
class DashboardPage extends StatelessWidget {
  /// Metrics.
  final DashboardStats? stats;

  /// Consultant load.
  final List<MapEntry<String, double>> consultantLoad;

  /// Officer load.
  final List<MapEntry<String, double>> officerLoad;

  /// Activity entries.
  final List<ActivityLogEntry> activities;

  /// Loading state.
  final bool isLoading;

  /// Error state.
  final String? errorMessage;
  final VoidCallback? onRetry;

  /// Creates dashboard page.
  const DashboardPage({
    super.key,
    required this.stats,
    required this.consultantLoad,
    required this.officerLoad,
    required this.activities,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
  });
  @override
  Widget build(BuildContext context) {
    if (isLoading) return const LoadingView();
    if (errorMessage != null) {
      return ErrorView(message: errorMessage!, onRetry: onRetry);
    }
    final value = stats;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text(AppStrings.dashboard, style: AppTextStyles.heading),
        const SizedBox(height: AppSpacing.lg),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 960
                ? 4
                : constraints.maxWidth >= 480
                ? 2
                : 1;
            final width =
                (constraints.maxWidth - (columns - 1) * AppSpacing.md) /
                columns;
            final cards = [
              StatCard(
                title: 'Today’s Registrations',
                subtitle: 'آج کی رجسٹریشن',
                value: value?.registrations ?? '—',
                footer: '',
                color: AppColors.primary,
              ),
              StatCard(
                title: 'Room Occupancy Rate',
                subtitle: 'کمرہ استعمال',
                value: value?.occupancyRate ?? '—',
                footer: '',
                color: AppColors.success,
              ),
              StatCard(
                title: 'Revenue',
                subtitle: 'آمدنی',
                value: value?.revenue ?? '—',
                footer: '',
                color: AppColors.warning,
              ),
              StatCard(
                title: 'Active OT Cases',
                subtitle: 'فعال کیسز',
                value: value?.activeOtCases ?? '—',
                footer: '',
                color: AppColors.danger,
              ),
            ];
            return Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              children: [
                for (final card in cards) SizedBox(width: width, child: card),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 700;
            final charts = [
              AppBarChart(
                title: 'Consultant-wise Checkup Load',
                values: consultantLoad,
              ),
              AppBarChart(
                title: 'Medical-Officer-wise Checkup Load',
                values: officerLoad,
              ),
            ];
            return compact
                ? Column(
                    children: [
                      charts[0],
                      const SizedBox(height: AppSpacing.md),
                      charts[1],
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: charts[0]),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: charts[1]),
                    ],
                  );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Recent Activity Logs', style: AppTextStyles.title),
                AppDataTable(
                  columns: const [
                    'Time',
                    'Username',
                    'Category',
                    'Description',
                  ],
                  rows: activities
                      .map(
                        (entry) => DataRow(
                          cells: [
                            DataCell(Text(entry.time)),
                            DataCell(Text(entry.username)),
                            DataCell(StatusChip(label: entry.category)),
                            DataCell(Text(entry.description)),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Staff accounts page with search and account actions.
class StaffPage extends StatelessWidget {
  /// Staff records.
  final List<StaffMember> staffList;

  /// Loading state.
  final bool isLoading;

  /// Error state.
  final String? errorMessage;

  /// Reload callback.
  final VoidCallback? onRetry;

  /// Search callback.
  final ValueChanged<String> onSearchChanged;

  /// Add callback.
  final Future<StaffMember?> Function(StaffAccountDraft) onAddStaff;

  /// Reset callback.
  final Future<void> Function(StaffMember, String) onResetPassword;

  /// Account status callback.
  final Future<void> Function(StaffMember, String) onSetStaffStatus;

  /// Account deletion callback.
  final Future<void> Function(StaffMember) onDeleteStaff;

  /// Opens Doctors Registry with this account selected for linking.
  final ValueChanged<StaffMember> onOpenDoctorRegistry;

  /// Opens assignment-aware clinical account creation.
  final ValueChanged<String> onOpenClinicalStaff;

  /// Roles supplied by the host.
  final List<String> roleOptions;

  /// Creates staff page.
  const StaffPage({
    super.key,
    required this.staffList,
    required this.onSearchChanged,
    required this.onAddStaff,
    required this.onResetPassword,
    required this.onSetStaffStatus,
    required this.onDeleteStaff,
    required this.onOpenDoctorRegistry,
    required this.onOpenClinicalStaff,
    required this.roleOptions,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
  });
  @override
  Widget build(BuildContext context) {
    if (isLoading) return const LoadingView();
    if (errorMessage != null) {
      return ErrorView(message: errorMessage!, onRetry: onRetry);
    }
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(labelText: 'Search staff'),
                onChanged: onSearchChanged,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            PrimaryButton(
              label: 'Add New Staff Member',
              onPressed: () => showDialog(
                context: context,
                builder: (_) => AddStaffDialog(
                  roleOptions: roleOptions,
                  onSave: onAddStaff,
                  onLinkDoctor: onOpenDoctorRegistry,
                  onOpenClinicalStaff: onOpenClinicalStaff,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppDataTable(
          columns: const [
            'Staff Member',
            'Username',
            'Role',
            'Last Active Login',
            'Status',
            'Actions',
          ],
          rows: staffList
              .map(
                (member) => DataRow(
                  cells: [
                    DataCell(Text('${member.fullName} (${member.id})')),
                    DataCell(Text(member.username)),
                    DataCell(
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          StatusChip(label: member.role),
                          if (member.role == 'consultant' &&
                              !member.hasDoctorProfile)
                            const StatusChip(label: 'No doctor profile'),
                        ],
                      ),
                    ),
                    DataCell(Text(member.lastActiveLogin)),
                    DataCell(StatusChip(label: member.status)),
                    DataCell(
                      Row(
                        children: [
                          TextButton(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => _ResetStaffPasswordDialog(
                                staff: member,
                                onReset: onResetPassword,
                              ),
                            ),
                            child: const Text('Edit password'),
                          ),
                          TextButton(
                            onPressed: () => onSetStaffStatus(
                              member,
                              member.status == 'active' ? 'disabled' : 'active',
                            ),
                            child: Text(
                              member.status == 'active' ? 'Disable' : 'Enable',
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete staff account',
                            onPressed: () => _confirmDelete(context, member),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
              .toList(),
          emptyMessage: 'No records yet',
        ),
      ],
    );
  }

  Future<void> _confirmDelete(BuildContext context, StaffMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete staff account?'),
        content: Text(
          member.role == 'consultant' && member.hasDoctorProfile
              ? 'Delete ${member.username}? Its linked doctor profile will be '
                    'unlinked and deactivated. Patient encounters will be retained.'
              : 'Delete ${member.username} and its login account?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) await onDeleteStaff(member);
  }
}

/// Dialog for creating a staff account.
class AddStaffDialog extends StatefulWidget {
  /// Role options supplied by the host.
  final List<String> roleOptions;

  /// Save callback.
  final Future<StaffMember?> Function(StaffAccountDraft) onSave;
  final ValueChanged<StaffMember> onLinkDoctor;
  final ValueChanged<String> onOpenClinicalStaff;

  /// Creates the dialog.
  const AddStaffDialog({
    super.key,
    required this.roleOptions,
    required this.onSave,
    required this.onLinkDoctor,
    required this.onOpenClinicalStaff,
  });
  @override
  State<AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends State<AddStaffDialog> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  String? role;
  bool active = true;
  bool isSaving = false;
  StaffMember? createdAccount;

  bool _isClinicalRole(String? value) =>
      const {'nurse', 'head_nurse', 'medical_officer'}.contains(value);

  @override
  void dispose() {
    name.dispose();
    username.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Staff Member Account'),
    content: Form(
      key: formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (createdAccount case final account?) ...[
              const Text(
                'This account needs a doctor profile.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onLinkDoctor(account);
                },
                icon: const Icon(Icons.medical_services_outlined),
                label: const Text('Open Add Doctor'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Do this later'),
              ),
            ] else ...[
              DropdownButtonFormField<String>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Assign Role'),
                items: widget.roleOptions
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: Text(value.replaceAll('_', ' ')),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => role = value),
              ),
              if (_isClinicalRole(role)) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Clinical accounts need a ward, reporting Head Nurse, '
                    'or department assignment. Continue to Clinical Staff '
                    'Management to enter the login credentials and assignment.',
                  ),
                ),
                FilledButton(
                  onPressed: () {
                    final selectedRole = role!;
                    Navigator.pop(context);
                    widget.onOpenClinicalStaff(selectedRole);
                  },
                  child: const Text('Continue to Clinical Staff Management'),
                ),
              ] else ...[
                LabeledTextField(label: 'Full Name', controller: name),
                LabeledTextField(label: 'Username', controller: username),
                TextFormField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Temporary Password',
                  ),
                  validator: (value) => value == null || value.length < 8
                      ? 'Use at least 8 characters'
                      : null,
                ),
                SwitchListTile(
                  title: const Text('Account Status'),
                  value: active,
                  onChanged: (value) => setState(() => active = value),
                ),
              ],
            ],
          ],
        ),
      ),
    ),
    actions: [
      SecondaryButton(
        label: AppStrings.cancel,
        onPressed: () => Navigator.pop(context),
      ),
      if (createdAccount == null && !_isClinicalRole(role))
        PrimaryButton(
          label: 'Save User Account',
          onPressed: isSaving ? null : _save,
        ),
    ],
  );

  Future<void> _save() async {
    if (!(formKey.currentState?.validate() ?? false) || role == null) return;
    setState(() => isSaving = true);
    final saved = await widget.onSave(
      StaffAccountDraft(
        fullName: name.text.trim(),
        username: username.text.trim().toLowerCase(),
        password: password.text,
        role: role!,
        status: active ? 'active' : 'disabled',
      ),
    );
    if (!mounted) return;
    if (saved != null && role == 'consultant') {
      setState(() {
        createdAccount = saved;
        isSaving = false;
      });
    } else if (saved != null) {
      Navigator.pop(context);
    } else {
      setState(() => isSaving = false);
    }
  }
}

class _ResetStaffPasswordDialog extends StatefulWidget {
  const _ResetStaffPasswordDialog({required this.staff, required this.onReset});

  final StaffMember staff;
  final Future<void> Function(StaffMember, String) onReset;

  @override
  State<_ResetStaffPasswordDialog> createState() =>
      _ResetStaffPasswordDialogState();
}

class _ResetStaffPasswordDialogState extends State<_ResetStaffPasswordDialog> {
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Reset password for ${widget.staff.username}'),
    content: Form(
      key: _formKey,
      child: TextFormField(
        controller: _password,
        obscureText: true,
        decoration: const InputDecoration(labelText: 'New temporary password'),
        validator: (value) => value == null || value.length < 8
            ? 'Use at least 8 characters'
            : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () async {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          await widget.onReset(widget.staff, _password.text);
          if (context.mounted) Navigator.pop(context);
        },
        child: const Text('Reset password'),
      ),
    ],
  );
}

/// Doctors registry page with a registration side panel.
class DoctorsPage extends StatelessWidget {
  /// Doctors.
  final List<Doctor> doctors;

  /// Loading state.
  final bool isLoading;

  /// Error state.
  final String? errorMessage;

  /// Search callback.
  final ValueChanged<String> onSearchChanged;

  /// Add callback.
  final ValueChanged<Doctor> onAddDoctor;

  /// Category options.
  final List<String> categoryOptions;

  /// Status options.
  final List<String> statusOptions;

  /// Creates doctors page.
  const DoctorsPage({
    super.key,
    required this.doctors,
    required this.onSearchChanged,
    required this.onAddDoctor,
    required this.categoryOptions,
    required this.statusOptions,
    this.isLoading = false,
    this.errorMessage,
  });
  @override
  Widget build(BuildContext context) {
    if (isLoading) return const LoadingView();
    if (errorMessage != null) return ErrorView(message: errorMessage!);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Search or filter doctors',
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            PrimaryButton(
              label: 'Register Doctor Profile',
              onPressed: () => showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => DoctorForm(
                  categoryOptions: categoryOptions,
                  statusOptions: statusOptions,
                  onSave: onAddDoctor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppDataTable(
          columns: const [
            'Doctor Name',
            'Category',
            'Specialization',
            'Status',
          ],
          rows: doctors
              .map(
                (doctor) => DataRow(
                  cells: [
                    DataCell(Text(doctor.fullName)),
                    DataCell(Text(doctor.category)),
                    DataCell(Text(doctor.specialization)),
                    DataCell(StatusChip(label: doctor.status)),
                  ],
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

/// Doctor registration form.
class DoctorForm extends StatefulWidget {
  /// Category options.
  final List<String> categoryOptions;

  /// Status options.
  final List<String> statusOptions;

  /// Save callback.
  final ValueChanged<Doctor> onSave;

  /// Creates a doctor form.
  const DoctorForm({
    super.key,
    required this.categoryOptions,
    required this.statusOptions,
    required this.onSave,
  });
  @override
  State<DoctorForm> createState() => _DoctorFormState();
}

class _DoctorFormState extends State<DoctorForm> {
  final key = GlobalKey<FormState>();
  final name = TextEditingController();
  final specialty = TextEditingController();
  String? category;
  String? status;
  @override
  void dispose() {
    name.dispose();
    specialty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: AppSpacing.lg,
      right: AppSpacing.lg,
      top: AppSpacing.lg,
      bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
    ),
    child: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Register Doctor Profile', style: AppTextStyles.title),
          LabeledTextField(label: 'Doctor Full Name', controller: name),
          LabeledDropdown(
            label: 'Doctor Category Type',
            value: category,
            options: widget.categoryOptions,
            onChanged: (value) => setState(() => category = value),
          ),
          LabeledTextField(label: 'Specialization', controller: specialty),
          LabeledDropdown(
            label: 'Status State',
            value: status,
            options: widget.statusOptions,
            onChanged: (value) => setState(() => status = value),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SecondaryButton(
                label: 'Discard',
                onPressed: () => Navigator.pop(context),
              ),
              PrimaryButton(
                label: 'Add Doctor',
                onPressed: () {
                  if (!key.currentState!.validate()) return;
                  widget.onSave(
                    Doctor(
                      id: '',
                      fullName: name.text,
                      category: category ?? '',
                      specialization: specialty.text,
                      status: status ?? '',
                    ),
                  );
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Rooms and wards page.
class RoomsPage extends StatelessWidget {
  /// Spatial units.
  final List<RoomUnit> units;

  /// Loading state.
  final bool isLoading;

  /// Error state.
  final String? errorMessage;

  /// Add callback.
  final VoidCallback? onAddUnit;

  /// Edit callback.
  final ValueChanged<RoomUnit> onEditUnit;

  /// Creates rooms page.
  const RoomsPage({
    super.key,
    required this.units,
    required this.onEditUnit,
    this.onAddUnit,
    this.isLoading = false,
    this.errorMessage,
  });
  @override
  Widget build(BuildContext context) {
    if (isLoading) return const LoadingView();
    if (errorMessage != null) return ErrorView(message: errorMessage!);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        PageHeaderCard(
          title: 'Rooms, Wards & Operational Spaces',
          description: 'Manage spatial units supplied by your hospital system.',
          actionLabel: 'Add Spatial Unit',
          onAction: onAddUnit,
        ),
        const SizedBox(height: AppSpacing.lg),
        AppDataTable(
          columns: const [
            'Room/Ward #',
            'Type',
            'Daily Rate (Rs.)',
            'Status',
            '',
          ],
          rows: units
              .map(
                (unit) => DataRow(
                  cells: [
                    DataCell(Text(unit.unitNumber)),
                    DataCell(Text(unit.type)),
                    DataCell(Text(unit.dailyRate)),
                    DataCell(StatusChip(label: unit.status)),
                    DataCell(
                      IconButton(
                        onPressed: () => onEditUnit(unit),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ),
                  ],
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

/// Insurance providers page with configurable claim rules.
class InsurancePage extends StatelessWidget {
  /// Providers.
  final List<InsuranceProvider> providers;

  /// Required document labels supplied by the host.
  final List<String> requiredDocuments;

  /// Loading state.
  final bool isLoading;

  /// Error state.
  final String? errorMessage;

  /// Provider registration callback.
  final VoidCallback? onRegisterProvider;

  /// Creates insurance page.
  const InsurancePage({
    super.key,
    required this.providers,
    required this.requiredDocuments,
    this.onRegisterProvider,
    this.isLoading = false,
    this.errorMessage,
  });
  @override
  Widget build(BuildContext context) {
    if (isLoading) return const LoadingView();
    if (errorMessage != null) return ErrorView(message: errorMessage!);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        PageHeaderCard(
          title: 'Insurance Providers',
          description: 'Manage provider records and coverage configuration.',
          actionLabel: 'Register Provider',
          onAction: onRegisterProvider,
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AppDataTable(
                columns: const [
                  'Provider Name',
                  'Plan Types',
                  'Contact Info',
                  'Status',
                ],
                rows: providers
                    .map(
                      (provider) => DataRow(
                        cells: [
                          DataCell(Text(provider.name)),
                          DataCell(Text(provider.planTypes)),
                          DataCell(Text(provider.contactInfo)),
                          DataCell(StatusChip(label: provider.status)),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            SizedBox(
              width: 280,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Claim Rules', style: AppTextStyles.title),
                      const SizedBox(height: AppSpacing.md),
                      const TextField(
                        decoration: InputDecoration(
                          labelText: 'Maximum Cashless Limit',
                        ),
                      ),
                      ...requiredDocuments.map(
                        (document) => CheckboxListTile(
                          value: false,
                          onChanged: (_) {},
                          title: Text(document),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Placeholder for menu items not yet designed.
class PlaceholderAdminPage extends StatelessWidget {
  /// Page title.
  final String title;

  /// Creates a placeholder page.
  const PlaceholderAdminPage({super.key, required this.title});
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: AppTextStyles.heading),
        const SizedBox(height: AppSpacing.lg),
        const EmptyState(),
      ],
    ),
  );
}
