import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_result.dart';
import '../core/auth/staff_profile.dart';
import '../core/repositories/draft_store.dart';
import '../core/supabase_config.dart';
import '../core/repositories/schema_repository.dart';
import 'catalog.dart';
import 'record_widgets.dart';
import 'workspace_controller.dart';
import 'workflow_validation.dart';
import 'setup_choices.dart';
import '../core/repositories/hospital_settings.dart';
export 'workflow_validation.dart';

class WorkflowForm extends StatefulWidget {
  const WorkflowForm({
    super.key,
    required this.action,
    required this.controller,
    required this.schema,
    this.record,
    this.preview = false,
    this.draftOwner,
    this.staffDepartment,
    this.role,
    this.draftStore = const SecureDraftStore(),
  });
  final WorkAction action;
  final WorkspaceController controller;
  final String schema;
  final HmsRecord? record;
  final bool preview;
  final String? draftOwner, staffDepartment;
  final UserRole? role;
  final DraftStore draftStore;
  @override
  State<WorkflowForm> createState() => _WorkflowFormState();
}

class _WorkflowFormState extends State<WorkflowForm> {
  final form = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  final values = <String, dynamic>{};
  final labels = <String, String>{};
  String? error;
  final rejectedEdits = <String, String>{};
  dynamic invoiceDue;
  Map? resultComponent;
  bool get requestingRecipient =>
      widget.action.command == 'save_note' &&
      const ['handover', 'consult_request'].contains(values['note_type']);

  HmsRecord? patientContext;
  int patientGeneration = 0;
  Future<AppResult<List<HmsRecord>>>? resultValues;
  bool saving = false, reviewReady = true;
  late String requestId = _uuid();
  DraftSession? draft;
  bool restoringDraft = false;
  bool get isDose => widget.action.command == 'record_scheduled_dose';
  HmsRecord? selectedResult;
  String? selectedDepartment;
  bool get membership => widget.action.command == 'set_nurse_ward';
  bool get consultation => widget.action.command == 'add_consultation_charge';
  bool get booking => widget.action.command == 'book_appointment';
  String? get serviceDepartment => consultation
      ? patientContext?.text('department_id')
      : values.containsKey('doctor_id')
      ? selectedDepartment
      : widget.staffDepartment;
  late String orderType = widget.record?.text('order_type') ?? '';
  bool get isOrderItem => const [
    'add_order_item',
    'edit_order_item',
  ].contains(widget.action.command);
  String get scopeKey => isOrderItem ? 'order_id' : 'encounter_id';
  bool get encounterDraft =>
      widget.schema == 'clinical' &&
      widget.record == null &&
      widget.action.fields.any((f) => f.key == scopeKey);
  bool get needsEncounter => encounterDraft && values[scopeKey] == null;
  bool get canRecover =>
      !widget.preview &&
      widget.draftOwner != null &&
      widget.schema == 'clinical' &&
      !isDose &&
      widget.action.fields.any((f) => f.kind == 'multiline');

  @override
  void initState() {
    super.initState();
    if (widget.record?.text('mr_number').isNotEmpty ?? false) {
      patientContext = widget.record;
    }
    final encounterId = widget.record?.text('encounter_id') ?? '';
    if (encounterId.isNotEmpty && !widget.preview) _loadPatient(encounterId);
    if ([
          'sign_order',
          'issue_invoice',
          'verify_result',
          'release_result',
          'review_result',
          'amend_result',
        ].contains(widget.action.command) &&
        widget.record != null &&
        !widget.preview) {
      reviewReady = false;
      resultValues = _loadReview();
    }
    for (final field in widget.action.fields) {
      final initial =
          isDose ||
              widget.action.command == 'save_test_component' ||
              (widget.action.command == 'reassign' &&
                  field.key == 'doctor_id') ||
              (widget.action.command == 'assign_nurse' &&
                  field.key == 'nurse_id') ||
              (widget.action.command == 'rename-staff' &&
                  field.key == 'username') ||
              (widget.action.command == 'transfer_bed' &&
                  field.key == 'bed_id') ||
              field.key == 'reason' ||
              field.key == 'definition_change_reason' ||
              (widget.action.command == 'allocate_payment' &&
                  field.key == 'amount')
          ? null
          : widget.record?.values[field.key] ??
                (field.key == 'bed_capacity' ? defaultCapacity : null);
      if (field.kind == 'roles') {
        values[field.key] = initial is List
            ? List<String>.from(initial)
            : <String>[];
      } else if (field.options.isNotEmpty) {
        values[field.key] = field.options.contains(initial)
            ? initial
            : (field.key == 'category' && initial != null
                  ? null
                  : (field.required && !isDose ? field.options.first : null));
      } else if (field.source != null) {
        values[field.key] = initial;
        labels[field.key] = initial == null
            ? ''
            : membership && widget.record != null
            ? widget.record!.text(
                field.key == 'ward_id' ? 'ward_name' : 'full_name',
              )
            : widget.controller.display(field.key, initial).toString();
      } else {
        controllers[field.key] = TextEditingController(
          text: field.kind == 'password'
              ? ''
              : initialFieldText(field, initial),
        );
      }
    }
    if (canRecover && !encounterDraft) _openDraft(widget.record?.id ?? 'new');
  }

  void _openDraft(String recordKey) {
    draft = DraftSession(
      widget.draftStore,
      draftKey(
        SupabaseConfig.url,
        widget.draftOwner!,
        widget.schema,
        widget.action.command,
        recordKey,
      ),
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    restoringDraft = true;
    _restoreDraft();
  }

  Future<void> _selectEncounter(HmsRecord selected) async {
    if (selected.id == values[scopeKey]) return;
    setState(() => restoringDraft = true);
    final previous = draft;
    await previous?.flush();
    if (!mounted) return;
    if (previous?.writeFailed == true) {
      setState(() => restoringDraft = false);
      return;
    }
    previous?.dispose();
    setState(() {
      draft = null;
      rejectedEdits.clear();
      requestId = _uuid();
      error = null;
      patientGeneration++;
      if (isOrderItem) {
        orderType = selected.text('order_type');
        patientContext = null;
        _loadPatient(selected.text('encounter_id'));
      } else {
        patientContext = selected;
      }
      for (final f in widget.action.fields) {
        controllers[f.key]?.clear();
        if (f.source != null) {
          values[f.key] = null;
          labels.remove(f.key);
        } else if (f.options.isNotEmpty) {
          values[f.key] = f.required ? f.options.first : null;
        }
      }
      values[scopeKey] = selected.id;
      labels[scopeKey] = selectionLabel(selected);
      restoringDraft = false;
      if (canRecover) {
        _openDraft(
          isOrderItem ? 'order:${selected.id}' : 'visit:${selected.id}',
        );
      }
    });
  }

  Future<void> _restoreDraft() async {
    final session = draft!;
    final saved = await session.restore();
    if (!mounted || session != draft) return;
    if (saved != null && saved['fields'] is Map) {
      final data = Map<String, dynamic>.from(saved['fields'] as Map);
      requestId = saved['request_id']?.toString() ?? requestId;
      for (final field in widget.action.fields) {
        if (field.key == scopeKey ||
            field.kind == 'password' ||
            !data.containsKey(field.key)) {
          continue;
        }
        if ((field.source != null &&
                data[field.key] != null &&
                data[field.key] is! String) ||
            (field.options.isNotEmpty &&
                !field.options.contains(data[field.key]))) {
          continue;
        }
        if (controllers.containsKey(field.key)) {
          controllers[field.key]!.text = data[field.key]?.toString() ?? '';
        } else {
          values[field.key] = data[field.key];
          final savedLabels = saved['labels'];
          labels[field.key] =
              (savedLabels is Map
                  ? savedLabels[field.key]?.toString()
                  : null) ??
              data[field.key]?.toString() ??
              '';
        }
      }
    }
    setState(() => restoringDraft = false);
  }

  void _draftChanged() {
    if (draft == null || restoringDraft || saving) return;
    final fields = <String, dynamic>{};
    for (final field in widget.action.fields) {
      if (field.kind == 'password') continue;
      fields[field.key] = controllers[field.key]?.text ?? values[field.key];
    }
    draft!.update({
      'request_id': requestId,
      'fields': fields,
      'labels': Map.of(labels),
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> _loadPatient(String id) async {
    final generation = ++patientGeneration;
    final response = await widget.controller.gateway.list(
      'patient',
      'encounter_board',
      filters: {'id': id},
    );
    if (mounted &&
        generation == patientGeneration &&
        response is AppSuccess<List<HmsRecord>> &&
        response.data.isNotEmpty) {
      setState(() => patientContext = response.data.first);
    }
  }

  Future<AppResult<List<HmsRecord>>> _loadReview() async {
    final gateway = widget.controller.gateway;
    final id = widget.record!.id;
    final result = await switch (widget.action.command) {
      'sign_order' => loadReviewRows(gateway, 'clinical', 'item_board', {
        'order_id': id,
      }),
      'issue_invoice' => loadReviewRows(gateway, 'finance', 'line_board', {
        'invoice_id': id,
      }),
      _ => loadResultValues(gateway, id),
    };
    if (result is AppSuccess<List<HmsRecord>>) {
      if (result.data.isEmpty) {
        return AppFailure(switch (widget.action.command) {
          'sign_order' => 'Add an item to this draft before signing.',
          'issue_invoice' => 'Add charges to this draft before issuing.',
          _ => 'No component values available for review.',
        });
      }
      if (widget.action.command == 'sign_order' &&
          result.data.any(
            (v) =>
                v.text('order_type') == 'medication' &&
                v.text('starts_at').isEmpty,
          )) {
        return const AppFailure(
          'Set a schedule for every medication in Order Items before signing.',
        );
      }
    }
    if (mounted) {
      setState(
        () => reviewReady =
            result is AppSuccess<List<HmsRecord>> && result.data.isNotEmpty,
      );
    }
    return result;
  }

  @override
  void dispose() {
    draft?.dispose();
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving && !restoringDraft && draft?.writeFailed != true,
    child: AlertDialog(
      title: Text(widget.action.label),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Form(
            key: form,
            onChanged: () {
              if (error != null) setState(() => error = null);
              _draftChanged();
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (restoringDraft) const LinearProgressIndicator(),
                if ([
                  'save_room',
                  'save_department',
                ].contains(widget.action.command))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      widget.action.command == 'save_room'
                          ? 'Bed capacity is saved in this browser.'
                          : 'Department type is saved in this browser.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                if (draft != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      draft!.status,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                if (patientContext != null) PatientBanner(patientContext!),
                if (widget.action.command == 'correct_medication_outcome' &&
                    widget.record != null)
                  Text(
                    "${widget.record!.text('medication_name')} / ${widget.record!.text('status')} / ${widget.record!.text('dose')}\nScheduled (Karachi): ${initialFieldText(const FormFieldSpec('scheduled_at', 'Scheduled', kind: 'datetime'), widget.record!.values['scheduled_at'])}",
                  ),
                if (isDose && widget.record != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      "${widget.record!.text('medication_name')} • ${widget.record!.text('route')}\n"
                      "Prescribed dose: ${widget.record!.text('dose')}\n"
                      "Scheduled (Karachi): ${initialFieldText(const FormFieldSpec('scheduled_at', 'Scheduled', kind: 'datetime'), widget.record!.values['scheduled_at'])}",
                    ),
                  ),
                if (needsEncounter)
                  Text(
                    isOrderItem
                        ? 'Choose a draft order to add an item.'
                        : 'Choose a visit to open its draft.',
                  ),
                if (widget.record != null &&
                    patientContext == null &&
                    widget.record!.label != widget.record!.id)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      widget.record!.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                if (const [
                      'sign_note',
                      'accept_handover',
                    ].contains(widget.action.command) &&
                    widget.record != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          humanLabel(widget.record!.text('note_type')),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(widget.record!.text('content')),
                        if (widget.record!.values['diagnosis_data'] is List)
                          for (final dx
                              in (widget.record!.values['diagnosis_data']
                                      as List)
                                  .whereType<Map>())
                            Text("${dx['kind']} / ${dx['text']}"),
                      ],
                    ),
                  ),
                if (resultValues != null)
                  FutureBuilder<AppResult<List<HmsRecord>>>(
                    future: resultValues,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: LinearProgressIndicator(),
                        );
                      }
                      final data = snapshot.data!;
                      if (data is AppFailure<List<HmsRecord>>) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                data.message,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                              TextButton(
                                onPressed: () => setState(() {
                                  resultValues = _loadReview();
                                }),
                                child: const Text('Retry values'),
                              ),
                            ],
                          ),
                        );
                      }
                      if (const [
                        'sign_order',
                        'issue_invoice',
                      ].contains(widget.action.command)) {
                        final invoice =
                            widget.action.command == 'issue_invoice';
                        final rows = (data as AppSuccess<List<HmsRecord>>).data;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              invoice
                                  ? widget.record!.text('invoice_number')
                                  : humanLabel(
                                      widget.record!.text('order_type'),
                                    ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            for (final row in rows)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (final key
                                          in invoice
                                              ? [
                                                  'description',
                                                  'quantity',
                                                  'unit_price',
                                                  'tax',
                                                  'discount',
                                                  'line_total',
                                                ]
                                              : [
                                                  'service_name',
                                                  'medication_name',
                                                  'dose',
                                                  'route',
                                                  'frequency',
                                                  'duration',
                                                  'quantity',
                                                  'instructions',
                                                  'scheduled_at',
                                                  'starts_at',
                                                  'ends_at',
                                                  'interval_minutes',
                                                ])
                                        if (row.text(key).isNotEmpty)
                                          Text(
                                            "${humanLabel(key)}   ${key.endsWith('_at') ? initialFieldText(FormFieldSpec(key, key, kind: 'datetime'), row.values[key]) : row.text(key)}",
                                          ),
                                    ],
                                  ),
                                ),
                              ),
                            if (invoice)
                              Text(
                                "Total PKR ${rows.fold<num>(0, (sum, row) => sum + (num.tryParse(row.text('line_total')) ?? 0)).toStringAsFixed(2)}",
                              ),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${widget.record!.text('mr_number')} /  ${widget.record!.text('test_name')} /  Version ${widget.record!.text('version_number')}',
                          ),
                          for (final value
                              in (data as AppSuccess<List<HmsRecord>>).data)
                            Card(
                              child: ListTile(
                                title: Text(
                                  '${value.text('component_name')}: ${value.text('value')} ${value.text('unit')}',
                                ),
                                subtitle: Text(
                                  '${value.text('reference_range').isEmpty ? 'No approved range' : value.text('reference_range')}${value.text('override_reason').isEmpty ? '' : '\nFlag override: ${value.text('override_reason')} (automatic: ${value.text('automatic_flag')})'}',
                                ),
                                trailing: Text(
                                  value.text('flag'),
                                  style: TextStyle(
                                    color:
                                        value
                                            .text('flag')
                                            .startsWith('critical')
                                        ? Colors.red
                                        : Colors.black,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                if (widget.action.confirm)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Review this record before confirming. This changes its workflow state.',
                    ),
                  ),
                if (widget.preview)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Preview only. Connect the new database to save.',
                    ),
                  ),
                for (final field in widget.action.fields)
                  if ((!needsEncounter || field.key == scopeKey) &&
                      _visible(field.key) &&
                      (!isDose ||
                          field.key != 'dose' ||
                          values['status'] == 'given') &&
                      (field.key != 'definition_change_reason' ||
                          values['use_current_definition'] == 'yes'))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: KeyedSubtree(
                        key: ValueKey(
                          '${field.key}:$restoringDraft:${values[scopeKey]}:${values['result_id']}:${values['type']}',
                        ),
                        child: AbsorbPointer(
                          absorbing: restoringDraft,
                          child: _field(field),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (error != null)
          SizedBox(
            width: 500,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (draft != null)
          TextButton(
            onPressed: saving || restoringDraft
                ? null
                : () async {
                    final discard = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Discard this draft?'),
                        content: const Text(
                          'Unsaved changes on this device will be removed.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Keep draft'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Discard'),
                          ),
                        ],
                      ),
                    );
                    if (discard != true) return;
                    await draft!.clear();
                    if (context.mounted) Navigator.pop(context, false);
                  },
            child: const Text('Discard draft'),
          ),
        TextButton(
          onPressed: saving || restoringDraft
              ? null
              : () async {
                  await draft?.flush();
                  if (draft?.writeFailed == true) return;
                  if (context.mounted) Navigator.pop(context, false);
                },
          child: Text(draft == null ? 'Cancel' : 'Close and keep draft'),
        ),
        FilledButton(
          onPressed:
              saving ||
                  restoringDraft ||
                  widget.preview ||
                  !reviewReady ||
                  needsEncounter
              ? null
              : _save,
          child: Text(
            saving
                ? 'Saving...'
                : widget.action.confirm
                ? 'Confirm'
                : 'Save',
          ),
        ),
      ],
    ),
  );
  bool _visible(String key) {
    if (widget.action.command == 'save_note' && key == 'recipient_id') {
      return requestingRecipient;
    }
    if (widget.action.command == 'save_result_value' && key != 'result_id') {
      return selectedResult != null;
    }
    if (widget.action.command == 'create-staff' &&
        const [
          'specialization',
          'qualification',
          'registration_number',
        ].contains(key)) {
      return (values['roles'] as List).contains('doctor');
    }
    if (!isOrderItem || key == 'order_id') return true;
    if (['instructions', 'quantity'].contains(key)) return true;
    if (key == 'service_id') return orderType == 'lab';
    if (key == 'scheduled_at') return orderType == 'nursing_task';
    return orderType == 'medication';
  }

  bool _required(FormFieldSpec f) {
    if (f.required) return true;
    if (f.key == 'recipient_id' && requestingRecipient) return true;
    if (widget.action.command == 'create-staff' &&
        (values['roles'] as List).contains('doctor') &&
        const ['specialization', 'registration_number'].contains(f.key)) {
      return true;
    }
    if (widget.action.command == 'create_encounter' && f.key == 'doctor_id') {
      return values['type'] == 'opd';
    }
    return isOrderItem &&
        switch (orderType) {
          'medication' => const [
            'medication_name',
            'dose',
            'route',
            'frequency',
          ].contains(f.key),
          'lab' => f.key == 'service_id',
          'nursing_task' => f.key == 'instructions',
          _ => false,
        };
  }

  Map<String, dynamic> _filters(String key) {
    final command = widget.action.command;
    final row = widget.record;
    return switch (key) {
      'invoice_id' when command == 'allocate_payment' => {
        'patient_id': row!.text('patient_id'),
        'status': 'issued',
      },
      'invoice_id' when command == 'add_charge' => {
        'encounter_id': row!.text('encounter_id'),
        'status': 'draft',
      },
      'recipient_id'
          when requestingRecipient && values['note_type'] == 'handover' =>
        {'encounter_id': values['encounter_id']},
      'head_nurse_id' => {'department_id': ?values['department_id']},
      'nurse_id' when membership => {'department_id': selectedDepartment},
      'nurse_id' when command == 'assign_nurse' => {'encounter_id': row!.id},
      'bed_id' => {
        'department_id': ?(selectedDepartment ?? row?.values['department_id']),
      },
      'specimen_id' => {'status': 'received', 'has_result': false},
      'result_id' => {'status': 'draft', 'entered_by': ?widget.draftOwner},
      'doctor_id' => {
        'availability_status': 'available',
        'department_id': ?values['department_id'],
      },
      'service_id' => {
        'status': 'active',
        'type': isOrderItem ? 'lab' : 'consultation',
        if (booking || consultation) 'department_id': serviceDepartment,
      },
      // The encounter board gives open and admitted visits rank zero.
      'encounter_id' when widget.schema == 'clinical' => {'queue_rank': 0},
      'encounter_id' when command == 'allocate_bed' => {
        'type': 'ipd',
        'status': 'admitted',
      },
      _ => const {},
    };
  }

  String? _pickerHint(String key) {
    if (membership &&
        widget.record == null &&
        key == 'nurse_id' &&
        selectedDepartment == null) {
      return 'Choose a ward first';
    }
    if (key == 'doctor_id' &&
        widget.action.command == 'create_encounter' &&
        values['department_id'] == null) {
      return 'Choose a department first';
    }
    if (key == 'service_id' && (booking || consultation)) {
      if (consultation &&
          !const [
            'completed',
            'discharged',
          ].contains(patientContext?.text('status'))) {
        return 'A completed or discharged visit is required for billing';
      }
      if (booking &&
          values.containsKey('doctor_id') &&
          values['doctor_id'] == null) {
        return 'Choose a doctor first';
      }
      if (serviceDepartment == null || serviceDepartment!.isEmpty) {
        return 'No department is assigned';
      }
    }
    return null;
  }

  Widget _field(FormFieldSpec f) {
    if (f.key == 'component_code' && selectedResult != null) {
      final definition = selectedResult!.values['test_definition'];
      final components =
          definition is Map &&
              definition['approved'] == true &&
              definition['components'] is List
          ? (definition['components'] as List).whereType<Map>()
          : const <Map>[];
      return DropdownButtonFormField<String>(
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Approved component'),
        items: [
          for (final c in components)
            DropdownMenuItem(
              value: c['code'].toString(),
              child: Text(
                [
                  c['code'],
                  c['name'],
                  c['unit'],
                  c['reference_range'],
                ].where((v) => v != null && v != '').join(' / '),
              ),
            ),
        ],
        validator: (v) => v == null ? 'Choose an approved component' : null,
        onChanged: saving
            ? null
            : (v) => setState(() {
                resultComponent = components.firstWhere((c) => c['code'] == v);
                rejectedEdits.remove('value');
                controllers['component_code']!.text = v ?? '';
                controllers['value']!.clear();
              }),
      );
    }
    if (f.kind == 'roles') {
      final roles = values[f.key] as List<String>;
      final edit = widget.action.command == 'update_profile';
      final self =
          edit &&
          widget.draftOwner != null &&
          widget.record?.id == widget.draftOwner;
      final doctor =
          edit &&
          ((widget.record?.values['roles'] as List?)?.contains('doctor') ??
              false);
      bool enabled(String role) =>
          !saving &&
          !self &&
          !doctor &&
          !(edit && role == 'doctor') &&
          (roles.contains(role) || validStaffRoles([...roles, role]));
      return FormField<List<String>>(
        initialValue: roles,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (_) => validateRoles((values[f.key] as List).cast<String>()),
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${f.label} *'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final role in UserRole.values)
                  FilterChip(
                    label: Text(role.label),
                    selected: roles.contains(role.value),
                    onSelected: !enabled(role.value)
                        ? null
                        : (selected) {
                            final next = [...roles];
                            if (selected) {
                              next.add(role.value);
                            } else {
                              next.remove(role.value);
                            }
                            setState(() {
                              final priorScope = departmentScope(
                                widget.action.command,
                                values,
                              );
                              values[f.key] = next;
                              if (priorScope !=
                                      departmentScope(
                                        widget.action.command,
                                        values,
                                      ) &&
                                  values.containsKey('department_id')) {
                                values['department_id'] = null;
                                labels.remove('department_id');
                              }
                              error = null;
                              if (role == UserRole.doctor && !selected) {
                                for (final key in [
                                  'specialization',
                                  'qualification',
                                  'registration_number',
                                ]) {
                                  rejectedEdits.remove(key);
                                  controllers[key]?.clear();
                                }
                              }
                            });
                            state.didChange(next);
                          },
                  ),
              ],
            ),
            Text(
              state.errorText ??
                  (self
                      ? 'You must keep your administrator role.'
                      : doctor
                      ? 'This role is linked to doctor credentials.'
                      : roles.isEmpty
                      ? roleHint
                      : 'Deselect the current role before choosing a different one.'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: state.hasError
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
            ),
          ],
        ),
      );
    }
    if (f.source != null) {
      final hint = _pickerHint(f.key);
      final fixedMembership = membership && widget.record != null;
      return FormField<String>(
        key: ValueKey((f.key, values[f.key])),
        initialValue: values[f.key] as String?,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (_) =>
            _required(f) && (values[f.key]?.toString().trim().isEmpty ?? true)
            ? 'Choose ${f.label.toLowerCase()}'
            : null,
        builder: (state) => InputDecorator(
          decoration: InputDecoration(
            labelText: '${f.label}${_required(f) ? ' *' : ''}',
            errorText: state.errorText,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  labels[f.key]?.isNotEmpty == true
                      ? labels[f.key]!
                      : hint ?? 'Select ${f.label.toLowerCase()}',
                ),
              ),
              if (!_required(f) && values[f.key] != null)
                IconButton(
                  tooltip: 'Clear selection',
                  onPressed: saving
                      ? null
                      : () {
                          setState(() {
                            values[f.key] = null;
                            labels[f.key] = '';
                            state.didChange(null);
                          });
                        },
                  icon: const Icon(Icons.clear),
                ),
              if (!fixedMembership)
                IconButton(
                  tooltip: 'Choose ${f.label}',
                  onPressed:
                      saving ||
                          widget.preview ||
                          hint != null ||
                          (f.key == 'head_nurse_id' &&
                              values['department_id'] == null) ||
                          (f.key == 'bed_id' &&
                              widget.action.command == 'allocate_bed' &&
                              values['encounter_id'] == null) ||
                          (f.key == "encounter_id" &&
                              widget.record != null &&
                              widget.action.command == "save_note")
                      ? null
                      : () async {
                          final selected = await showDialog<HmsRecord>(
                            context: context,
                            builder: (context) => _RecordPicker(
                              source:
                                  f.key == 'recipient_id' && requestingRecipient
                                  ? (values['note_type'] == 'handover'
                                        ? 'patient.handover_choices'
                                        : 'security.doctor_directory')
                                  : f.source!,
                              excludeId:
                                  f.key == 'recipient_id' && requestingRecipient
                                  ? widget.draftOwner
                                  : null,
                              scope: f.key == 'department_id'
                                  ? departmentScope(
                                      widget.action.command,
                                      values,
                                    )
                                  : 'clinical',
                              editingRoom: widget.record?.text('room_id'),
                              headNurseId:
                                  membership &&
                                      widget.role == UserRole.headNurse
                                  ? widget.draftOwner
                                  : null,
                              departmentId:
                                  widget.action.command == 'create_encounter' &&
                                      widget.action.fields.any(
                                        (f) =>
                                            f.key == 'type' &&
                                            f.options.length == 1,
                                      )
                                  ? widget.staffDepartment
                                  : null,
                              filters: _filters(f.key),
                              gateway: widget.controller.gateway,
                              title: f.label,
                            ),
                          );
                          if (selected != null && mounted) {
                            if (encounterDraft && f.key == scopeKey) {
                              await _selectEncounter(selected);
                              return;
                            }
                            setState(() {
                              if (membership &&
                                  f.key == 'ward_id' &&
                                  values[f.key] != selected.id) {
                                selectedDepartment =
                                    selected.values['department_id'] as String?;
                                values['nurse_id'] = null;
                                labels.remove('nurse_id');
                              }
                              if (f.key == 'encounter_id' ||
                                  f.key == 'doctor_id') {
                                selectedDepartment =
                                    selected.values['department_id'] as String?;
                                final dependent = f.key == 'encounter_id'
                                    ? 'bed_id'
                                    : 'service_id';
                                if (values.containsKey(dependent) &&
                                    values[f.key] != selected.id) {
                                  values[dependent] = null;
                                  labels.remove(dependent);
                                }
                              }
                              if (f.source == 'patient.encounter_board' ||
                                  f.source == 'patient.awaiting_bed') {
                                patientGeneration++;
                                patientContext = selected;
                              }
                              if (f.key == 'department_id' &&
                                  values[f.key] != selected.id) {
                                for (final dependent in [
                                  'doctor_id',
                                  'head_nurse_id',
                                ]) {
                                  if (values.containsKey(dependent)) {
                                    values[dependent] = null;
                                    labels.remove(dependent);
                                  }
                                }
                              }
                              if (f.key == 'invoice_id') {
                                invoiceDue = selected.values['due'];
                              }
                              if (f.key == 'result_id' &&
                                  values[f.key] != selected.id) {
                                selectedResult = selected;
                                resultComponent = null;
                                rejectedEdits.remove('value');
                                patientContext = selected;
                                controllers['component_code']?.clear();
                                controllers['value']?.clear();
                              }
                              values[f.key] = selected.id;
                              labels[f.key] = selectionLabel(selected);
                              state.didChange(selected.id);
                              _draftChanged();
                            });
                          }
                        },
                  icon: const Icon(Icons.search),
                ),
            ],
          ),
        ),
      );
    }
    if (f.options.isNotEmpty) {
      return DropdownButtonFormField<String>(
        initialValue: values[f.key] as String?,
        validator: (v) => (f.required || v != null) && !f.options.contains(v)
            ? 'Choose ${f.label.toLowerCase()}'
            : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: f.label,
          helperText: f.key == 'department_type'
              ? 'Only clinical departments can have wards.'
              : f.key == 'category' &&
                    widget.record != null &&
                    values[f.key] == null
              ? 'Choose a category for ${widget.record!.text('category')}.'
              : null,
        ),
        items: [
          if (!f.required)
            const DropdownMenuItem(value: null, child: Text('Not recorded')),
          for (final option in f.options)
            DropdownMenuItem(value: option, child: Text(humanLabel(option))),
        ],
        onChanged: saving || restoringDraft
            ? null
            : (v) {
                setState(() {
                  if (f.key == 'type' &&
                      widget.action.command == 'save_service' &&
                      values[f.key] != v) {
                    values['department_id'] = null;
                    labels.remove('department_id');
                  }
                  if (f.key == 'note_type' && values[f.key] != v) {
                    values['recipient_id'] = null;
                    labels.remove('recipient_id');
                  }
                  values[f.key] = v;
                  if (f.key == 'type' &&
                      widget.action.command == 'create_encounter') {
                    values['priority'] = v == 'emergency'
                        ? 'emergency'
                        : 'routine';
                  }
                  if (isDose && v != 'given') {
                    rejectedEdits.remove('dose');
                    controllers['dose']?.clear();
                  }
                  if (f.key == 'use_current_definition' && v != 'yes') {
                    rejectedEdits.remove('definition_change_reason');
                    controllers['definition_change_reason']?.clear();
                  }
                });
                _draftChanged();
              },
      );
    }
    final numericResult = f.key == 'value' && numericComponent(resultComponent);
    return TextFormField(
      controller: controllers[f.key],
      autovalidateMode: AutovalidateMode.onUserInteraction,
      forceErrorText: rejectedEdits[f.key],
      inputFormatters: [
        TextInputFormatter.withFunction((previous, next) {
          if (!next.composing.isCollapsed || next.text == previous.text) {
            return next;
          }
          final issue = editError(f, next.text);
          if (issue != null &&
              !(next.text.length < previous.text.length &&
                  editError(f, previous.text) != null)) {
            setState(() => rejectedEdits[f.key] = 'Edit rejected. $issue');
            return previous;
          }
          if (rejectedEdits.containsKey(f.key)) {
            setState(() => rejectedEdits.remove(f.key));
          }
          return next;
        }),
      ],
      enabled: !saving && !restoringDraft,
      obscureText: f.kind == 'password',
      maxLines: ['multiline', 'diagnoses'].contains(f.kind) ? 4 : 1,
      keyboardType:
          ['number', 'integer', 'money', 'cnic'].contains(f.kind) ||
              numericResult
          ? TextInputType.numberWithOptions(
              decimal: !['integer', 'cnic'].contains(f.kind),
              signed:
                  numericResult ||
                  [
                    'low',
                    'high',
                    'critical_low',
                    'critical_high',
                  ].contains(f.key),
            )
          : f.kind == 'phone'
          ? TextInputType.phone
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: '${f.label}${_required(f) ? ' *' : ''}',
        errorMaxLines: 3,
        helperMaxLines: 2,
        suffixIcon: rejectedEdits.containsKey(f.key)
            ? IconButton(
                tooltip: 'Keep the previous value',
                onPressed: () => setState(() => rejectedEdits.remove(f.key)),
                icon: const Icon(Icons.undo),
              )
            : null,
        helperText:
            f.hint ??
            (f.key == 'employee_code'
                ? 'Up to 32 letters, digits, dots, slashes, underscores or hyphens'
                : null) ??
            (f.kind == 'phone' ? '03XXXXXXXXX or +923XXXXXXXXX' : null) ??
            (numericResult
                ? 'Numeric result required by the approved limits'
                : null) ??
            (f.kind == 'datetime'
                ? 'YYYY-MM-DD HH:MM (Asia/Karachi)'
                : f.kind == 'date'
                ? 'YYYY-MM-DD'
                : null),
      ),
      validator: (v) {
        if ((v ?? '').trim().isEmpty) {
          if (!f.required && _required(f)) return '${f.label} is required';
          if (isDose && f.key == 'dose' && values['status'] == 'given') {
            return 'Enter the actual dose given';
          }
          if (isDose &&
              f.key == 'reason' &&
              values['status'] != null &&
              values['status'] != 'given') {
            return 'Enter a reason for this outcome';
          }
          if (f.key == 'definition_change_reason' &&
              values['use_current_definition'] == 'yes') {
            return 'Explain the definition change';
          }
        }
        if (numericResult &&
            (v ?? '').trim().isNotEmpty &&
            (!RegExp(r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$')
                    .hasMatch(v!.trim()) ||
                double.tryParse(v)?.isFinite != true)) {
          return 'Enter a finite numeric result';
        }
        return validateField(f, v ?? '');
      },
    );
  }

  Future<void> _save() async {
    if (saving || restoringDraft || !reviewReady || needsEncounter) return;
    final invalid = form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      setState(() => error = null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && invalid.first.mounted) {
          Scrollable.ensureVisible(invalid.first.context, alignment: 0.25);
        }
      });
      return;
    }
    final payload = <String, dynamic>{
      'request_id': requestId,
      if (widget.record != null) 'id': widget.record!.id,
      if (widget.action.edge && widget.record != null)
        'staff_id': widget.record!.id,
      ...values,
      if (widget.action.command == 'save_note' && !requestingRecipient)
        'recipient_id': null,
      // The service on an existing billable nursing task is read-only.
      // Never take a hidden service from a recovered draft for another type.
      if (isOrderItem && orderType != 'lab')
        'service_id': widget.record?.values['service_id'],
      if (widget.action.command == 'book_appointment' &&
          !values.containsKey('doctor_id'))
        'doctor_id': widget.draftOwner,
      if (values.containsKey('use_current_definition'))
        'use_current_definition': values['use_current_definition'] == 'yes',
    };
    for (final field in widget.action.fields) {
      if (!controllers.containsKey(field.key) || !_visible(field.key)) continue;
      final value = controllers[field.key]!.text;
      payload[field.key] = normalizeField(field, value);
    }
    final issue = workflowError(
      widget.action.command,
      payload,
      record: widget.record?.values,
      invoiceDue: invoiceDue,
    );
    if (issue != null) {
      setState(() => error = issue);
      return;
    }
    if (isDose && payload['status'] != 'given') payload['dose'] = null;
    setState(() {
      saving = true;
      error = null;
    });
    final setupError = await checkSetup(
      widget.controller.gateway,
      widget.action.command,
      payload,
      widget.record,
    );
    if (!mounted) return;
    if (setupError != null) {
      setState(() {
        saving = false;
        error = setupError;
      });
      return;
    }
    final result = await widget.controller.save(
      widget.schema,
      widget.action.command,
      payload,
      edge: widget.action.edge,
    );
    if (!mounted) return;
    switch (result) {
      case AppSuccess<void>():
        if (result is IssuedCredentials) {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (dialog) => AlertDialog(
              title: const Text('One-time credentials'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in {
                    'Username': result.username,
                    'One-time password': result.password,
                  }.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.key),
                      subtitle: SelectableText(entry.value),
                      trailing: IconButton(
                        tooltip: 'Copy ${entry.key}',
                        icon: const Icon(Icons.copy),
                        onPressed: () =>
                            Clipboard.setData(ClipboardData(text: entry.value)),
                      ),
                    ),
                  const Text(
                    'Share securely. The password expires in 72 hours and will not be shown again.',
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Done'),
                ),
              ],
            ),
          );
        }
        await draft?.clear();
        if (mounted) Navigator.pop(context, true);
      case AppFailure<void>(:final message):
        setState(() {
          saving = false;
          error = message;
        });
    }
  }
}

String initialFieldText(FormFieldSpec field, dynamic value) {
  if (value == null) return '';
  if (field.kind == 'diagnoses' && value is List) {
    return value.map((d) => "${d['kind']}: ${d['text']}").join('\n');
  }
  if (field.kind != 'datetime') return value.toString();
  final parsed = DateTime.tryParse(value.toString());
  if (parsed == null) return value.toString();
  final local = parsed.toUtc().add(const Duration(hours: 5));
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

// Independent browser tabs can open a form in the same millisecond.
String _uuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String selectionLabel(HmsRecord row) {
  if (row.text('location').isNotEmpty) {
    return '${row.label} / ${row.text('location')}';
  }
  final mr = row.text('mr_number');
  return mr.isEmpty || row.label.contains(mr)
      ? row.label
      : '${row.label} / $mr';
}

class _RecordPicker extends StatefulWidget {
  const _RecordPicker({
    required this.source,
    this.excludeId,
    this.scope,
    this.editingRoom,
    this.headNurseId,
    this.departmentId,
    required this.filters,
    required this.gateway,
    required this.title,
  });
  final String source, title;
  final String? excludeId, scope, editingRoom, departmentId, headNurseId;
  final Map<String, dynamic> filters;
  final DataGateway gateway;
  @override
  State<_RecordPicker> createState() => _RecordPickerState();
}

class _RecordPickerState extends State<_RecordPicker> {
  List<HmsRecord> records = [];
  String? error;
  List<HmsRecord>? choices;
  String search = '';
  bool loading = true, more = false;
  int offset = 0, generation = 0;
  Timer? searchTimer;
  @override
  void dispose() {
    searchTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final request = ++generation;
    setState(() => loading = true);
    final parts = widget.source.split('.');
    if (setupSource(widget.source)) {
      if (choices == null) {
        final result = await setupChoices(
          widget.gateway,
          widget.source,
          scope: widget.scope,
          editingRoom: widget.editingRoom,
          headNurseId: widget.headNurseId,
          departmentId: widget.departmentId,
        );
        if (!mounted || request != generation) return;
        if (result is AppFailure<List<HmsRecord>>) {
          setState(() {
            loading = false;
            error = result.message;
          });
          return;
        }
        choices = (result as AppSuccess<List<HmsRecord>>).data
          ..sort(
            (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
          );
      }
      final matches = choices!
          .where(
            (row) => [
              row.label,
              row.text('location'),
              row.text('code'),
            ].join(' ').toLowerCase().contains(search.trim().toLowerCase()),
          )
          .skip(offset)
          .take(51)
          .toList();
      setState(() {
        records = matches.take(50).toList();
        more = matches.length > 50;
        loading = false;
        error = null;
      });
      return;
    }
    final result = await widget.gateway.list(
      parts[0],
      parts[1],
      offset: offset,
      search: search,
      filters: widget.filters,
    );
    if (!mounted || request != generation) return;
    setState(() {
      loading = false;
      switch (result) {
        case AppSuccess<List<HmsRecord>>(:final data):
          records = data.where((r) => r.id != widget.excludeId).toList();
          more = data.length == 50;
          error = null;
        case AppFailure<List<HmsRecord>>(:final message):
          error = message;
      }
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Choose ${widget.title.toLowerCase()}'),
    content: SizedBox(
      width: 500,
      height: setupSource(widget.source)
          ? min(400.0, 116.0 + max(1, records.length) * 80)
          : 400,
      child: Column(
        children: [
          TextField(
            maxLength: 250,
            decoration: const InputDecoration(
              counterText: '',
              labelText: 'Search all records',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) {
              search = v;
              generation++;
              setState(() {
                records = [];
                more = false;
                loading = false;
              });
              offset = 0;
              searchTimer?.cancel();
              searchTimer = Timer(const Duration(milliseconds: 350), load);
            },
          ),
          const SizedBox(height: 12),
          if (loading) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          Expanded(
            child: ListView(
              children: [
                for (final record in records)
                  ListTile(
                    title: Text(record.label),
                    subtitle: Text(
                      [
                        for (final key in [
                          'location',
                          'capacity_label',
                          'code',
                          'full_name',
                          'mr_number',
                          'specialization',
                          'barcode',
                          'order_type',
                          'type',
                          if (!setupSource(widget.source)) 'status',
                          'token_number',
                          'scheduled_at',
                          if (!setupSource(widget.source)) 'created_at',
                        ])
                          if (!record.label.contains(record.text(key)))
                            record.text(key),
                        if (record.text('due').isNotEmpty)
                          "Due PKR ${record.text('due')}",
                      ].where((v) => v.isNotEmpty).join(' / '),
                    ),
                    onTap: () => Navigator.pop(context, record),
                  ),
                if (!loading && records.isEmpty)
                  ListTile(
                    title: Text(
                      search.isNotEmpty
                          ? 'No matching records'
                          : widget.source == 'patient.handover_choices'
                          ? 'No other eligible nurses in this ward for this visit.'
                          : widget.source == 'hospital.rooms'
                          ? 'No active rooms with bed space.'
                          : widget.scope != null &&
                                widget.source == 'hospital.departments'
                          ? 'No active ${widget.scope} departments.'
                          : 'No records yet',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      if (offset > 0 || more)
        IconButton(
          tooltip: 'Previous page',
          onPressed: offset == 0 || loading
              ? null
              : () {
                  offset -= 50;
                  load();
                },
          icon: const Icon(Icons.chevron_left),
        ),
      if (offset > 0 || more)
        IconButton(
          tooltip: 'Next page',
          onPressed: !more || loading
              ? null
              : () {
                  offset += 50;
                  load();
                },
          icon: const Icon(Icons.chevron_right),
        ),
      if (error != null)
        TextButton(onPressed: load, child: const Text('Retry')),
    ],
  );
}
