// Live receptionist table view for encounters, beds, bills, claims, and logs.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import '../core/app_result.dart';
import '../core/repositories/receptionist_repository.dart';

class ReceptionistLiveRecordsView extends StatefulWidget {
  const ReceptionistLiveRecordsView({super.key, required this.definition});

  final AdminRecordDefinition definition;

  @override
  State<ReceptionistLiveRecordsView> createState() =>
      _ReceptionistLiveRecordsViewState();
}

class _ReceptionistLiveRecordsViewState
    extends State<ReceptionistLiveRecordsView> {
  final ReceptionistRepository _repository = const ReceptionistRepository();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _records = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  int _bedRetryIndex = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.definition.table == 'beds') {
      setState(() {
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await _repository.listRows(
      widget.definition.table,
      {
        ...widget.definition.columns.keys,
        ...widget.definition.fields.map((f) => f.name),
      }.join(', '),
      orderBy: widget.definition.orderBy,
      ascending: widget.definition.table == 'beds',
    );
    if (!mounted) return;
    switch (result) {
      case AppSuccess<List<Map<String, dynamic>>>(:final data):
        setState(() {
          _records = data;
          _loading = false;
        });
      case AppFailure<List<Map<String, dynamic>>>(:final message):
        setState(() {
          _error = message;
          _loading = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (widget.definition.table == 'beds') {
      return _buildBedAvailability();
    }
    final rows = _records
        .where(
          (row) => row.values.any(
            (value) =>
                value.toString().toLowerCase().contains(_query.toLowerCase()),
          ),
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.definition.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
            if (widget.definition.writable)
              FilledButton.icon(
                onPressed: () => _editRecord(),
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
          ],
        ),
        TextField(
          controller: _search,
          decoration: InputDecoration(
            labelText: 'Search ${widget.definition.title.toLowerCase()}',
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: (value) => setState(() => _query = value.trim()),
        ),
        const SizedBox(height: 16),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No records yet')),
          )
        else if (MediaQuery.sizeOf(context).width < 650)
          for (final row in rows)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final field in widget.definition.columns.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '${field.value}: ${_format(row[field.key])}',
                        ),
                      ),
                    if (widget.definition.writable)
                      TextButton.icon(
                        onPressed: () => _editRecord(record: row),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit record'),
                      ),
                  ],
                ),
              ),
            )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                ...widget.definition.columns.values.map(
                  (title) => DataColumn(label: Text(title)),
                ),
                if (widget.definition.writable)
                  const DataColumn(label: Text('Actions')),
              ],
              rows: rows
                  .map(
                    (row) => DataRow(
                      cells: [
                        ...widget.definition.columns.keys.map(
                          (key) => DataCell(Text(_format(row[key]))),
                        ),
                        if (widget.definition.writable)
                          DataCell(
                            Row(
                              children: [
                                IconButton(
                                  onPressed: () => _editRecord(record: row),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  )
                  .toList(),
            ),
          ),
      ],
    );
  }

  Widget _buildBedAvailability() => StreamBuilder<List<Map<String, dynamic>>>(
    key: ValueKey(_bedRetryIndex),
    stream: _repository.watchBedAvailability(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Unable to load current bed availability.'),
              TextButton(
                onPressed: () => setState(() => _bedRetryIndex++),
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final beds = snapshot.data ?? const <Map<String, dynamic>>[];
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.definition.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _bedRetryIndex++),
                icon: const Icon(Icons.refresh),
              ),
              if (widget.definition.writable)
                FilledButton.icon(
                  onPressed: () => _editRecord(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (beds.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No records yet')),
            ),
          ...beds.map(
            (bed) => Card(
              child: ListTile(
                leading: const Icon(Icons.bed),
                title: Text('Bed ${bed['bed_number'] ?? ''}'),
                subtitle: Text('Rs. ${bed['daily_rate'] ?? 0} / day'),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    Chip(label: Text(_format(bed['status']))),
                    if (widget.definition.writable)
                      IconButton(
                        onPressed: () => _deleteRecord(bed),
                        icon: const Icon(Icons.delete_outline),
                      ),
                  ],
                ),
                onTap: widget.definition.writable
                    ? () => _editRecord(record: bed)
                    : null,
                isThreeLine: false,
              ),
            ),
          ),
        ],
      );
    },
  );

  String _format(Object? value) {
    if (value == null) return '—';
    if (value is List) {
      final items = value.whereType<Map>().toList();
      if (items.isEmpty) return '—';
      return items
          .map(
            (item) =>
                '${item['description'] ?? 'Charge'} · '
                'Rs. ${item['line_total'] ?? 0}',
          )
          .join('\n');
    }
    return value.toString().replaceAll('_', ' ');
  }

  Future<void> _editRecord({Map<String, dynamic>? record}) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) =>
          _ReceptionRecordForm(definition: widget.definition, record: record),
    );
    if (result == null || !mounted) return;
    final operation = record == null
        ? _repository.createRecord(widget.definition.table, result)
        : _repository.updateRecord(
            widget.definition.table,
            record['id'] as String,
            result,
          );
    final saved = await operation;
    if (!mounted) return;
    _showResult(saved);
  }

  Future<void> _deleteRecord(Map<String, dynamic> record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete record?'),
        content: const Text('This action cannot be undone.'),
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
    _showResult(
      await _repository.deleteRecord(
        widget.definition.table,
        record['id'] as String,
      ),
    );
  }

  void _showResult(AppResult<void> result) {
    final message = switch (result) {
      AppSuccess<void>() => 'Record saved.',
      AppFailure<void>(:final message) => message,
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    if (result is AppSuccess<void>) _load();
  }
}

class _ReceptionRecordForm extends StatefulWidget {
  const _ReceptionRecordForm({required this.definition, this.record});

  final AdminRecordDefinition definition;
  final Map<String, dynamic>? record;

  @override
  State<_ReceptionRecordForm> createState() => _ReceptionRecordFormState();
}

class _ReceptionRecordFormState extends State<_ReceptionRecordForm> {
  final _key = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers = {};
  final ReceptionistRepository _repository = const ReceptionistRepository();
  final Map<String, List<Map<String, dynamic>>> _relatedRows = {};
  final Map<String, String> _relatedErrors = {};
  final Set<String> _loadingRelated = {};

  @override
  void initState() {
    super.initState();
    for (final field in widget.definition.fields) {
      _controllers[field.name] = TextEditingController(
        text:
            widget.record?[field.name]?.toString() ?? field.initialValue ?? '',
      );
      if (_relatedLookup(field.name) != null) {
        _loadRelated(field.name);
      }
    }
  }

  ({String table, String columns, String orderBy})? _relatedLookup(
    String field,
  ) => switch (field) {
    'patient_id' => (
      table: 'patients',
      columns: 'medical_record_number, full_name',
      orderBy: 'full_name',
    ),
    'encounter_id' => (
      table: 'encounters',
      columns: 'token_number, patient_id, status',
      orderBy: 'started_at',
    ),
    'doctor_id' => (
      table: 'doctors',
      columns: 'full_name, specialization, status',
      orderBy: 'full_name',
    ),
    'room_id' => (
      table: 'rooms',
      columns: 'room_number, room_type, status',
      orderBy: 'room_number',
    ),
    'bed_id' => (
      table: 'beds',
      columns: 'bed_number, daily_rate, room_id, status, rooms(room_number, wards(name))',
      orderBy: 'bed_number',
    ),
    'plan_id' => (
      table: 'insurance_plans',
      columns: 'name, plan_type, status',
      orderBy: 'name',
    ),
    'claim_id' => (
      table: 'insurance_claims',
      columns: 'claim_number, status',
      orderBy: 'created_at',
    ),
    _ => null,
  };

  Future<void> _loadRelated(String field) async {
    final lookup = _relatedLookup(field);
    if (lookup == null) return;
    setState(() {
      _loadingRelated.add(field);
      _relatedErrors.remove(field);
    });
    final result = await _repository.listRows(
      lookup.table,
      lookup.columns,
      orderBy: lookup.orderBy,
      ascending: true,
    );
    if (!mounted) return;
    setState(() {
      _loadingRelated.remove(field);
      switch (result) {
        case AppSuccess<List<Map<String, dynamic>>>(:final data):
          _relatedRows[field] = data;
        case AppFailure<List<Map<String, dynamic>>>(:final message):
          _relatedErrors[field] = message;
      }
    });
  }

  String _relatedLabel(
    String field,
    Map<String, dynamic> row,
  ) => switch (field) {
    'patient_id' =>
      '${row['full_name']} (${row['medical_record_number'] ?? 'No MR number'})',
    'encounter_id' => 'Token ${row['token_number'] ?? '—'} · ${row['status']}',
    'doctor_id' =>
      '${row['full_name']}${row['specialization'] == null ? '' : ' · ${row['specialization']}'}',
    'room_id' => '${row['room_number']} · ${row['room_type']}',
    'bed_id' =>
      'Bed ${row['bed_number']} · '
          '${(row['rooms'] as Map?)?['room_number'] ?? 'Ward bed'} · '
          '${((row['rooms'] as Map?)?['wards'] as Map?)?['name'] ?? 'Ward'} · '
          'Rs. ${row['daily_rate'] ?? 0}/day · ${row['status']}',
    'plan_id' => '${row['name']} · ${row['plan_type']}',
    'claim_id' => '${row['claim_number']} · ${row['status']}',
    _ => row['id'].toString(),
  };

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Add ${widget.definition.title.toLowerCase()} record'),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _key,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: widget.definition.fields.map((field) {
              final controller = _controllers[field.name]!;
              if (_relatedLookup(field.name) != null) {
                final error = _relatedErrors[field.name];
                if (error != null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${field.label}: $error'),
                      TextButton(
                        onPressed: () => _loadRelated(field.name),
                        child: const Text('Retry'),
                      ),
                    ],
                  );
                }
                final rows = _relatedRows[field.name] ?? const [];
                final options = [
                  if (!field.required)
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('None'),
                    ),
                  ...rows.map(
                    (row) => DropdownMenuItem<String>(
                      value: row['id'] as String,
                      child: Text(_relatedLabel(field.name, row)),
                    ),
                  ),
                ];
                return DropdownButtonFormField<String>(
                  initialValue: rows.any((row) => row['id'] == controller.text)
                      ? controller.text
                      : (field.required ? null : ''),
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: field.label,
                    hintText: _loadingRelated.contains(field.name)
                        ? 'Loading records...'
                        : rows.isEmpty
                        ? 'No linked records available'
                        : null,
                  ),
                  items: options,
                  onChanged: _loadingRelated.contains(field.name)
                      ? null
                      : (value) {
                          if (value != null) controller.text = value;
                        },
                  validator: (value) =>
                      field.required && (value == null || value.isEmpty)
                      ? 'Select a record'
                      : null,
                );
              }
              if (field.options.isNotEmpty) {
                final value = field.options.contains(controller.text)
                    ? controller.text
                    : null;
                return DropdownButtonFormField<String>(
                  initialValue: value,
                  decoration: InputDecoration(labelText: field.label),
                  items: field.options
                      .map(
                        (item) =>
                            DropdownMenuItem(value: item, child: Text(item)),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) controller.text = value;
                  },
                  validator: (value) =>
                      field.required && (value == null || value.isEmpty)
                      ? 'Required'
                      : null,
                );
              }
              return TextFormField(
                controller: controller,
                decoration: InputDecoration(labelText: field.label),
                keyboardType: field.numeric
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.text,
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (field.required && text.isEmpty) return 'Required';
                  if (field.name.endsWith('_id') &&
                      text.isNotEmpty &&
                      !RegExp(
                        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
                      ).hasMatch(text)) {
                    return 'Enter a valid UUID';
                  }
                  if (field.name == 'discharged_at' &&
                      _controllers['status']?.text == 'discharged' &&
                      text.isEmpty) {
                    return 'Required for a discharged admission';
                  }
                  if (field.name == 'discharged_at' &&
                      text.isNotEmpty &&
                      DateTime.tryParse(text) == null) {
                    return 'Enter a valid ISO date/time';
                  }
                  if (field.numeric &&
                      text.isNotEmpty &&
                      num.tryParse(text) == null) {
                    return 'Enter a number';
                  }
                  if (field.name == 'requested_amount' &&
                      text.isNotEmpty &&
                      (num.tryParse(text) ?? 0) <= 0) {
                    return 'Amount must be greater than zero';
                  }
                  return null;
                },
              );
            }).toList(),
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
          if (!(_key.currentState?.validate() ?? false)) return;
          final values = <String, dynamic>{};
          for (final field in widget.definition.fields) {
            final value = _controllers[field.name]!.text.trim();
            values[field.name] = value.isEmpty && !field.required
                ? null
                : field.numeric
                ? num.parse(value)
                : value;
          }
          Navigator.pop(context, values);
        },
        child: const Text('Save'),
      ),
    ],
  );
}
