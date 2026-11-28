// CNIC lookup reads patient identity and visit history from Postgres.
import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/repositories/receptionist_repository.dart';

class CnicLookupView extends StatefulWidget {
  const CnicLookupView({super.key});

  @override
  State<CnicLookupView> createState() => _CnicLookupViewState();
}

class _CnicLookupViewState extends State<CnicLookupView> {
  final _repository = const ReceptionistRepository();
  final _formKey = GlobalKey<FormState>();
  final _cnic = TextEditingController();
  List<Map<String, dynamic>> _matches = const [];
  List<Map<String, dynamic>> _visits = const [];
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _cnic.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isLoading = true;
      _error = null;
      _matches = const [];
      _visits = const [];
    });
    final result = await _repository.lookupPatient(_cnic.text.trim());
    if (!mounted) return;
    switch (result) {
      case AppSuccess<List<Map<String, dynamic>>>(:final data):
        if (data.isNotEmpty) {
          final visits = await _repository.listVisits(
            data.first['id'] as String,
          );
          if (!mounted) return;
          switch (visits) {
            case AppSuccess<List<Map<String, dynamic>>>(:final data):
              _visits = data;
            case AppFailure<List<Map<String, dynamic>>>(:final message):
              _error = message;
          }
        }
        setState(() {
          _matches = data;
          _isLoading = false;
        });
      case AppFailure<List<Map<String, dynamic>>>(:final message):
        setState(() {
          _error = message;
          _isLoading = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text(
        'Patient Identity & CNIC Lookup',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 20),
      Form(
        key: _formKey,
        child: Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _cnic,
                decoration: const InputDecoration(
                  labelText: 'CNIC Number / B-Form',
                  hintText: 'xxxxx-xxxxxxx-x',
                  prefixIcon: Icon(Icons.badge),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a CNIC or B-Form number';
                  }
                  if (!RegExp(r'^\d{5}-?\d{7}-?\d$').hasMatch(value.trim())) {
                    return 'Enter a valid CNIC/B-Form number';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: _isLoading ? null : _search,
              icon: const Icon(Icons.search),
              label: const Text('Search'),
            ),
          ],
        ),
      ),
      if (_isLoading) ...[
        const SizedBox(height: 20),
        const Center(child: CircularProgressIndicator()),
      ],
      if (_error != null) ...[
        const SizedBox(height: 16),
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        TextButton(onPressed: _search, child: const Text('Retry')),
      ],
      if (!_isLoading &&
          _error == null &&
          _matches.isEmpty &&
          _cnic.text.isNotEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('No records yet')),
        ),
      if (_matches.isNotEmpty) _patientCard(_matches.first),
    ],
  );

  Widget _patientCard(Map<String, dynamic> patient) => Card(
    margin: const EdgeInsets.only(top: 20),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            patient['full_name']?.toString() ?? '',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text('MR Number: ${patient['medical_record_number'] ?? '—'}'),
          Text('National ID: ${patient['national_id'] ?? '—'}'),
          Text(
            'Guardian: ${patient['guardian_name'] ?? '—'} '
            '(${patient['guardian_relation'] ?? '—'})',
          ),
          Text('Phone: ${patient['phone'] ?? '—'}'),
          Text('Gender: ${patient['gender'] ?? '—'}'),
          Text('City: ${patient['city'] ?? '—'}'),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _editPatient(patient),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit patient'),
              ),
              OutlinedButton.icon(
                onPressed: () => _deletePatient(patient),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete patient'),
              ),
            ],
          ),
          const Divider(height: 32),
          Text(
            'Previous Visits',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_visits.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No records yet'),
            )
          else
            ..._visits.map(
              (visit) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${visit['token_number'] ?? 'No token'} · ${visit['encounter_type'] ?? ''}',
                ),
                subtitle: Text(
                  '${visit['started_at'] ?? ''} · ${visit['status'] ?? ''}',
                ),
              ),
            ),
          FilledButton.icon(
            onPressed: () async {
              final result = await _repository.createEncounter(
                patientId: patient['id'] as String,
              );
              if (!mounted) return;
              final message = switch (result) {
                AppSuccess<void>() => 'New token created.',
                AppFailure<void>(:final message) => message,
              };
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(message)));
              if (result is AppSuccess<void>) _search();
            },
            icon: const Icon(Icons.add),
            label: const Text('Generate New Token'),
          ),
        ],
      ),
    ),
  );

  Future<void> _editPatient(Map<String, dynamic> patient) async {
    final fields = <String, String>{
      'full_name': 'Full name',
      'guardian_name': 'Guardian name',
      'guardian_relation': 'Guardian relation',
      'national_id': 'National ID',
      'phone': 'Phone',
      'gender': 'Gender (male/female/other)',
      'city': 'City',
      'address': 'Address',
    };
    final controllers = {
      for (final entry in fields.entries)
        entry.key: TextEditingController(
          text: patient[entry.key]?.toString() ?? '',
        ),
    };
    final formKey = GlobalKey<FormState>();
    final changes = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit patient'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in fields.entries)
                    TextFormField(
                      controller: controllers[entry.key],
                      decoration: InputDecoration(labelText: entry.value),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return 'Required';
                        if (entry.key == 'national_id' &&
                            !RegExp(r'^\d{5}-?\d{7}-?\d$').hasMatch(text)) {
                          return 'Enter a valid CNIC/B-Form number';
                        }
                        if (entry.key == 'phone' &&
                            !RegExp(r'^[0-9+()\-\s]{7,20}$').hasMatch(text)) {
                          return 'Enter a valid phone number';
                        }
                        if (entry.key == 'gender' &&
                            ![
                              'male',
                              'female',
                              'other',
                            ].contains(text.toLowerCase())) {
                          return 'Use male, female, or other';
                        }
                        return null;
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;
              Navigator.pop(context, {
                for (final entry in controllers.entries)
                  entry.key:
                      entry.key == 'gender' || entry.key == 'guardian_relation'
                      ? entry.value.text.trim().toLowerCase()
                      : entry.value.text.trim(),
              });
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (changes == null || !mounted) return;
    final result = await _repository.updateRecord(
      'patients',
      patient['id'] as String,
      changes,
    );
    if (!mounted) return;
    _showPatientResult(result);
    if (result is AppSuccess<void>) _search();
  }

  Future<void> _deletePatient(Map<String, dynamic> patient) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete patient?'),
        content: const Text(
          'Patients with linked visits or records cannot be deleted.',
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
    if (confirmed != true || !mounted) return;
    final result = await _repository.deleteRecord(
      'patients',
      patient['id'] as String,
    );
    if (!mounted) return;
    _showPatientResult(result);
    if (result is AppSuccess<void>) {
      setState(() {
        _matches = const [];
        _visits = const [];
      });
    }
  }

  void _showPatientResult(AppResult<void> result) {
    final message = switch (result) {
      AppSuccess<void>() => 'Patient record saved.',
      AppFailure<void>(:final message) => message,
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
