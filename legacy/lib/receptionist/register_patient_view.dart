import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../core/app_result.dart';
import '../core/patient_identity.dart';
import '../core/repositories/receptionist_repository.dart';

class RegisterPatientView extends StatefulWidget {
  const RegisterPatientView({super.key});

  @override
  State<RegisterPatientView> createState() => _RegisterPatientViewState();
}

class _RegisterPatientViewState extends State<RegisterPatientView> {
  final _patientFormKey = GlobalKey<FormState>();

  final _fullNameCtrl = TextEditingController();
  final _fatherNameCtrl = TextEditingController();
  final _cnicCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _complaintsCtrl = TextEditingController();

  String _selectedRelation = 'Father';
  String _selectedGender = 'Male';
  final ReceptionistRepository _repository = const ReceptionistRepository();
  List<Map<String, dynamic>> _doctors = const [];
  String? _selectedDoctorId;
  bool _isLoadingDoctors = true;
  bool _isSaving = false;
  String? _loadError;
  String? _requestKey;
  String? _pendingBedId;

  @override
  void initState() {
    super.initState();
    _loadDoctors();
  }

  Future<void> _loadDoctors() async {
    setState(() {
      _isLoadingDoctors = true;
      _loadError = null;
    });
    final result = await _repository.listDoctors();
    if (!mounted) return;
    switch (result) {
      case AppSuccess<List<Map<String, dynamic>>>(:final data):
        setState(() {
          _doctors = data;
          if (!_doctors.any((doctor) => doctor['id'] == _selectedDoctorId)) {
            _selectedDoctorId = null;
          }
          _isLoadingDoctors = false;
        });
      case AppFailure<List<Map<String, dynamic>>>(:final message):
        setState(() {
          _loadError = message;
          _isLoadingDoctors = false;
        });
    }
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _fatherNameCtrl.dispose();
    _cnicCtrl.dispose();
    _mobileCtrl.dispose();
    _cityCtrl.dispose();
    _addressCtrl.dispose();
    _complaintsCtrl.dispose();
    super.dispose();
  }

  String? _validateRequired(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'This field is required';
    }
    return null;
  }

  Future<void> _submitPatientPayload({required bool isAdmissionTrigger}) async {
    if (!(_patientFormKey.currentState?.validate() ?? false)) {
      return;
    }
    if (_isLoadingDoctors || _loadError != null) return;
    setState(() => _isSaving = true);
    String? bedId;
    if (isAdmissionTrigger) {
      // If the response was lost, the original bed may already be occupied by
      // this registration. Replay the same request before selecting another.
      bedId = _pendingBedId ?? await _chooseAvailableBed();
      if (!mounted) return;
      if (bedId == null) {
        setState(() => _isSaving = false);
        return;
      }
      _pendingBedId = bedId;
    }
    final random = Random.secure();
    _requestKey ??= base64UrlEncode(
      List.generate(16, (_) => random.nextInt(256)),
    );
    final result = await _repository.registerPatient(
      requestKey: _requestKey!,
      bedId: bedId,
      patient: {
        'full_name': _fullNameCtrl.text.trim(),
        'guardian_name': _fatherNameCtrl.text.trim(),
        'guardian_relation': _selectedRelation.toLowerCase(),
        'national_id': canonicalNationalId(_cnicCtrl.text),
        'phone': canonicalMobile(_mobileCtrl.text),
        'gender': _selectedGender.toLowerCase(),
        'city': _cityCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
      },
      chiefComplaint: _complaintsCtrl.text.trim(),
      encounterType: isAdmissionTrigger ? 'inpatient' : 'opd',
      doctorId: _selectedDoctorId,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);
    switch (result) {
      case AppSuccess<Map<String, dynamic>>(:final data):
        _requestKey = null;
        _pendingBedId = null;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              data['previous_registration'] == true
                  ? 'Registration already saved'
                  : 'Registration saved',
            ),
            content: SelectableText(
              [
                data['patient_name'] as String,
                'Medical record number: ${data['medical_record_number']}',
                if (data['token_number'] != null)
                  'Token: ${data['token_number']}',
                if (data['encounter_type'] == 'inpatient')
                  'Inpatient admission recorded.',
              ].join('\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        _patientFormKey.currentState?.reset();
        for (final controller in [
          _fullNameCtrl,
          _fatherNameCtrl,
          _cnicCtrl,
          _mobileCtrl,
          _cityCtrl,
          _addressCtrl,
          _complaintsCtrl,
        ]) {
          controller.clear();
        }
      case AppFailure<Map<String, dynamic>>(:final message, :final cause):
        if (cause is PostgrestException && cause.code == 'P0001') {
          _pendingBedId = null;
        }
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<String?> _chooseAvailableBed() async {
    final result = await _repository.listAvailableBeds();
    if (!mounted) return null;
    switch (result) {
      case AppFailure<List<Map<String, dynamic>>>(:final message):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
        return null;
      case AppSuccess<List<Map<String, dynamic>>>(:final data):
        return showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Choose a bed for admission'),
            children: [
              if (data.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No beds are available.'),
                ),
              for (final bed in data)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, bed['id'] as String),
                  child: Text(
                    [
                      if (bed['rooms']?['wards']?['name'] != null)
                        bed['rooms']['wards']['name'],
                      'Room ${bed['rooms']?['room_number'] ?? '—'}',
                      'Bed ${bed['bed_number']}',
                    ].join(' · '),
                  ),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
    String? hint,
    IconData? icon,
    int maxLines = 1,
    FormFieldValidator<String>? validator,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      validator: validator ?? _validateRequired,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        prefixIcon: icon == null ? null : Icon(icon),
        alignLabelWithHint: maxLines > 1,
      ),
    );
  }

  Widget _buildRelationDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _selectedRelation,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Relation *',
        border: OutlineInputBorder(),
      ),
      items: ['Father', 'Mother', 'Husband', 'Guardian'].map((relation) {
        return DropdownMenuItem(value: relation, child: Text(relation));
      }).toList(),
      onChanged: (value) {
        if (value != null) {
          setState(() => _selectedRelation = value);
        }
      },
    );
  }

  Widget _buildDoctorDropdown() {
    if (_isLoadingDoctors) {
      return const LinearProgressIndicator();
    }
    if (_loadError != null) {
      return Row(
        children: [
          Expanded(child: Text(_loadError!)),
          TextButton(onPressed: _loadDoctors, child: const Text('Retry')),
        ],
      );
    }
    if (_doctors.isEmpty) {
      return const Text('No active doctors are available.');
    }
    return DropdownButtonFormField<String>(
      initialValue: _selectedDoctorId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Assign Senior Consultant Doctor *',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.medical_services),
      ),
      items: _doctors.where((doctor) => doctor['status'] == 'active').map((
        doctor,
      ) {
        return DropdownMenuItem(
          value: doctor['id'] as String,
          child: Text(doctor['full_name'] as String? ?? ''),
        );
      }).toList(),
      onChanged: (value) {
        if (value != null) {
          setState(() => _selectedDoctorId = value);
        }
      },
    );
  }

  Widget _buildGenderSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Gender *',
          style: TextStyle(
            fontSize: 13,
            color: Colors.grey,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: ['Male', 'Female', 'Other'].map((gender) {
            final selected = _selectedGender == gender;

            return ChoiceChip(
              label: Text(gender),
              selected: selected,
              selectedColor: const Color(0xFFEFF6FF),
              checkmarkColor: const Color(0xFF2563EB),
              labelStyle: TextStyle(
                color: selected ? const Color(0xFF2563EB) : Colors.black87,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (value) {
                if (value) {
                  setState(() => _selectedGender = gender);
                }
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildResponsiveFields({
    required double width,
    required List<Widget> fields,
  }) {
    final columns = width >= 1000
        ? 3
        : width >= 600
        ? 2
        : 1;

    final gap = 16.0;
    final fieldWidth = (width - gap * (columns - 1)) / columns;

    return Wrap(
      spacing: gap,
      runSpacing: 16,
      children: fields.map((field) {
        return SizedBox(width: fieldWidth, child: field);
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final screenWidth = constraints.maxWidth;
            final horizontalPadding = screenWidth < 600 ? 16.0 : 32.0;

            return SingleChildScrollView(
              padding: EdgeInsets.all(horizontalPadding),
              child: Form(
                key: _patientFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'New Patient Registration Desk',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                        Chip(
                          label: const Text(
                            'New record',
                            style: TextStyle(
                              color: Color(0xFF2563EB),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          backgroundColor: const Color(0xFFEFF6FF),
                          side: const BorderSide(color: Color(0xFFBFDBFE)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(screenWidth < 600 ? 16 : 24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Demographics & Clinical Assignment Profile',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: Color(0xFF334155),
                            ),
                          ),
                          const SizedBox(height: 24),

                          _buildDoctorDropdown(),
                          const SizedBox(height: 16),

                          _buildResponsiveFields(
                            width:
                                screenWidth -
                                horizontalPadding * 2 -
                                (screenWidth < 600 ? 32 : 48),
                            fields: [
                              _buildTextField(
                                label: 'Patient Full Name *',
                                controller: _fullNameCtrl,
                                icon: Icons.person,
                              ),
                              _buildTextField(
                                label: 'Father / Husband Name *',
                                controller: _fatherNameCtrl,
                                icon: Icons.supervised_user_circle,
                              ),
                              _buildRelationDropdown(),
                              _buildTextField(
                                label: 'CNIC / B-Form (if available)',
                                validator: validateOptionalNationalId,
                                controller: _cnicCtrl,
                                hint: 'xxxxx-xxxxxxx-x',
                              ),
                              _buildTextField(
                                label: 'Mobile number (optional)',
                                validator: validateOptionalMobile,
                                controller: _mobileCtrl,
                                hint: '+923001234567',
                              ),
                              _buildGenderSelector(),
                              _buildTextField(
                                label: 'City *',
                                controller: _cityCtrl,
                                icon: Icons.location_city,
                              ),
                              _buildTextField(
                                label: 'Residential Address *',
                                controller: _addressCtrl,
                                icon: Icons.home,
                              ),
                            ],
                          ),

                          const SizedBox(height: 16),

                          _buildTextField(
                            label:
                                'Chief Complaints / Presenting Illness Notes *',
                            controller: _complaintsCtrl,
                            icon: Icons.note_alt,
                            maxLines: 3,
                          ),

                          const SizedBox(height: 32),

                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            alignment: WrapAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _isSaving
                                    ? null
                                    : () => _submitPatientPayload(
                                        isAdmissionTrigger: false,
                                      ),
                                icon: const Icon(
                                  Icons.confirmation_number_outlined,
                                ),
                                label: const Text('Generate OPD Token'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 18,
                                  ),
                                  side: const BorderSide(
                                    color: Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: _isSaving
                                    ? null
                                    : () => _submitPatientPayload(
                                        isAdmissionTrigger: true,
                                      ),
                                icon: const Icon(Icons.bed),
                                label: const Text('Select bed and admit'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF2563EB),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 18,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
