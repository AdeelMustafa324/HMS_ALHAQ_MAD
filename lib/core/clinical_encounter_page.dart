// Inpatient encounter charting and prescriber review for clinical staff.
import 'package:flutter/material.dart';

import 'app_result.dart';
import 'auth/staff_profile.dart';
import 'repositories/clinical_workflow_repository.dart';

class ClinicalEncounterPage extends StatefulWidget {
  const ClinicalEncounterPage({
    super.key,
    required this.encounter,
    required this.workspaceRole,
    required this.gateway,
  });

  final Map<String, dynamic> encounter;
  final UserRole workspaceRole;
  final ClinicalWorkflowGateway gateway;

  @override
  State<ClinicalEncounterPage> createState() => _ClinicalEncounterPageState();
}

class _ClinicalEncounterPageState extends State<ClinicalEncounterPage> {
  late Future<AppResult<Map<String, dynamic>>> _workflow;
  bool _saving = false;

  String get _encounterId => widget.encounter['encounter_id'] as String;

  bool get _isNursingRole =>
      widget.workspaceRole == UserRole.nurse ||
      widget.workspaceRole == UserRole.headNurse;

  bool get _isHeadNurse => widget.workspaceRole == UserRole.headNurse;

  bool get _canReview =>
      widget.workspaceRole == UserRole.medicalOfficer ||
      widget.workspaceRole == UserRole.consultant;

  @override
  void initState() {
    super.initState();
    _workflow = widget.gateway.loadEncounter(_encounterId);
  }

  void _reload() => setState(() {
    _workflow = widget.gateway.loadEncounter(_encounterId);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.encounter['patient_name'] as String? ?? 'Inpatient'),
      actions: [
        IconButton(
          tooltip: 'Refresh patient chart',
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<AppResult<Map<String, dynamic>>>(
      future: _workflow,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final result = snapshot.data;
        if (result == null) {
          return _state('Unable to load this inpatient chart.', _reload);
        }
        return switch (result) {
          AppFailure<Map<String, dynamic>>(:final message) => _state(
            message,
            _reload,
          ),
          AppSuccess<Map<String, dynamic>>(:final data) => _chart(data),
        };
      },
    ),
  );

  Widget _chart(Map<String, dynamic> data) {
    final patient = _map(data['patient']);
    final location = _map(data['location']);
    final vitals = _rows(data['vitals']);
    final notes = _rows(data['notes']);
    final fluids = _rows(data['fluids']);
    final medications = _rows(data['medications']);
    final requests = _rows(data['requests']);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 24,
              runSpacing: 12,
              children: [
                _info('Patient', patient['full_name']),
                _info('MR number', patient['medical_record_number']),
                _info('Gender', patient['gender']),
                _info('Ward', location['ward']),
                _info(
                  'Room / bed',
                  '${location['room'] ?? '-'} / ${location['bed'] ?? '-'}',
                ),
                _info('Admitted', location['admitted_at']),
                _info(
                  'Chief complaint',
                  _map(data['encounter'])['chief_complaint'],
                ),
              ],
            ),
          ),
        ),
        if (_isNursingRole ||
            widget.workspaceRole == UserRole.medicalOfficer) ...[
          _sectionHeader('Nursing chart', [
            if (_isNursingRole)
              OutlinedButton.icon(
                onPressed: _saving ? null : _addVitals,
                icon: const Icon(Icons.monitor_heart_outlined),
                label: const Text('Record vitals'),
              ),
            if (_isNursingRole)
              OutlinedButton.icon(
                onPressed: _saving ? null : _addNote,
                icon: const Icon(Icons.note_add_outlined),
                label: const Text('Add note'),
              ),
          ]),
          _recordList(
            'Vitals',
            vitals,
            (row) =>
                '${_value(row['recorded_at'])} · '
                'BP ${_value(row['blood_pressure'])} · '
                'Pulse ${_value(row['pulse_rate'])} · '
                'Temp ${_value(row['temperature'])} · '
                'Weight ${_value(row['weight_kg'])} kg',
          ),
          _recordList(
            'Nursing notes',
            notes,
            (row) =>
                '${_value(row['recorded_at'])} · '
                '${_value(row['recorded_by'])}\n${_value(row['note'])}',
          ),
        ],
        _sectionHeader('Fluid input / output', [
          if (_isNursingRole) ...[
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _addFluid('input'),
              icon: const Icon(Icons.login),
              label: const Text('Record input'),
            ),
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _addFluid('output'),
              icon: const Icon(Icons.logout),
              label: const Text('Record output'),
            ),
          ],
        ]),
        _recordList(
          'Fluid chart',
          fluids,
          (row) =>
              '${_value(row['recorded_at'])} · '
              '${_value(row['flow_type']).toUpperCase()} · '
              '${_value(row['fluid_name'])} · ${_value(row['volume_ml'])} mL'
              '${_optionalNotes(row['notes'])}',
        ),
        _sectionHeader('Prescribed medications', const []),
        if (medications.isEmpty)
          const Card(
            child: ListTile(title: Text('No active prescribed medications.')),
          )
        else
          for (final medication in medications) _medicationCard(medication),
        _sectionHeader('Clinical requests', [
          if (_isHeadNurse) ...[
            OutlinedButton.icon(
              onPressed: _saving ? null : _requestMedicationChange,
              icon: const Icon(Icons.medication_outlined),
              label: const Text('Request medication change'),
            ),
            OutlinedButton.icon(
              onPressed: _saving ? null : _requestLabTest,
              icon: const Icon(Icons.biotech_outlined),
              label: const Text('Request lab test'),
            ),
          ],
        ]),
        if (requests.isEmpty)
          const Card(child: ListTile(title: Text('No clinical requests yet.')))
        else
          for (final request in requests) _requestCard(request),
      ],
    );
  }

  Widget _sectionHeader(String title, List<Widget> actions) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        ...actions,
      ],
    ),
  );

  Widget _recordList(
    String title,
    List<Map<String, dynamic>> records,
    String Function(Map<String, dynamic>) label,
  ) {
    if (records.isEmpty) {
      return Card(child: ListTile(title: Text('No $title recorded yet.')));
    }
    return Card(
      child: Column(
        children: records
            .map(
              (row) => ListTile(
                title: Text(label(row)),
                isThreeLine: true,
                dense: true,
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _medicationCard(Map<String, dynamic> medication) {
    final administrations = _rows(medication['administrations']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_value(medication['medicine_name'])} · '
              '${_value(medication['strength_dose'])}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${_value(medication['frequency'])} · '
              '${_value(medication['route'])} · '
              '${_value(medication['duration'])}',
            ),
            if ((medication['instructions'] as String? ?? '').isNotEmpty)
              Text('Instructions: ${medication['instructions']}'),
            if (administrations.isNotEmpty)
              for (final entry in administrations.take(3))
                Text(
                  '${_value(entry['recorded_at'])} · '
                  '${_value(entry['administration_status'])} · '
                  '${_value(entry['recorded_by'])}'
                  '${_optionalNotes(entry['notes'])}',
                ),
            if (_isNursingRole)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _saving
                      ? null
                      : () => _recordAdministration(medication),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Record administration'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _requestCard(Map<String, dynamic> request) {
    final requestData = _map(request['request_data']);
    final status = request['status'] as String? ?? 'pending';
    final requestText = request['request_type'] == 'medication_change'
        ? 'Medication change: ${_value(requestData['medicine_name'])} '
              '${_value(requestData['strength_dose'])}, '
              '${_value(requestData['frequency'])}, '
              '${_value(requestData['route'])}, '
              '${_value(requestData['duration'])}'
        : 'Lab test request';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(requestText, style: Theme.of(context).textTheme.titleMedium),
            Text('Reason: ${_value(request['reason'])}'),
            Text('Requested by: ${_value(request['requested_by'])}'),
            Text('Status: $status'),
            if ((request['decision_notes'] as String? ?? '').isNotEmpty)
              Text('Review note: ${request['decision_notes']}'),
            if (_canReview && status == 'pending')
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _reviewRequest(request, approve: false),
                    child: const Text('Reject'),
                  ),
                  FilledButton(
                    onPressed: _saving
                        ? null
                        : () => _reviewRequest(request, approve: true),
                    child: const Text('Approve and order'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _addVitals() async {
    final values = await _showForm(
      title: 'Record vitals',
      fields: const [
        _FieldSpec('blood_pressure', 'Blood pressure'),
        _FieldSpec('pulse_rate', 'Pulse rate', numeric: true),
        _FieldSpec('temperature', 'Temperature', numeric: true),
        _FieldSpec('weight_kg', 'Weight (kg)', numeric: true),
      ],
    );
    if (values == null) return;
    if ([
      values['blood_pressure'],
      values['pulse_rate'],
      values['temperature'],
      values['weight_kg'],
    ].every((value) => value == null || value.trim().isEmpty)) {
      _message('Enter at least one vital measurement.');
      return;
    }
    await _run(
      () => widget.gateway.recordVitals(
        encounterId: _encounterId,
        values: {
          'blood_pressure': values['blood_pressure'],
          'pulse_rate': _number(values['pulse_rate']),
          'temperature': _number(values['temperature']),
          'weight_kg': _number(values['weight_kg']),
        },
      ),
    );
  }

  Future<void> _addNote() async {
    final values = await _showForm(
      title: 'Add nursing note',
      fields: const [
        _FieldSpec(
          'note',
          'Observation / nursing note',
          required: true,
          lines: 4,
        ),
      ],
    );
    if (values == null) return;
    await _run(
      () => widget.gateway.recordNote(
        encounterId: _encounterId,
        note: values['note']!,
      ),
    );
  }

  Future<void> _addFluid(String flowType) async {
    final values = await _showForm(
      title: flowType == 'input' ? 'Record fluid input' : 'Record fluid output',
      fields: const [
        _FieldSpec('fluid_name', 'Fluid / output name', required: true),
        _FieldSpec('volume_ml', 'Volume (mL)', required: true, numeric: true),
        _FieldSpec('notes', 'Notes', lines: 2),
      ],
    );
    if (values == null) return;
    final volume = double.tryParse(values['volume_ml'] ?? '');
    if (volume == null) return;
    await _run(
      () => widget.gateway.recordFluid(
        encounterId: _encounterId,
        flowType: flowType,
        fluidName: values['fluid_name']!,
        volumeMl: volume,
        notes: values['notes'] ?? '',
      ),
    );
  }

  Future<void> _recordAdministration(Map<String, dynamic> medication) async {
    final values = await _showForm(
      title: 'Record medication administration',
      fields: const [
        _FieldSpec(
          'status',
          'Outcome',
          required: true,
          options: [
            _FieldOption('administered', 'Administered'),
            _FieldOption('refused', 'Patient refused'),
            _FieldOption('held', 'Held'),
            _FieldOption('unavailable', 'Unavailable'),
          ],
        ),
        _FieldSpec('dose_given', 'Dose given (if administered)'),
        _FieldSpec(
          'notes',
          'Reason / note (required unless administered)',
          lines: 2,
        ),
      ],
    );
    if (values == null) return;
    final status = values['status']!;
    if (status == 'administered' &&
        (values['dose_given']?.trim().isEmpty ?? true)) {
      _message('Enter the dose that was administered.');
      return;
    }
    if (status != 'administered' && (values['notes']?.trim().isEmpty ?? true)) {
      _message('Add a reason when the prescribed dose is not administered.');
      return;
    }
    await _run(
      () => widget.gateway.recordMedicationAdministration(
        encounterId: _encounterId,
        prescriptionItemId: medication['id'] as String,
        status: status,
        doseGiven: values['dose_given'] ?? '',
        notes: values['notes'] ?? '',
      ),
    );
  }

  Future<void> _requestMedicationChange() async {
    final loaded = await _workflow;
    if (!mounted) return;
    if (loaded case AppFailure<Map<String, dynamic>>(:final message)) {
      _message(message);
      return;
    }
    final medications = _rows(
      (loaded as AppSuccess<Map<String, dynamic>>).data['medications'],
    );
    if (medications.isEmpty) {
      _message(
        'There is no active prescribed medication to request a change for.',
      );
      return;
    }
    final values = await _showForm(
      title: 'Request medication change',
      fields: [
        _FieldSpec(
          'prescription_item_id',
          'Current medication',
          required: true,
          options: medications
              .map(
                (item) => _FieldOption(
                  item['id'] as String,
                  '${item['medicine_name']} · ${item['strength_dose']}',
                ),
              )
              .toList(),
        ),
        const _FieldSpec('medicine_name', 'Proposed medicine', required: true),
        const _FieldSpec('strength_dose', 'Strength / dose', required: true),
        const _FieldSpec('frequency', 'Frequency', required: true),
        const _FieldSpec('route', 'Route', required: true),
        const _FieldSpec('duration', 'Duration', required: true),
        const _FieldSpec('instructions', 'Instructions'),
        const _FieldSpec(
          'reason',
          'Reason for request',
          required: true,
          lines: 3,
        ),
      ],
    );
    if (values == null) return;
    await _run(
      () => widget.gateway.createRequest(
        encounterId: _encounterId,
        requestType: 'medication_change',
        prescriptionItemId: values['prescription_item_id'],
        requestData: {
          'medicine_name': values['medicine_name'],
          'strength_dose': values['strength_dose'],
          'frequency': values['frequency'],
          'route': values['route'],
          'duration': values['duration'],
          'instructions': values['instructions'],
        },
        reason: values['reason']!,
      ),
    );
  }

  Future<void> _requestLabTest() async {
    final result = await widget.gateway.listLabTests();
    if (!mounted) return;
    if (result case AppFailure<List<Map<String, dynamic>>>(:final message)) {
      _message(message);
      return;
    }
    final tests = (result as AppSuccess<List<Map<String, dynamic>>>).data;
    if (tests.isEmpty) {
      _message('No active laboratory tests are available.');
      return;
    }
    final values = await _showForm(
      title: 'Request lab test',
      fields: [
        _FieldSpec(
          'lab_test_id',
          'Laboratory test',
          required: true,
          options: tests
              .map(
                (test) =>
                    _FieldOption(test['id'] as String, test['name'] as String),
              )
              .toList(),
        ),
        const _FieldSpec(
          'reason',
          'Reason for request',
          required: true,
          lines: 3,
        ),
      ],
    );
    if (values == null) return;
    await _run(
      () => widget.gateway.createRequest(
        encounterId: _encounterId,
        requestType: 'lab_test',
        labTestId: values['lab_test_id'],
        requestData: const {},
        reason: values['reason']!,
      ),
    );
  }

  Future<void> _reviewRequest(
    Map<String, dynamic> request, {
    required bool approve,
  }) async {
    final values = await _showForm(
      title: approve ? 'Approve clinical request' : 'Reject clinical request',
      fields: [
        _FieldSpec(
          'notes',
          approve ? 'Decision note (optional)' : 'Reason for rejection',
          required: !approve,
          lines: 3,
        ),
      ],
    );
    if (values == null) return;
    await _run(
      () => widget.gateway.reviewRequest(
        requestId: request['id'] as String,
        approve: approve,
        notes: values['notes'] ?? '',
      ),
    );
  }

  Future<Map<String, String>?> _showForm({
    required String title,
    required List<_FieldSpec> fields,
  }) => showDialog<Map<String, String>>(
    context: context,
    builder: (context) => _ClinicalFormDialog(title: title, fields: fields),
  );

  Future<void> _run(Future<AppResult<void>> Function() action) async {
    setState(() => _saving = true);
    final result = await action();
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case AppSuccess<void>():
        _message('Saved.');
        _reload();
      case AppFailure<void>(:final message):
        _message(message);
    }
  }

  Widget _state(String message, VoidCallback retry) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: retry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );

  Widget _info(String label, Object? value) => SizedBox(
    width: 180,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        Text(_value(value)),
      ],
    ),
  );

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _optionalNotes(Object? value) =>
      (value as String? ?? '').isEmpty ? '' : ' · $value';

  String _value(Object? value) =>
      value == null || value.toString().isEmpty ? '—' : value.toString();

  Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  List<Map<String, dynamic>> _rows(Object? value) => value is List
      ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : const [];

  double? _number(String? value) =>
      value == null || value.trim().isEmpty ? null : double.tryParse(value);
}

class ClinicalRequestReviewPanel extends StatefulWidget {
  const ClinicalRequestReviewPanel({
    super.key,
    required this.encounterId,
    required this.gateway,
  });

  final String encounterId;
  final ClinicalWorkflowGateway gateway;

  @override
  State<ClinicalRequestReviewPanel> createState() =>
      _ClinicalRequestReviewPanelState();
}

class _ClinicalRequestReviewPanelState
    extends State<ClinicalRequestReviewPanel> {
  late Future<AppResult<Map<String, dynamic>>> _workflow;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _workflow = widget.gateway.loadEncounter(widget.encounterId);

  @override
  void didUpdateWidget(covariant ClinicalRequestReviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounterId != widget.encounterId ||
        oldWidget.gateway != widget.gateway) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<AppResult<Map<String, dynamic>>>(
        future: _workflow,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snapshot.data;
          if (result == null) {
            return _error('Unable to load clinical requests.');
          }
          return switch (result) {
            AppFailure<Map<String, dynamic>>(:final message) => _error(message),
            AppSuccess<Map<String, dynamic>>(:final data) => _requests(
              _rows(data['requests']),
            ),
          };
        },
      );

  Widget _error(String message) => Column(
    children: [
      Text(message),
      TextButton(onPressed: () => setState(_load), child: const Text('Retry')),
    ],
  );

  Widget _requests(List<Map<String, dynamic>> requests) {
    if (requests.isEmpty) return const Text('No clinical requests.');
    return Column(
      children: [for (final request in requests) _requestCard(request)],
    );
  }

  Widget _requestCard(Map<String, dynamic> request) {
    final requestData = _map(request['request_data']);
    final medication = request['request_type'] == 'medication_change';
    final details = medication
        ? '${requestData['medicine_name'] ?? ''} · '
              '${requestData['strength_dose'] ?? ''} · '
              '${requestData['frequency'] ?? ''} · '
              '${requestData['route'] ?? ''} · '
              '${requestData['duration'] ?? ''}'
        : 'Lab test request';
    final status = request['status'] as String? ?? 'pending';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(details, style: Theme.of(context).textTheme.titleMedium),
            Text('Reason: ${request['reason'] ?? ''}'),
            Text('Requested by: ${request['requested_by'] ?? ''}'),
            Text('Status: $status'),
            if ((request['decision_notes'] as String? ?? '').isNotEmpty)
              Text('Review note: ${request['decision_notes']}'),
            if (status == 'pending')
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _review(request, approve: false),
                    child: const Text('Reject'),
                  ),
                  FilledButton(
                    onPressed: _saving
                        ? null
                        : () => _review(request, approve: true),
                    child: const Text('Approve and order'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _review(
    Map<String, dynamic> request, {
    required bool approve,
  }) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => _ClinicalFormDialog(
        title: approve ? 'Approve clinical request' : 'Reject clinical request',
        fields: [
          _FieldSpec(
            'notes',
            approve ? 'Decision note (optional)' : 'Reason for rejection',
            required: !approve,
            lines: 3,
          ),
        ],
      ),
    );
    if (values == null) return;
    setState(() => _saving = true);
    final result = await widget.gateway.reviewRequest(
      requestId: request['id'] as String,
      approve: approve,
      notes: values['notes'] ?? '',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _load();
    });
    final message = switch (result) {
      AppSuccess<void>() =>
        approve ? 'Request approved and order placed.' : 'Request rejected.',
      AppFailure<void>(:final message) => message,
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  List<Map<String, dynamic>> _rows(Object? value) => value is List
      ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : const [];
}

class _FieldOption {
  const _FieldOption(this.value, this.label);

  final String value;
  final String label;
}

class _FieldSpec {
  const _FieldSpec(
    this.name,
    this.label, {
    this.required = false,
    this.numeric = false,
    this.lines = 1,
    this.options = const [],
  });

  final String name;
  final String label;
  final bool required;
  final bool numeric;
  final int lines;
  final List<_FieldOption> options;
}

class _ClinicalFormDialog extends StatefulWidget {
  const _ClinicalFormDialog({required this.title, required this.fields});

  final String title;
  final List<_FieldSpec> fields;

  @override
  State<_ClinicalFormDialog> createState() => _ClinicalFormDialogState();
}

class _ClinicalFormDialogState extends State<_ClinicalFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, String> _values = {};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 480,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [for (final field in widget.fields) _field(field)],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
  );

  Widget _field(_FieldSpec field) {
    if (field.options.isNotEmpty) {
      return DropdownButtonFormField<String>(
        decoration: InputDecoration(labelText: field.label),
        items: field.options
            .map(
              (option) => DropdownMenuItem(
                value: option.value,
                child: Text(option.label, overflow: TextOverflow.ellipsis),
              ),
            )
            .toList(),
        validator: field.required
            ? (value) => value == null ? 'Required' : null
            : null,
        onSaved: (value) => _values[field.name] = value ?? '',
        onChanged: (_) {},
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        maxLines: field.lines,
        keyboardType: field.numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : null,
        decoration: InputDecoration(labelText: field.label),
        validator: (value) {
          final text = value?.trim() ?? '';
          if (field.required && text.isEmpty) return 'Required';
          if (field.numeric && text.isNotEmpty) {
            final number = double.tryParse(text);
            if (number == null || !number.isFinite) {
              return 'Enter a valid finite number';
            }
            if (number <= 0) return 'Enter a value greater than zero';
          }
          return null;
        },
        onSaved: (value) => _values[field.name] = value?.trim() ?? '',
      ),
    );
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    _formKey.currentState?.save();
    Navigator.pop(context, _values);
  }
}
