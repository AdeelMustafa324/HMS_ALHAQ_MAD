// Reusable database-backed CRUD table for Admin configuration and reports.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_result.dart';
import '../core/constants/app_spacing.dart';
import '../core/widgets/admin_widgets.dart';
import '../controllers/admin_records_controller.dart';
import '../models/admin_record_definition.dart';
import 'ward_setup_form.dart';

class AdminRecordsPage extends StatefulWidget {
  const AdminRecordsPage({super.key, required this.controller});

  final AdminRecordsController controller;

  @override
  State<AdminRecordsPage> createState() => _AdminRecordsPageState();
}

class _AdminRecordsPageState extends State<AdminRecordsPage> {
  final _searchController = TextEditingController();
  String _query = '';
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    widget.controller.load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      if (controller.isLoading) return const LoadingView();
      if (controller.errorMessage != null) {
        return ErrorView(
          message: controller.errorMessage!,
          onRetry: controller.load,
        );
      }

      final visibleRecords = controller.records.where(_matchesQuery).toList();
      final definition = controller.definition;
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          PageHeaderCard(
            title: definition.title,
            description: definition.description,
            actionLabel: definition.writable ? 'Add record' : 'Refresh',
            onAction: definition.writable
                ? () => _editRecord(context)
                : controller.load,
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _searchController,
            decoration: InputDecoration(
              labelText: 'Search ${definition.title.toLowerCase()}',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                        _searchDebounce?.cancel();
                        controller.load(searchQuery: '');
                      },
                      icon: const Icon(Icons.clear),
                    ),
            ),
            onChanged: (value) {
              final query = value.trim();
              setState(() => _query = query);
              _searchDebounce?.cancel();
              _searchDebounce = Timer(
                const Duration(milliseconds: 250),
                () => controller.load(searchQuery: query),
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: AppDataTable(
                  columns: [
                    ...definition.columns.values,
                    if (definition.writable) 'Actions',
                  ],
                  rows: visibleRecords
                      .map(
                        (record) => DataRow(
                          cells: [
                            ...definition.columns.keys.map(
                              (key) => DataCell(Text(_display(record[key]))),
                            ),
                            if (definition.writable)
                              DataCell(
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: 'Edit record',
                                      onPressed: () =>
                                          _editRecord(context, record: record),
                                      icon: const Icon(Icons.edit_outlined),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete record',
                                      onPressed: () =>
                                          _confirmDelete(context, record),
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
              ),
            ),
          ),
        ],
      );
    },
  );

  bool _matchesQuery(Map<String, dynamic> record) =>
      _query.isEmpty ||
      record.values.any(
        (value) => _display(value).toLowerCase().contains(_query.toLowerCase()),
      );

  String _display(Object? value) {
    if (value == null || value.toString().isEmpty) return '—';
    if (value is Map) return value['name']?.toString() ?? '—';
    if (value is List) return value.map(_display).join(', ');
    return value.toString().replaceAll('_', ' ');
  }

  Future<void> _editRecord(
    BuildContext context, {
    Map<String, dynamic>? record,
  }) async {
    final isWardSetup =
        record == null && widget.controller.definition.table == 'wards';
    if (isWardSetup) {
      final values = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => const WardSetupForm(),
      );
      if (values == null || !mounted) return;
      _showResult(await widget.controller.createWardWithCapacity(values));
      return;
    }

    final referenceOptions = <String, List<Map<String, dynamic>>>{};
    for (final field in widget.controller.definition.fields) {
      final source = field.referenceTable;
      if (source == null) continue;
      final result = await widget.controller.loadReferenceOptions(
        source,
        selectedId: record?[field.name] as String?,
      );
      if (!context.mounted) return;
      switch (result) {
        case AppSuccess<List<Map<String, dynamic>>>(:final data):
          referenceOptions[source] = data;
        case AppFailure<List<Map<String, dynamic>>>(:final message):
          _showResult(AppFailure<void>(message));
          return;
      }
    }
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _AdminRecordForm(
        definition: widget.controller.definition,
        referenceOptions: referenceOptions,
        initialRecord: record,
      ),
    );
    if (values == null || !mounted) return;
    final result = record == null
        ? await widget.controller.create(values)
        : await widget.controller.update(record['id'] as String, values);
    if (!mounted) return;
    _showResult(result);
  }

  Future<void> _confirmDelete(
    BuildContext context,
    Map<String, dynamic> record,
  ) async {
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
    final result = await widget.controller.delete(record['id'] as String);
    if (!mounted) return;
    _showResult(result);
  }

  void _showResult(AppResult<void> result) {
    final message = switch (result) {
      AppSuccess<void>() => 'Record saved.',
      AppFailure<void>(:final message) => message,
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _AdminRecordForm extends StatefulWidget {
  const _AdminRecordForm({
    required this.definition,
    required this.referenceOptions,
    this.initialRecord,
  });

  final AdminRecordDefinition definition;
  final Map<String, List<Map<String, dynamic>>> referenceOptions;
  final Map<String, dynamic>? initialRecord;

  @override
  State<_AdminRecordForm> createState() => _AdminRecordFormState();
}

class _AdminRecordFormState extends State<_AdminRecordForm> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers = {};
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    for (final field in widget.definition.fields) {
      final initial =
          widget.initialRecord?[field.name]?.toString() ??
          field.initialValue ??
          '';
      _controllers[field.name] = TextEditingController(text: initial);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.initialRecord == null
          ? 'Add ${widget.definition.title.toLowerCase()} record'
          : 'Edit ${widget.definition.title.toLowerCase()} record',
    ),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: widget.definition.fields.map(_buildField).toList(),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _isSaving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _isSaving ? null : _save,
        child: _isSaving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Save'),
      ),
    ],
  );

  Widget _buildField(AdminRecordField field) {
    final controller = _controllers[field.name]!;
    if (field.referenceTable case final source?) {
      final options = widget.referenceOptions[source] ?? const [];
      final current = options.any((row) => row['id'] == controller.text)
          ? controller.text
          : null;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          initialValue: current,
          isExpanded: true,
          decoration: InputDecoration(labelText: field.label),
          items: [
            if (!field.required)
              const DropdownMenuItem(value: '', child: Text('None')),
            for (final row in options)
              DropdownMenuItem(
                value: row['id'] as String,
                child: Text(row[field.referenceLabelColumn]?.toString() ?? ''),
              ),
          ],
          onChanged: (value) {
            if (value != null) controller.text = value;
          },
          validator: (value) =>
              field.required && (value == null || value.isEmpty)
              ? 'Required'
              : null,
        ),
      );
    }
    if (field.options.isNotEmpty) {
      final current = field.options.contains(controller.text)
          ? controller.text
          : null;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          initialValue: current,
          decoration: InputDecoration(labelText: field.label),
          items: field.options
              .map(
                (option) =>
                    DropdownMenuItem(value: option, child: Text(option)),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) controller.text = value;
          },
          validator: (value) =>
              field.required && (value == null || value.isEmpty)
              ? 'Required'
              : null,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: field.numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(labelText: field.label),
        validator: (value) {
          final text = value?.trim() ?? '';
          if (field.required && text.isEmpty) return 'Required';
          if (field.numeric &&
              text.isNotEmpty &&
              num.tryParse(text)?.isFinite != true) {
            return 'Enter a valid number';
          }
          return null;
        },
      ),
    );
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final values = <String, dynamic>{};
    for (final field in widget.definition.fields) {
      final text = _controllers[field.name]!.text.trim();
      if (text.isEmpty && !field.required) {
        values[field.name] = null;
      } else if (field.numeric) {
        values[field.name] = num.parse(text);
      } else if (field.name == 'clinical_verification_required') {
        values[field.name] = text == 'true';
      } else {
        values[field.name] = text;
      }
    }
    setState(() => _isSaving = true);
    Navigator.pop(context, values);
  }
}
