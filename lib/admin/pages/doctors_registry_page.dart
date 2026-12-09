import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_result.dart';
import '../../core/patient_identity.dart';
import '../../core/repositories/admin_repository.dart';
import '../core/constants/app_spacing.dart';
import '../core/widgets/admin_widgets.dart';
import '../models/staff_account_draft.dart';

class DoctorsRegistryPage extends StatefulWidget {
  const DoctorsRegistryPage({
    super.key,
    required this.repository,
    this.preselectedStaffId,
    this.onPreselectionHandled,
  });

  final AdminRepository repository;
  final String? preselectedStaffId;
  final VoidCallback? onPreselectionHandled;

  @override
  State<DoctorsRegistryPage> createState() => _DoctorsRegistryPageState();
}

class _DoctorsRegistryPageState extends State<DoctorsRegistryPage> {
  List<Map<String, dynamic>> _doctors = const [];
  List<Map<String, dynamic>> _availableConsultants = const [];
  List<Map<String, dynamic>> _consultantAccounts = const [];
  List<String> _doctorColumns = const [];
  List<Map<String, dynamic>> _departments = const [];
  bool _loading = true;
  String? _error;
  bool _preselectionHandled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DoctorsRegistryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.preselectedStaffId != oldWidget.preselectedStaffId) {
      _preselectionHandled = false;
      if (!_loading) _openPreselectedAccount();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final doctors = await widget.repository.listDoctors();
    final consultants = await widget.repository.listAvailableConsultants();
    final allConsultants = await widget.repository.listConsultantAccounts();
    final columns = await widget.repository.listDoctorColumns();
    final departments = await widget.repository.listDoctorDepartments();
    if (!mounted) return;
    if (doctors case AppFailure<List<Map<String, dynamic>>>(:final message)) {
      setState(() {
        _error = message;
        _loading = false;
      });
      return;
    }
    if (consultants case AppFailure<List<Map<String, dynamic>>>(
      :final message,
    )) {
      setState(() {
        _error = message;
        _loading = false;
      });
      return;
    }
    if (allConsultants case AppFailure<List<Map<String, dynamic>>>(
      :final message,
    )) {
      setState(() {
        _error = message;
        _loading = false;
      });
      return;
    }
    if (columns case AppFailure<List<String>>(:final message)) {
      setState(() {
        _error = message;
        _loading = false;
      });
      return;
    }
    if (departments case AppFailure<List<Map<String, dynamic>>>(
      :final message,
    )) {
      setState(() {
        _error = message;
        _loading = false;
      });
      return;
    }
    setState(() {
      _doctors = (doctors as AppSuccess<List<Map<String, dynamic>>>).data;
      _availableConsultants =
          (consultants as AppSuccess<List<Map<String, dynamic>>>).data;
      _consultantAccounts =
          (allConsultants as AppSuccess<List<Map<String, dynamic>>>).data;
      _doctorColumns = (columns as AppSuccess<List<String>>).data;
      _departments =
          (departments as AppSuccess<List<Map<String, dynamic>>>).data;
      _loading = false;
    });
    _openPreselectedAccount();
  }

  void _openPreselectedAccount() {
    final accountId = widget.preselectedStaffId;
    if (_preselectionHandled || accountId == null) return;
    final account = _availableConsultants
        .where((row) => row['id'] == accountId)
        .firstOrNull;
    if (account == null) {
      _preselectionHandled = true;
      widget.onPreselectionHandled?.call();
      return;
    }
    _preselectionHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _showDoctorForm(
          availableAccounts: _availableConsultants,
          preselectedAccount: account,
        );
        widget.onPreselectionHandled?.call();
      }
    });
  }

  Future<void> _showDoctorForm({
    Map<String, dynamic>? doctor,
    List<Map<String, dynamic>>? availableAccounts,
    Map<String, dynamic>? preselectedAccount,
  }) async {
    final accounts = availableAccounts ?? _availableConsultants;
    final linked = _asMap(doctor?['staff_profiles']);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => _DoctorFormDialog(
        repository: widget.repository,
        columns: _doctorColumns,
        departments: _departments,
        accounts: accounts,
        doctor: doctor,
        linkedAccount: linked,
        preselectedAccount: preselectedAccount,
      ),
    );
    if (result == true && mounted) await _load();
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first as Map);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: _load);
    }
    final linkedIds = _doctors
        .map((row) => row['staff_profiles'])
        .map(_asMap)
        .whereType<Map<String, dynamic>>()
        .map((profile) => profile['id'])
        .whereType<String>()
        .toSet();
    final unlinkedConsultants =
        _consultantAccounts
            .where((account) => !linkedIds.contains(account['id']))
            .toList()
          ..sort(
            (a, b) => (a['full_name'] as String? ?? '').compareTo(
              b['full_name'] as String? ?? '',
            ),
          );
    final unlinkedDoctors = _doctors
        .where((row) => _asMap(row['staff_profiles']) == null)
        .toList();

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Doctors Registry',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _showDoctorForm(),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add Doctor'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (unlinkedConsultants.isNotEmpty || unlinkedDoctors.isNotEmpty)
          Card(
            color: Colors.amber.shade50,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Account link review',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (unlinkedConsultants.isEmpty && unlinkedDoctors.isEmpty)
                    const Text(
                      'All consultant accounts and doctors are linked.',
                    ),
                  for (final account in unlinkedConsultants)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.person_off_outlined),
                      title: Text(
                        'Consultant without doctor profile: '
                        '${account['full_name']} (${account['username']})',
                      ),
                      trailing: account['status'] == 'active'
                          ? TextButton(
                              onPressed: () =>
                                  _showDoctorForm(preselectedAccount: account),
                              child: const Text('Link'),
                            )
                          : const Text('Account disabled'),
                    ),
                  for (final doctor in unlinkedDoctors)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.link_off),
                      title: Text(
                        'Doctor without login account: ${doctor['full_name']}',
                      ),
                      trailing: TextButton(
                        onPressed: () => _showDoctorForm(doctor: doctor),
                        child: const Text('Edit'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Doctor')),
              DataColumn(label: Text('Login account')),
              DataColumn(label: Text('Category')),
              DataColumn(label: Text('Specialization')),
              DataColumn(label: Text('CNIC')),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('')),
            ],
            rows: _doctors.map((doctor) {
              final linked = _asMap(doctor['staff_profiles']);
              return DataRow(
                cells: [
                  DataCell(Text(doctor['full_name']?.toString() ?? '')),
                  DataCell(
                    linked == null
                        ? const StatusChip(label: 'No login assigned')
                        : Text(linked['username']?.toString() ?? ''),
                  ),
                  DataCell(Text(doctor['category']?.toString() ?? '')),
                  DataCell(Text(doctor['specialization']?.toString() ?? '')),
                  DataCell(Text(displayNationalId(doctor['cnic'] as String?))),
                  DataCell(
                    StatusChip(label: doctor['status']?.toString() ?? ''),
                  ),
                  DataCell(
                    IconButton(
                      tooltip: 'Edit doctor and account link',
                      onPressed: () => _showDoctorForm(doctor: doctor),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class _DoctorFormDialog extends StatefulWidget {
  const _DoctorFormDialog({
    required this.repository,
    required this.columns,
    required this.departments,
    required this.accounts,
    required this.doctor,
    required this.linkedAccount,
    required this.preselectedAccount,
  });

  final AdminRepository repository;
  final List<String> columns;
  final List<Map<String, dynamic>> departments;
  final List<Map<String, dynamic>> accounts;
  final Map<String, dynamic>? doctor;
  final Map<String, dynamic>? linkedAccount;
  final Map<String, dynamic>? preselectedAccount;

  @override
  State<_DoctorFormDialog> createState() => _DoctorFormDialogState();
}

class _DoctorFormDialogState extends State<_DoctorFormDialog> {
  static const _doctorTypes = [
    'Consultant',
    'Junior Consultant',
    'Medical Officer',
    'Surgeon',
    'Visiting Doctor',
  ];
  static const _optionalFields = <String, String>{
    'qualification': 'Qualification',
    'registration_number': 'Registration number',
    'consultation_fee': 'Consultation fee',
    'contact_phone': 'Contact phone',
    'availability': 'Availability',
  };

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _otherCategory = TextEditingController();
  final _specialization = TextEditingController();
  final _dateOfBirth = TextEditingController();
  final _cnic = TextEditingController();
  final _optionalControllers = <String, TextEditingController>{};
  String _categoryType = 'Consultant';
  String? _departmentId;
  Uint8List? _licenseBytes;
  String? _licenseFileName;
  String? _signedLicenseUrl;
  String _status = 'active';
  String? _accountId;
  String? _error;
  bool _createLogin = false;
  bool _saving = false;
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();

  bool get _isEditing => widget.doctor != null;

  @override
  void initState() {
    super.initState();
    final doctor = widget.doctor;
    final account = widget.preselectedAccount ?? widget.linkedAccount;
    _name.text =
        doctor?['full_name'] as String? ??
        account?['full_name'] as String? ??
        '';
    final existingCategory = doctor?['category'] as String? ?? '';
    final existingType = _normalizedDoctorType(existingCategory);
    if (existingCategory.trim().isEmpty) {
      _categoryType = 'Consultant';
    } else if (existingType == null) {
      _categoryType = 'Other';
      _otherCategory.text = existingCategory;
    } else {
      _categoryType = existingType;
    }
    _specialization.text = doctor?['specialization'] as String? ?? '';
    _dateOfBirth.text = doctor?['date_of_birth'] as String? ?? '';
    _cnic.text = doctor?['cnic'] as String? ?? '';
    _departmentId = doctor?['department_id'] as String?;
    _status = doctor?['status'] as String? ?? 'active';
    _accountId = account?['id'] as String?;
    _createLogin =
        _isMedicalOfficer && (doctor == null || widget.linkedAccount == null);
    for (final entry in _optionalFields.entries) {
      if (widget.columns.contains(entry.key)) {
        _optionalControllers[entry.key] = TextEditingController(
          text: doctor?[entry.key]?.toString() ?? '',
        );
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _otherCategory.dispose();
    _specialization.dispose();
    _dateOfBirth.dispose();
    _cnic.dispose();
    _username.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    for (final controller in _optionalControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> get _accounts {
    final rows = [...widget.accounts];
    final linked = widget.linkedAccount;
    if (linked != null && !rows.any((row) => row['id'] == linked['id'])) {
      rows.add(linked);
    }
    return rows;
  }

  bool get _isMedicalOfficer =>
      _categoryType == 'Medical Officer' ||
      (_categoryType == 'Other' &&
          const {
            'mo',
            'medical officer',
          }.contains(_otherCategory.text.trim().toLowerCase()));

  String _categoryValue() =>
      _categoryType == 'Other' ? _otherCategory.text.trim() : _categoryType;

  String? _normalizedDoctorType(String value) {
    final normalized = value.trim().toLowerCase();
    for (final type in _doctorTypes) {
      if (type.toLowerCase() == normalized) return type;
    }
    if (normalized == 'mo') return 'Medical Officer';
    return null;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_isMedicalOfficer && _departmentId == null) {
      setState(() => _error = 'Choose a department for this Medical Officer.');
      return;
    }
    if (_isMedicalOfficer && !_createLogin && _accountId == null) {
      setState(
        () => _error = 'Create a Medical Officer login for this profile.',
      );
      return;
    }
    if (!_isEditing && !_createLogin && _accountId == null) {
      setState(() => _error = 'Choose an account or create a login.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final values = <String, dynamic>{
      'full_name': _name.text.trim(),
      'category': _categoryValue(),
      'specialization': _specialization.text.trim(),
      'status': _status,
      'department_id': _isMedicalOfficer ? _departmentId : null,
      for (final entry in _optionalControllers.entries)
        entry.key: entry.key == 'consultation_fee'
            ? (entry.value.text.trim().isEmpty
                  ? null
                  : num.tryParse(entry.value.text.trim()))
            : (entry.value.text.trim().isEmpty
                  ? null
                  : entry.value.text.trim()),
    };
    if (_optionalControllers.containsKey('consultation_fee') &&
        _optionalControllers['consultation_fee']!.text.trim().isNotEmpty &&
        values['consultation_fee'] == null) {
      setState(() {
        _saving = false;
        _error = 'Consultation fee must be a number.';
      });
      return;
    }
    final result = await widget.repository.saveDoctor(
      doctorId: widget.doctor?['id'] as String?,
      values: values,
      existingStaffId: _createLogin ? null : _accountId,
      newLogin: _createLogin
          ? StaffAccountDraft(
              fullName: _name.text.trim(),
              username: _username.text.trim().toLowerCase(),
              password: _password.text,
              role: _isMedicalOfficer ? 'medical_officer' : 'consultant',
              status: 'active',
            )
          : null,
    );
    if (!mounted) return;
    switch (result) {
      case AppSuccess<Map<String, dynamic>>(:final data):
        final privateResult = await widget.repository.saveDoctorPrivateDetails(
          doctorId: data['id'] as String,
          dateOfBirth: _dateOfBirth.text.trim(),
          cnic: _cnic.text.trim(),
          licenseBytes: _licenseBytes,
          licenseFileName: _licenseFileName,
        );
        if (!mounted) return;
        if (privateResult case AppFailure<void>(:final message)) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Doctor profile saved, but private details could not be '
                'saved: $message',
              ),
            ),
          );
        }
        Navigator.pop(context, true);
      case AppFailure<Map<String, dynamic>>(:final message):
        setState(() {
          _saving = false;
          _error = message;
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_isEditing ? 'Edit Doctor' : 'Add Doctor'),
    content: SizedBox(
      width: 560,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Login account',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              if (widget.linkedAccount == null)
                Wrap(
                  spacing: 8,
                  children: [
                    if (!_isMedicalOfficer)
                      ChoiceChip(
                        label: const Text('Link existing consultant account'),
                        selected: !_createLogin,
                        onSelected: (_) => setState(() => _createLogin = false),
                      ),
                    ChoiceChip(
                      label: const Text('Create new login'),
                      selected: _createLogin,
                      onSelected: (_) => setState(() => _createLogin = true),
                    ),
                  ],
                ),
              if (_isMedicalOfficer)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _departmentId == null
                        ? 'Medical Officer accounts require a department and '
                              'will appear in Clinical Staff Management.'
                        : 'This account will be created as a Medical Officer '
                              'and assigned to the selected department.',
                  ),
                ),
              if (_createLogin &&
                  (widget.linkedAccount == null || !_isEditing)) ...[
                TextFormField(
                  controller: _username,
                  decoration: const InputDecoration(labelText: 'Username'),
                  validator: (value) =>
                      value == null ||
                          !RegExp(r'^[a-z0-9._-]{3,40}$')
                              .hasMatch(value.trim().toLowerCase())
                      ? 'Enter 3-40 lowercase letters, digits, dots, underscores or hyphens'
                      : null,
                ),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                  validator: (value) => value == null || value.length < 8
                      ? 'Use at least 8 characters'
                      : null,
                ),
                TextFormField(
                  controller: _confirmPassword,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm password',
                  ),
                  validator: (value) =>
                      value != _password.text ? 'Passwords do not match' : null,
                ),
              ] else if (!_isMedicalOfficer ||
                  widget.linkedAccount != null) ...[
                DropdownButtonFormField<String?>(
                  initialValue: _accountId,
                  decoration: InputDecoration(
                    labelText: _isEditing
                        ? 'Linked login account'
                        : 'Choose consultant account',
                  ),
                  items: [
                    if (_isEditing)
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('No login assigned'),
                      ),
                    for (final account in _accounts)
                      DropdownMenuItem<String?>(
                        value: account['id'] as String,
                        child: Text(
                          '${account['full_name']} (${account['username']})',
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _accountId = value;
                    final match = _accounts
                        .where((account) => account['id'] == value)
                        .firstOrNull;
                    if (match != null) {
                      _name.text = match['full_name'] as String? ?? '';
                    }
                  }),
                  validator: (value) => !_isEditing && value == null
                      ? 'Choose an active consultant account'
                      : null,
                ),
              ],
              if (widget.linkedAccount != null && _isEditing)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => _resetPassword(widget.linkedAccount!),
                    icon: const Icon(Icons.lock_reset),
                    label: const Text('Edit password'),
                  ),
                ),
              const Divider(height: 28),
              const Text(
                'Doctor details',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Full name'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter the doctor name'
                    : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: _categoryType,
                decoration: const InputDecoration(labelText: 'Doctor type'),
                items: [
                  for (final type in [..._doctorTypes, 'Other'])
                    DropdownMenuItem(value: type, child: Text(type)),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _categoryType = value;
                    if (_isMedicalOfficer &&
                        (widget.linkedAccount == null || !_isEditing)) {
                      _createLogin = true;
                    }
                  });
                },
              ),
              if (_categoryType == 'Other')
                TextFormField(
                  controller: _otherCategory,
                  decoration: const InputDecoration(
                    labelText: 'Other doctor type',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter the doctor type'
                      : null,
                ),
              TextFormField(
                controller: _specialization,
                decoration: const InputDecoration(labelText: 'Specialization'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a specialization'
                    : null,
              ),
              if (_isMedicalOfficer)
                DropdownButtonFormField<String>(
                  initialValue: _departmentId,
                  decoration: const InputDecoration(labelText: 'Department'),
                  items: [
                    for (final department in widget.departments)
                      DropdownMenuItem(
                        value: department['id'] as String,
                        child: Text(department['name'] as String? ?? ''),
                      ),
                  ],
                  onChanged: (value) => setState(() => _departmentId = value),
                  validator: (value) =>
                      value == null ? 'Choose a department' : null,
                ),
              TextFormField(
                controller: _dateOfBirth,
                keyboardType: TextInputType.datetime,
                decoration: const InputDecoration(
                  labelText: 'Date of birth (YYYY-MM-DD)',
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty && _isEditing) return null;
                  if (text.isEmpty) return 'Enter the date of birth';
                  final parsed = DateTime.tryParse(text);
                  if (parsed == null ||
                      parsed.isAfter(DateTime.now()) ||
                      parsed.toIso8601String().substring(0, 10) != text) {
                    return 'Enter a valid past date as YYYY-MM-DD';
                  }
                  return null;
                },
              ),
              TextFormField(
                controller: _cnic,
                decoration: const InputDecoration(labelText: 'CNIC'),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty && _isEditing) return null;
                  return canonicalNationalId(text) != null
                      ? null
                      : 'Enter a valid 13-digit CNIC, with or without dashes';
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickLicense,
                    icon: const Icon(Icons.upload_file),
                    label: Text(
                      _licenseFileName ?? 'Upload licence (PDF/JPG/PNG)',
                    ),
                  ),
                  if ((widget.doctor?['license_document_path'] as String? ?? '')
                      .isNotEmpty)
                    TextButton(
                      onPressed: _loadSignedLicenseLink,
                      child: const Text('View stored licence'),
                    ),
                  if (_signedLicenseUrl != null)
                    TextButton(
                      onPressed: _openSignedLicense,
                      child: const Text('Open licence'),
                    ),
                ],
              ),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Active')),
                  DropdownMenuItem(value: 'on_leave', child: Text('On leave')),
                  DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                ],
                onChanged: (value) => setState(() => _status = value!),
              ),
              for (final entry in _optionalControllers.entries)
                TextFormField(
                  controller: entry.value,
                  keyboardType: entry.key == 'consultation_fee'
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: _optionalFields[entry.key],
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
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
        child: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(_isEditing ? 'Save changes' : 'Save doctor'),
      ),
    ],
  );

  Future<void> _pickLicense() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (file == null) return;
      final size = await file.length();
      if (size != null && size > 10 * 1024 * 1024) {
        setState(() => _error = 'Licence files must be 10 MB or smaller.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        setState(() => _error = 'Licence files must be 10 MB or smaller.');
        return;
      }
      setState(() {
        _licenseBytes = bytes;
        _licenseFileName = file.name;
        _error = null;
      });
    } on Exception catch (error) {
      setState(() => _error = 'Could not select the licence file: $error');
    }
  }

  Future<void> _loadSignedLicenseLink() async {
    final path = widget.doctor?['license_document_path'] as String?;
    if (path == null || path.isEmpty) return;
    final result = await widget.repository.doctorLicenseUrl(path);
    if (!mounted) return;
    switch (result) {
      case AppSuccess<String>(:final data):
        setState(() => _signedLicenseUrl = data);
      case AppFailure<String>(:final message):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _openSignedLicense() async {
    final link = _signedLicenseUrl;
    if (link == null) return;
    final opened = await launchUrl(
      Uri.parse(link),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the licence document.')),
      );
    }
  }

  Future<void> _resetPassword(Map<String, dynamic> account) async {
    final password = TextEditingController();
    final key = GlobalKey<FormState>();
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reset password for ${account['username']}'),
        content: Form(
          key: key,
          child: TextFormField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'New password'),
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
            onPressed: () {
              if (key.currentState?.validate() ?? false) {
                Navigator.pop(context, password.text);
              }
            },
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) {
      password.dispose();
      return;
    }
    final result = await widget.repository.resetStaffPassword(
      account['id'] as String,
      selected,
    );
    password.dispose();
    if (!mounted) return;
    final message = switch (result) {
      AppSuccess<void>() =>
        'Password reset. The user must change it at next login.',
      AppFailure<void>(:final message) => message,
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
