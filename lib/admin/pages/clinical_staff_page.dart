import 'package:flutter/material.dart';

import '../../core/app_result.dart';
import '../../core/repositories/admin_repository.dart';
import '../core/constants/app_spacing.dart';
import '../core/widgets/admin_widgets.dart';
import '../models/staff_account_draft.dart';
import '../models/staff_member.dart';

class ClinicalStaffPage extends StatefulWidget {
  const ClinicalStaffPage({
    super.key,
    required this.repository,
    this.initialCreateRole,
    this.onInitialRoleHandled,
  });

  final AdminRepository repository;
  final String? initialCreateRole;
  final VoidCallback? onInitialRoleHandled;

  @override
  State<ClinicalStaffPage> createState() => _ClinicalStaffPageState();
}

class _ClinicalStaffPageState extends State<ClinicalStaffPage> {
  static const _roles = ['nurse', 'head_nurse', 'medical_officer'];
  Map<String, List<Map<String, dynamic>>> _data = const {};
  bool _loading = true;
  String? _error;
  String _query = '';
  String _role = '';
  String _ward = '';
  String _wing = '';
  String _department = '';
  String _status = '';
  bool _initialRoleHandled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _openInitialRoleIfNeeded() {
    final role = widget.initialCreateRole;
    if (_initialRoleHandled || role == null) return;
    _initialRoleHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onInitialRoleHandled?.call();
      _openCreate(role: role);
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await widget.repository.loadClinicalStaffDirectory();
    if (!mounted) return;
    switch (result) {
      case AppSuccess<Map<String, List<Map<String, dynamic>>>>(:final data):
        setState(() {
          _data = data;
          _loading = false;
        });
        _openInitialRoleIfNeeded();
      case AppFailure<Map<String, List<Map<String, dynamic>>>>(:final message):
        setState(() {
          _error = message;
          _loading = false;
        });
    }
  }

  List<Map<String, dynamic>> get _staff => _data['staff'] ?? const [];

  List<Map<String, dynamic>> get _visibleStaff => _staff.where((member) {
    final assignments = _assignments(member);
    final text = '${member['full_name']} ${member['username']}'.toLowerCase();
    if (_query.isNotEmpty && !text.contains(_query.toLowerCase())) return false;
    if (_role.isNotEmpty && member['role'] != _role) return false;
    if (_status.isNotEmpty && member['status'] != _status) return false;
    if (_department.isNotEmpty &&
        member['department_id'] != _department &&
        !assignments.any((a) => a['department_id'] == _department)) {
      return false;
    }
    if (_ward.isNotEmpty && !assignments.any((a) => a['ward_id'] == _ward)) {
      return false;
    }
    if (_wing.isNotEmpty &&
        !assignments.any(
          (a) => (a['wing'] as String? ?? '').toLowerCase().contains(
            _wing.toLowerCase(),
          ),
        )) {
      return false;
    }
    return true;
  }).toList();

  List<Map<String, dynamic>> _assignments(Map<String, dynamic> staff) =>
      List<Map<String, dynamic>>.from(
        (staff['clinical_staff_assignments'] as List? ?? const []).map(
          (value) => Map<String, dynamic>.from(value as Map),
        ),
      );

  String _nameFor(String collection, Object? id, String key) {
    if (id == null) return '';
    for (final item in _data[collection] ?? const <Map<String, dynamic>>[]) {
      if (item['id'] == id) return item[key]?.toString() ?? '';
    }
    return '';
  }

  String _locations(Map<String, dynamic> staff) {
    final assignmentNames = _assignments(staff)
        .map((assignment) {
          final parts = <String>[
            _nameFor('wards', assignment['ward_id'], 'name'),
            if ((assignment['wing'] as String? ?? '').isNotEmpty)
              'Wing ${assignment['wing']}',
            if (assignment['bed_range_start_id'] != null)
              'Beds ${_nameFor('beds', assignment['bed_range_start_id'], 'assignment_label')}'
                  ' - ${_nameFor('beds', assignment['bed_range_end_id'], 'assignment_label')}',
            if (assignment['bed_range_start_id'] == null)
              _nameFor('rooms', assignment['room_id'], 'room_number'),
            if (assignment['bed_range_start_id'] == null)
              _nameFor('beds', assignment['bed_id'], 'bed_number'),
            _nameFor('departments', assignment['department_id'], 'name'),
          ].where((part) => part.isNotEmpty);
          return parts.join(' / ');
        })
        .where((value) => value.isNotEmpty)
        .toSet();
    return assignmentNames.isEmpty
        ? 'Not assigned'
        : assignmentNames.join('; ');
  }

  String _shiftSummary(Map<String, dynamic> staff) {
    const weekdays = {
      1: 'Mon',
      2: 'Tue',
      3: 'Wed',
      4: 'Thu',
      5: 'Fri',
      6: 'Sat',
      7: 'Sun',
    };
    final shifts =
        _assignments(staff)
            .expand(
              (assignment) =>
                  (assignment['clinical_staff_shifts'] as List? ?? const [])
                      .whereType<Map>()
                      .map(Map<String, dynamic>.from),
            )
            .where((shift) => shift['is_active'] != false)
            .toList()
          ..sort(
            (left, right) =>
                (left['weekday'] as int).compareTo(right['weekday'] as int),
          );
    if (shifts.isEmpty) return 'No weekly shifts assigned';
    return shifts
        .map(
          (shift) =>
              '${weekdays[shift['weekday']]} ${shift['shift_name']} '
              '${shift['starts_at']}-${shift['ends_at']}',
        )
        .join(', ');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: _load);
    }
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        PageHeaderCard(
          title: 'Clinical Staff Management',
          description: 'Create and manage Nurse, Head Nurse and Medical Officer accounts.',
          actionLabel: 'Add Clinical Staff',
          onAction: _openCreate,
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search name or username',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) => setState(() => _query = value.trim()),
        ),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth < 560
                ? constraints.maxWidth
                : (constraints.maxWidth - AppSpacing.sm) / 2;
            return Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                SizedBox(
                  width: width,
                  child: _filter('Role', _role, const [
                    '',
                    ..._roles,
                  ], (value) => setState(() => _role = value ?? '')),
                ),
                SizedBox(
                  width: width,
                  child: _filter('Account status', _status, const [
                    '',
                    'active',
                    'disabled',
                  ], (value) => setState(() => _status = value ?? '')),
                ),
                SizedBox(
                  width: width,
                  child: _filter(
                    'Ward',
                    _ward,
                    [
                      '',
                      ...(_data['wards'] ?? const []).map(
                        (r) => r['id'] as String,
                      ),
                    ],
                    (value) => setState(() => _ward = value ?? ''),
                    labels: {
                      for (final row in _data['wards'] ?? const [])
                        row['id'] as String: row['name'] as String,
                    },
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _filter(
                    'Department',
                    _department,
                    [
                      '',
                      ...(_data['departments'] ?? const []).map(
                        (r) => r['id'] as String,
                      ),
                    ],
                    (value) => setState(() => _department = value ?? ''),
                    labels: {
                      for (final row in _data['departments'] ?? const [])
                        row['id'] as String: row['name'] as String,
                    },
                  ),
                ),
                SizedBox(
                  width: width,
                  child: TextField(
                    decoration: const InputDecoration(labelText: 'Wing'),
                    onChanged: (value) => setState(() => _wing = value.trim()),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        if (_visibleStaff.isEmpty)
          const EmptyState(message: 'No clinical staff match these filters.')
        else
          for (final member in _visibleStaff) _staffCard(member),
      ],
    );
  }

  Widget _filter(
    String label,
    String selected,
    List<String> values,
    ValueChanged<String?> onChanged, {
    Map<String, String> labels = const {},
  }) => DropdownButtonFormField<String>(
    initialValue: selected,
    decoration: InputDecoration(labelText: label),
    items: values
        .map(
          (value) => DropdownMenuItem(
            value: value,
            child: Text(
              value.isEmpty
                  ? 'All'
                  : labels[value] ?? value.replaceAll('_', ' '),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        )
        .toList(),
    onChanged: onChanged,
  );

  Widget _staffCard(Map<String, dynamic> member) {
    final assignedNurses = _staff.where((candidate) {
      if (candidate['role'] != 'nurse') return false;
      return _assignments(candidate).any(
        (assignment) => assignment['reporting_head_nurse_id'] == member['id'],
      );
    }).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        member['full_name'] as String? ?? '',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text('@${member['username']}'),
                    ],
                  ),
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    StatusChip(
                      label: (member['role'] as String? ?? '').replaceAll(
                        '_',
                        ' ',
                      ),
                    ),
                    StatusChip(label: member['status'] as String? ?? ''),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('Assigned: ${_locations(member)}'),
            Text('Weekly shifts: ${_shiftSummary(member)}'),
            if (member['role'] == 'head_nurse')
              Text('Nurses supervised: $assignedNurses'),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                TextButton.icon(
                  onPressed: () => _viewProfile(member),
                  icon: const Icon(Icons.person_outline),
                  label: const Text('View profile'),
                ),
                TextButton.icon(
                  onPressed: () => _openEdit(member),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit assignments'),
                ),
                TextButton(
                  onPressed: () => _changeStatus(member),
                  child: Text(
                    member['status'] == 'active' ? 'Deactivate' : 'Activate',
                  ),
                ),
                TextButton(
                  onPressed: () => _resetPassword(member),
                  child: const Text('Edit password'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _viewProfile(Map<String, dynamic> member) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(member['full_name'] as String? ?? 'Clinical staff'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Username: ${member['username'] ?? ''}'),
              Text('Role: ${member['role'] ?? ''}'),
              Text('Phone: ${member['contact_phone'] ?? 'Not provided'}'),
              Text('Status: ${member['status'] ?? ''}'),
              Text('Assigned: ${_locations(member)}'),
              Text('Weekly shifts: ${_shiftSummary(member)}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openCreate({String? role}) async {
    final result = await showDialog<AppResult<StaffMember>>(
      context: context,
      builder: (context) => _ClinicalStaffForm(
        options: _data,
        repository: widget.repository,
        initialRole: role,
      ),
    );
    if (result == null || !mounted) return;
    _showResult(result);
    await _load();
  }

  Future<void> _openEdit(Map<String, dynamic> member) async {
    final result = await showDialog<AppResult<void>>(
      context: context,
      builder: (context) => _ClinicalStaffForm(
        options: _data,
        repository: widget.repository,
        staff: member,
      ),
    );
    if (result == null || !mounted) return;
    _showResult(result);
    await _load();
  }

  Future<void> _changeStatus(Map<String, dynamic> member) async {
    final next = member['status'] == 'active' ? 'disabled' : 'active';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${next == 'active' ? 'Activate' : 'Deactivate'} account?'),
        content: Text('Update ${member['username']} to $next?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    final result = await widget.repository.setStaffStatus(
      member['id'] as String,
      next,
    );
    if (!mounted) return;
    _showResult(result);
    await _load();
  }

  Future<void> _resetPassword(Map<String, dynamic> member) async {
    final password = await showDialog<String>(
      context: context,
      builder: (context) =>
          _PasswordDialog(username: member['username'] as String? ?? ''),
    );
    if (password == null || !mounted) return;
    final result = await widget.repository.resetStaffPassword(
      member['id'] as String,
      password,
    );
    if (!mounted) return;
    _showResult(result);
    await _load();
  }

  void _showResult(AppResult<Object?> result) {
    final message = switch (result) {
      AppSuccess<Object?>() => 'Clinical staff account updated.',
      AppFailure<Object?>(:final message) => message,
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ClinicalStaffForm extends StatefulWidget {
  const _ClinicalStaffForm({
    required this.options,
    required this.repository,
    this.staff,
    this.initialRole,
  });

  final Map<String, List<Map<String, dynamic>>> options;
  final AdminRepository repository;
  final Map<String, dynamic>? staff;
  final String? initialRole;

  @override
  State<_ClinicalStaffForm> createState() => _ClinicalStaffFormState();
}

class _ClinicalStaffFormState extends State<_ClinicalStaffForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.staff?['full_name'] as String? ?? '',
  );
  late final _username = TextEditingController();
  late final _password = TextEditingController();
  late final _phone = TextEditingController(
    text: widget.staff?['contact_phone'] as String? ?? '',
  );
  late String _role =
      widget.staff?['role'] as String? ?? widget.initialRole ?? 'nurse';
  late final List<Map<String, dynamic>> _assignments =
      List<Map<String, dynamic>>.from(
        (widget.staff?['clinical_staff_assignments'] as List? ?? const []).map((
          item,
        ) {
          final assignment = Map<String, dynamic>.from(item as Map);
          assignment['shifts'] = List<Map<String, dynamic>>.from(
            (assignment['clinical_staff_shifts'] as List? ??
                    assignment['shifts'] as List? ??
                    const [])
                .map((shift) => Map<String, dynamic>.from(shift as Map)),
          );
          return assignment;
        }),
      );
  bool _active = true;
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    if (_assignments.isEmpty) _assignments.add(_newAssignment());
  }

  Map<String, dynamic> _newAssignment() => {
    'assignment_role': _role,
    'is_active': true,
    'shifts': <Map<String, dynamic>>[],
  };

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.staff == null
          ? 'Create Clinical Staff Account'
          : 'Edit Clinical Staff',
    ),
    content: SizedBox(
      width: 560,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_saveError != null) ...[
                Material(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: SelectableText(
                            _saveError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (widget.staff == null)
                DropdownButtonFormField<String>(
                  initialValue: _role,
                  decoration: const InputDecoration(labelText: 'Staff role'),
                  items: const [
                    DropdownMenuItem(value: 'nurse', child: Text('Nurse')),
                    DropdownMenuItem(
                      value: 'head_nurse',
                      child: Text('Head Nurse'),
                    ),
                    DropdownMenuItem(
                      value: 'medical_officer',
                      child: Text('Medical Officer'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      _role = value;
                      _assignments
                        ..clear()
                        ..add(_newAssignment());
                    });
                  },
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusChip(label: _role.replaceAll('_', ' ')),
                ),
              _textField('Full name', _name),
              _textField('Phone number', _phone, required: false),
              if (widget.staff == null) ...[
                _textField(
                  'Username',
                  _username,
                  validator: (value) =>
                      value == null ||
                          !RegExp(r'^[a-z0-9._-]{3,40}$')
                              .hasMatch(value.trim().toLowerCase())
                      ? 'Use 3-40 lowercase letters, digits, dot, underscore or hyphen.'
                      : null,
                ),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Temporary password',
                  ),
                  validator: (value) => value == null || value.length < 8
                      ? 'Use at least 8 characters.'
                      : null,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Account active'),
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              for (var index = 0; index < _assignments.length; index++)
                _assignmentEditor(index),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      setState(() => _assignments.add(_newAssignment())),
                  icon: const Icon(Icons.add),
                  label: const Text('Add location / shift'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving...' : 'Save'),
      ),
    ],
  );

  Widget _textField(
    String label,
    TextEditingController controller, {
    bool required = true,
    String? Function(String?)? validator,
  }) => TextFormField(
    controller: controller,
    decoration: InputDecoration(labelText: label),
    validator:
        validator ??
        (value) => required && (value == null || value.trim().isEmpty)
            ? 'Required'
            : null,
  );

  Widget _assignmentEditor(int index) {
    final row = _assignments[index];
    final wardId = row['ward_id'] as String?;
    final departmentId = row['department_id'] as String?;
    List<Map<String, dynamic>> options(String key) =>
        widget.options[key] ?? const [];
    final occupiedHeadNurseWards = <String>{};
    for (final headNurse in options('head_nurses')) {
      if (headNurse['id'] == widget.staff?['id']) continue;
      final assignments =
          headNurse['clinical_staff_assignments'] as List? ?? const [];
      for (final assignment in assignments) {
        if (assignment is Map &&
            assignment['is_active'] == true &&
            assignment['ward_id'] is String) {
          occupiedHeadNurseWards.add(assignment['ward_id'] as String);
        }
      }
    }
    final otherSelectedHeadNurseWards = <String>{
      for (
        var assignmentIndex = 0;
        assignmentIndex < _assignments.length;
        assignmentIndex++
      )
        if (assignmentIndex != index &&
            _assignments[assignmentIndex]['is_active'] != false &&
            _assignments[assignmentIndex]['ward_id'] is String)
          _assignments[assignmentIndex]['ward_id'] as String,
    };
    final wardBeds = options('beds')
        .where(
          (bed) =>
              bed['ward_id'] == wardId &&
              !['maintenance', 'inactive'].contains(bed['status']) &&
              !['maintenance', 'inactive'].contains(bed['room_status']),
        )
        .toList();
    final rangeStart = row['bed_range_start_id'] as String?;
    final startIndex = wardBeds.indexWhere((bed) => bed['id'] == rangeStart);
    final rangeEndBeds = startIndex < 0
        ? wardBeds
        : wardBeds.skip(startIndex).toList();

    Widget select(
      String label,
      String key,
      List<Map<String, dynamic>> rows,
      String display, {
      bool required = false,
      bool Function(Map<String, dynamic>)? filter,
    }) {
      final items = rows.where(filter ?? (_) => true).toList();
      final current = row[key] as String?;
      return DropdownButtonFormField<String>(
        initialValue: items.any((item) => item['id'] == current)
            ? current
            : null,
        decoration: InputDecoration(labelText: label),
        validator: required && current == null ? (_) => 'Required' : null,
        items: [
          for (final item in items)
            DropdownMenuItem<String>(
              value: item['id'] as String,
              child: Text(
                item[display]?.toString() ?? '',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (value) => setState(() {
          row[key] = value;
          if (key == 'ward_id') {
            row.remove('room_id');
            row.remove('bed_id');
            row.remove('bed_range_start_id');
            row.remove('bed_range_end_id');
            row.remove('reporting_head_nurse_id');
          } else if (key == 'bed_range_start_id') {
            row.remove('bed_range_end_id');
          } else if (key == 'department_id') {
            row.remove('doctor_id');
          }
        }),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text('Assignment ${index + 1}')),
                const Text('Active'),
                Switch(
                  value: row['is_active'] != false,
                  onChanged: (value) => setState(() {
                    row['is_active'] = value;
                  }),
                ),
                if (_assignments.length > 1)
                  IconButton(
                    tooltip: 'Remove assignment',
                    onPressed: () =>
                        setState(() => _assignments.removeAt(index)),
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
            if (_role == 'nurse' || _role == 'head_nurse') ...[
              select(
                'Ward',
                'ward_id',
                options('wards')
                    .where(
                      (ward) =>
                          (!occupiedHeadNurseWards.contains(ward['id']) ||
                              ward['id'] == row['ward_id']) &&
                          (_role != 'head_nurse' ||
                              !otherSelectedHeadNurseWards.contains(
                                ward['id'],
                              )),
                    )
                    .toList(),
                'name',
                required: true,
              ),
              if (_role == 'nurse')
                select(
                  'Reporting Head Nurse',
                  'reporting_head_nurse_id',
                  options('head_nurses'),
                  'full_name',
                  required: row['is_active'] != false,
                  filter: (candidate) {
                    if (wardId == null || candidate['status'] != 'active') {
                      return false;
                    }
                    final scopes = List<Map<String, dynamic>>.from(
                      (candidate['clinical_staff_assignments'] as List? ??
                              const [])
                          .map(
                            (item) => Map<String, dynamic>.from(item as Map),
                          ),
                    );
                    return scopes.any(
                      (scope) =>
                          scope['is_active'] == true &&
                          scope['ward_id'] == wardId &&
                          scope['assignment_role'] == 'head_nurse',
                    );
                  },
                ),
              if (_role == 'nurse') ...[
                select(
                  'First bed in ward range',
                  'bed_range_start_id',
                  wardBeds,
                  'assignment_label',
                  required: row['is_active'] != false,
                ),
                select(
                  'Last bed in ward range',
                  'bed_range_end_id',
                  rangeEndBeds,
                  'assignment_label',
                  required: row['is_active'] != false,
                ),
              ],
              if (_role == 'head_nurse')
                const Text(
                  'One active Head Nurse can be assigned to each ward.',
                ),
            ] else ...[
              select(
                'Department',
                'department_id',
                options('departments'),
                'name',
                required: true,
              ),
              select(
                'Linked doctor profile (required for approving orders)',
                'doctor_id',
                options('doctors'),
                'full_name',
                required: true,
                filter: (item) =>
                    departmentId == null ||
                    item['department_id'] == departmentId,
              ),
              select(
                'Assigned ward (optional)',
                'ward_id',
                options('wards'),
                'name',
              ),
            ],
            _weeklyShiftEditor(row),
          ],
        ),
      ),
    );
  }

  Widget _weeklyShiftEditor(Map<String, dynamic> assignment) {
    final shifts = List<Map<String, dynamic>>.from(
      assignment['shifts'] as List? ?? const [],
    );
    assignment['shifts'] = shifts;
    const weekdays = <int, String>{
      1: 'Monday',
      2: 'Tuesday',
      3: 'Wednesday',
      4: 'Thursday',
      5: 'Friday',
      6: 'Saturday',
      7: 'Sunday',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.sm),
          child: Text(
            'Recurring weekly shifts',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        for (var index = 0; index < shifts.length; index++)
          _shiftRow(shifts, index, weekdays),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(
              () => shifts.add({
                'weekday': _nextWeekday(shifts),
                'shift_name': 'Day',
                'starts_at': '08:00',
                'ends_at': '16:00',
                'is_active': true,
              }),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Add weekday shift'),
          ),
        ),
      ],
    );
  }

  Widget _shiftRow(
    List<Map<String, dynamic>> shifts,
    int index,
    Map<int, String> weekdays,
  ) {
    final shift = shifts[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: shift['weekday'] as int?,
                  decoration: const InputDecoration(labelText: 'Weekday'),
                  items: weekdays.entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                      )
                      .toList(),
                  validator: (value) {
                    if (value == null) return 'Choose a weekday';
                    if (shifts.indexWhere(
                          (other) =>
                              other['weekday'] == value &&
                              !identical(other, shift),
                        ) !=
                        -1) {
                      return 'Already scheduled';
                    }
                    return null;
                  },
                  onChanged: (value) =>
                      setState(() => shift['weekday'] = value),
                ),
              ),
              IconButton(
                tooltip: 'Remove shift',
                onPressed: () => setState(() => shifts.removeAt(index)),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          TextFormField(
            initialValue: shift['shift_name'] as String? ?? '',
            decoration: const InputDecoration(labelText: 'Shift name'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a shift name'
                : null,
            onChanged: (value) => shift['shift_name'] = value.trim(),
          ),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: shift['starts_at'] as String? ?? '',
                  decoration: const InputDecoration(
                    labelText: 'Starts (HH:MM)',
                  ),
                  validator: _validateTime,
                  onChanged: (value) => shift['starts_at'] = value.trim(),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: TextFormField(
                  initialValue: shift['ends_at'] as String? ?? '',
                  decoration: const InputDecoration(labelText: 'Ends (HH:MM)'),
                  validator: _validateTime,
                  onChanged: (value) => shift['ends_at'] = value.trim(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int _nextWeekday(List<Map<String, dynamic>> shifts) {
    for (var weekday = 1; weekday <= 7; weekday++) {
      if (!shifts.any((shift) => shift['weekday'] == weekday)) return weekday;
    }
    return 1;
  }

  String? _validateTime(String? value) {
    if (value == null || value.trim().isEmpty) return 'Required';
    return RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value.trim())
        ? null
        : 'Enter a time as HH:MM.';
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_assignments.isEmpty) return;
    final normalizedAssignments = _assignments.map((row) {
      final copy = Map<String, dynamic>.from(row)..['assignment_role'] = _role;
      for (final key in [
        'ward_id',
        'wing',
        'room_id',
        'bed_id',
        'bed_range_start_id',
        'bed_range_end_id',
        'reporting_head_nurse_id',
        'department_id',
        'doctor_id',
        'shift_name',
        'shift_start',
        'shift_end',
      ]) {
        if (copy[key] == '') copy[key] = null;
      }
      if (_role == 'nurse' || _role == 'head_nurse') {
        copy['wing'] = null;
        copy['room_id'] = null;
        copy['bed_id'] = null;
      }
      if (_role == 'head_nurse') {
        copy['bed_range_start_id'] = null;
        copy['bed_range_end_id'] = null;
      }
      copy['shifts'] = List<Map<String, dynamic>>.from(
        copy['shifts'] as List? ?? const [],
      );
      return copy;
    }).toList();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    if (widget.staff == null) {
      final result = await widget.repository.createStaff(
        StaffAccountDraft(
          fullName: _name.text.trim(),
          username: _username.text.trim().toLowerCase(),
          password: _password.text,
          role: _role,
          status: _active ? 'active' : 'disabled',
          contactPhone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
          departmentId: normalizedAssignments.first['department_id'] as String?,
          assignments: normalizedAssignments,
        ),
      );
      if (!mounted) return;
      switch (result) {
        case AppSuccess<StaffMember>():
          Navigator.pop(context, result);
        case AppFailure<StaffMember>(:final message):
          setState(() {
            _saving = false;
            _saveError = message;
          });
      }
      return;
    }

    final departmentId = _role == 'medical_officer'
        ? normalizedAssignments.first['department_id'] as String?
        : null;
    final result = await widget.repository.saveClinicalStaffAssignments(
      staffId: widget.staff!['id'] as String,
      fullName: _name.text.trim(),
      contactPhone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      departmentId: departmentId,
      assignments: normalizedAssignments,
    );
    if (!mounted) return;
    switch (result) {
      case AppSuccess<void>():
        Navigator.pop(context, result);
      case AppFailure<void>(:final message):
        setState(() {
          _saving = false;
          _saveError = message;
        });
    }
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.username});

  final String username;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Reset password for ${widget.username}'),
    content: TextField(
      controller: _password,
      obscureText: true,
      decoration: const InputDecoration(labelText: 'New temporary password'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_password.text.length < 8) return;
          Navigator.pop(context, _password.text);
        },
        child: const Text('Reset'),
      ),
    ],
  );
}
