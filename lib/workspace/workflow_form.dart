import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_result.dart';
import '../core/auth/staff_profile.dart';
import '../core/repositories/draft_store.dart';
import '../core/supabase_config.dart';
import '../core/repositories/schema_repository.dart';
import '../core/repositories/billing_document.dart';
import 'billing_widgets.dart';
import 'catalog.dart';
import 'care_widgets.dart';
import 'lab_report.dart';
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
    this.pinned,
    this.onSaved,
    this.preview = false,
    this.documentationException = false,
    this.draftOwner,
    this.staffDepartment,
    this.role,
    this.draftStore = const SecureDraftStore(),
  });
  final WorkAction action;
  final WorkspaceController controller;
  final String schema;
  final HmsRecord? record;

  /// A shortcut fixes one reference without turning creation into an edit.
  final (String, HmsRecord)? pinned;
  final void Function(CommandSaved receipt, Map<String, dynamic> submitted)?
  onSaved;
  final bool preview;
  final bool documentationException;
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
  HmsRecord? reviewedInvoice, selectedFee;
  List<HmsRecord>? existingDrafts;
  bool get waitingForDraft =>
      command == 'create_invoice' &&
      values['encounter_id'] != null &&
      existingDrafts == null;
  Map? resultComponent;
  bool get requestingRecipient =>
      widget.action.command == 'save_note' &&
      const ['handover', 'consult_request'].contains(values['note_type']);

  HmsRecord? patientContext;
  int patientGeneration = 0;
  String? checkingVisit;
  bool checkingPatient = false, patientUnavailable = false;
  bool get orderAction => const {
    'create_order',
    'sign_order',
    'add_order_item',
    'edit_order_item',
    'configure_schedule',
    'amend_order',
    'stop_order',
    'cancel_order',
    'complete_procedure',
  }.contains(command);
  bool get identityBlocked =>
      orderAction &&
      (checkingPatient ||
          patientUnavailable ||
          patientContext?.hasPatientIdentity != true);

  Future<AppResult<List<HmsRecord>>>? resultValues;
  HmsRecord? reviewReport;
  bool updatedReview = false;
  bool get labReview => const {
    'verify_result',
    'release_result',
    'review_result',
    'amend_result',
  }.contains(command);
  bool get needsResultOwner =>
      command == 'assign_result_work' ||
      (command == 'review_result' &&
          const {'follow_up', 'repeat_test'}.contains(values['action']));
  bool saving = false, reviewReady = true;
  late String requestId = _uuid();
  DraftSession? draft;
  bool restoringDraft = false;
  bool get isDose => widget.action.command == 'record_scheduled_dose';
  HmsRecord? selectedResult;
  String? selectedDepartment;
  bool get membership => widget.action.command == 'set_nurse_ward';
  bool get consultation => widget.action.command == 'add_consultation_charge';
  bool get booking => const [
    'book_appointment',
    'book_follow_up',
    'reschedule_appointment',
  ].contains(widget.action.command);
  HmsRecord? selectedBed;
  bool replaceBed = false;
  String? get pinnedKey => replaceBed ? null : widget.pinned?.$1;
  String get command => widget.action.command;
  bool get placementMismatch {
    final expected =
        (command == 'transfer_bed' ? widget.record : patientContext)?.text(
          'expected_ward_type',
        ) ??
        '';
    final actual = selectedBed?.text('category') ?? '';
    return actual.isNotEmpty &&
        expected.isNotEmpty &&
        actual.toLowerCase() != expected.toLowerCase();
  }

  bool get earlyTask =>
      command == 'complete_task' &&
      (DateTime.tryParse(widget.record?.text('scheduled_at') ?? '')
              ?.isAfter(DateTime.now()) ??
          false);
  String? get serviceDepartment =>
      consultation || (isOrderItem && orderType == 'procedure')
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
    if (booking) {
      selectedDepartment = widget.record?.values['department_id'] as String?;
    }
    final encounterId = widget.record?.text('encounter_id') ?? '';
    if (encounterId.isNotEmpty &&
        !widget.preview &&
        !labReview &&
        (widget.schema != 'finance' || consultation)) {
      _loadPatient(encounterId);
    }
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
              command == 'reconcile_dose' ||
              command == 'reply_consult' ||
              command == 'reassign_consult' ||
              command == 'assign_result_work' ||
              command == 'review_result' ||
              command == 'resolve_follow_up' ||
              (command == 'book_follow_up' && field.key == 'doctor_id') ||
              field.key == 'placement_reason' ||
              (command == 'set_allergy_status' &&
                  field.key == 'allergy_status') ||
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
              (const [
                    'allocate_payment',
                    'request_correction',
                  ].contains(command) &&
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
                  : (field.required &&
                            !isDose &&
                            ![
                              'outcome',
                              'expected_ward_type',
                            ].contains(field.key) &&
                            command != 'request_correction' &&
                            command != 'resolve_follow_up' &&
                            command != 'review_result' &&
                            command != 'set_allergy_status'
                        ? field.options.first
                        : null));
      } else if (field.source != null) {
        values[field.key] = initial;
        labels[field.key] = initial == null
            ? ''
            : command == 'reschedule_appointment'
            ? widget.record!.text(
                field.key == 'doctor_id' ? 'booked_doctor' : 'service_name',
              )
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
    if (widget.pinned case (final key, final row)) {
      values[key] = row.id;
      labels[key] = selectionLabel(row);
      if (key == 'bed_id') {
        selectedBed = row;
        selectedDepartment = row.values['department_id'] as String?;
      } else {
        patientContext = row;
        if (key == 'encounter_id' && command == 'allocate_bed') {
          selectedDepartment = row.values['department_id'] as String?;
        }
        if (key == 'encounter_id' && orderAction && !widget.preview) {
          _loadPatient(row.id);
        }
        if (key == 'order_id') {
          orderType = row.text('order_type');
          if (!widget.preview) _loadPatient(row.text('encounter_id'));
        }
        if (canRecover && encounterDraft) {
          _openDraft(key == 'order_id' ? 'order:${row.id}' : 'visit:${row.id}');
        }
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
        patientContext = selected;
        _loadPatient(selected.text('encounter_id'));
      } else {
        patientContext = selected;
        patientUnavailable = false;
        checkingPatient = false;
        checkingVisit = selected.id;
      }
      for (final f in widget.action.fields) {
        controllers[f.key]?.clear();
        if (f.source != null) {
          values[f.key] = null;
          labels.remove(f.key);
        } else if (f.options.isNotEmpty) {
          values[f.key] = f.required && command != 'set_allergy_status'
              ? f.options.first
              : null;
        }
      }
      values[scopeKey] = selected.id;
      labels[scopeKey] = selectionLabel(
        selected,
        source: isOrderItem
            ? 'clinical.draft_order_choices'
            : 'patient.encounter_board',
      );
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
          final label = savedLabels is Map
              ? savedLabels[field.key]?.toString()
              : null;
          labels[field.key] = label != null && !containsInternalKey(label)
              ? label
              : field.source != null
              ? 'Name unavailable'
              : '';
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

  Future<HmsRecord?> _currentVisit(String id) async {
    if (id.isEmpty) return null;
    final response = await widget.controller.gateway.list(
      'patient',
      'encounter_board',
      filters: {'id': id},
    );
    if (response is! AppSuccess<List<HmsRecord>> || response.data.length != 1) {
      return null;
    }
    final row = response.data.single;
    if (row.id != id || !row.hasPatientIdentity) {
      return null;
    }
    return row;
  }

  void _setVisit(HmsRecord? row) {
    checkingPatient = false;
    patientUnavailable = row == null;
    patientContext = row;
    if (orderAction && values[scopeKey] != null) {
      labels[scopeKey] = row == null
          ? 'Name unavailable'
          : isOrderItem
          ? '${selectionLabel(row)} · ${humanLabel(orderType)}'
          : selectionLabel(row);
    }
  }

  Future<void> _loadPatient(String id) async {
    final generation = ++patientGeneration;
    if (orderAction) {
      checkingVisit = id;
      checkingPatient = true;
      patientUnavailable = false;
      patientContext = null;
    }
    final row = await _currentVisit(id);
    if (!mounted || generation != patientGeneration) return;
    if (orderAction) {
      setState(() => _setVisit(row));
    } else if (row != null) {
      setState(() => patientContext = row);
    }
  }

  Future<bool> _reviewIdentity(Map<String, dynamic> payload) async {
    final generation = ++patientGeneration;
    final previous = patientContext!;
    final id = checkingVisit ?? previous.id;
    final row = await _currentVisit(id);
    if (!mounted || generation != patientGeneration) return false;
    if (row == null ||
        row.text('full_name') != previous.text('full_name') ||
        row.text('mr_number') != previous.text('mr_number') ||
        row.text('patient_id') != previous.text('patient_id')) {
      setState(() {
        saving = false;
        _setVisit(row);
        error = row == null ? null : 'Patient details changed. Review the updated name and MR before saving again.';
      });
      return false;
    }
    payload['reviewed_visit'] = {
      'id': id,
      'mr_number': row.text('mr_number'),
      'full_name': row.text('full_name'),
    };
    return true;
  }

  Future<AppResult<List<HmsRecord>>> _loadReview() async {
    final gateway = widget.controller.gateway;
    final id = widget.record!.id;
    if (command == 'issue_invoice') {
      reviewReady = false;
      reviewedInvoice = null;
      final response = await readBillingDocument(gateway, id, draft: true);
      if (response is AppFailure<HmsRecord>) {
        return AppFailure(response.message);
      }
      final current = (response as AppSuccess<HmsRecord>).data;
      final rows = billingLines(current);
      if (rows.isEmpty) {
        return const AppFailure('Add charges to this draft before issuing.');
      }
      if (mounted) {
        setState(() {
          reviewedInvoice = current;
          patientContext = current;
          reviewReady = true;
        });
      }
      return AppSuccess(rows);
    }
    if (labReview) {
      reviewReady = false;
      reviewReport = null;
      final response = await readLabReport(
        gateway,
        id,
        encounterId: widget.record!.text('encounter_id'),
      );
      if (response is AppFailure<HmsRecord>) {
        return AppFailure(response.message);
      }
      final report = (response as AppSuccess<HmsRecord>).data;
      final eligible = switch (command) {
        'verify_result' =>
          report.text('status') == 'draft' &&
              report.text('entered_by') != widget.draftOwner,
        'release_result' =>
          report.text('status') == 'verified' &&
              report.text('entered_by') != widget.draftOwner,
        _ => const {'released', 'amended'}.contains(report.text('status')),
      };
      if (!eligible) {
        return const AppFailure(
          'This version is no longer eligible. Refresh the list.',
        );
      }
      if (mounted) {
        setState(() {
          reviewReport = report;
          patientContext = report;
          reviewReady = true;
        });
      }
      return AppSuccess(reportRows(report, 'components'));
    }
    final result = await switch (widget.action.command) {
      'sign_order' => loadReviewRows(gateway, 'clinical', 'item_board', {
        'order_id': id,
      }),
      _ => throw StateError('Unknown review.'),
    };
    if (result is AppSuccess<List<HmsRecord>>) {
      if (result.data.isEmpty) {
        return AppFailure(switch (widget.action.command) {
          'sign_order' => 'Add an item to this draft before signing.',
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
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      title: Text(switch (command) {
        'call' => 'Call this patient?',
        'start_consultation' => 'Patient called',
        _ => widget.action.label,
      }),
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
                          ? 'Bed capacity limits how many beds can be added to this room.'
                          : 'Department type determines which staff and services can use the department.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                if (widget.record?.text('setting_source').isNotEmpty == true)
                  Text(settingNotice(widget.record!)),
                if (draft != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      draft!.status,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                if (checkingPatient) const Text('Checking patient…'),
                if (patientUnavailable)
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _loadPatient(checkingVisit!);
                    }),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Patient unavailable. Retry lookup'),
                  ),
                if (patientContext != null) PatientBanner(patientContext!),
                if (command == 'call')
                  const Text(
                    'This marks the patient as called in the queue. Start the consultation when the patient arrives.',
                  ),
                if (command == 'start_consultation')
                  const Text(
                    'Check the patient’s name and medical record number before you begin.',
                  ),
                if (widget.action.confirm && !updatedReview)
                  if (careConfirmation(command) case final String message)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        message,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                if (widget.record case final HmsRecord row)
                  BillingSummary(
                    command,
                    row,
                    kind: values['kind']?.toString(),
                    service: selectedFee,
                    invoice: pinnedKey == 'invoice_id'
                        ? widget.pinned?.$2
                        : null,
                  ),
                if ((command == 'discharge' || command == 'release_bed') &&
                    !widget.preview &&
                    widget.record != null)
                  BedCheckout(
                    widget.controller.gateway,
                    command == 'discharge'
                        ? widget.record!.id
                        : widget.record!.text('encounter_id'),
                  ),
                if (pinnedKey == 'bed_id' && patientContext == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      selectedBed!.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                if ((widget.record ?? patientContext)
                    case final HmsRecord contextRow)
                  CareSummary(command, contextRow, bed: selectedBed),
                if (command == 'complete_visit' &&
                    values['disposition'] == 'follow_up')
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Reception will receive the request. You can also book the return immediately after saving.',
                    ),
                  ),
                if (command == 'check_in')
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Confirm arrival for this booking and join today’s queue.',
                    ),
                  ),
                if (widget.action.command == 'correct_medication_outcome' &&
                    widget.record != null)
                  Text(
                    "${widget.record!.text('medication_name')} / ${staffValue('status', widget.record!.text('status'))} / ${widget.record!.text('dose')}\nScheduled (Karachi): ${initialFieldText(const FormFieldSpec('scheduled_at', 'Scheduled', kind: 'datetime'), widget.record!.values['scheduled_at'])}",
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
                    !orderAction &&
                    patientContext == null &&
                    widget.record!.label != 'Name unavailable')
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
                        if (command == 'accept_handover') ...[
                          Text(
                            'Outgoing nurse   ${handoverName(widget.record!, 'author_name', 'Name unavailable')}',
                          ),
                          Text(
                            'Receiving nurse   ${handoverName(widget.record!, 'recipient_name', 'You')}',
                          ),
                          const SizedBox(height: 12),
                        ],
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
                if (updatedReview)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      command == 'issue_invoice'
                          ? 'The draft changed. Check every updated line and the total before issuing.'
                          : 'The draft changed. Check every updated value and flag before confirming again.',
                      style: const TextStyle(
                        color: Color(0xffac2038),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (resultValues != null)
                  FutureBuilder<AppResult<List<HmsRecord>>>(
                    future: resultValues,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done ||
                          !snapshot.hasData) {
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
                                  ? reviewedInvoice!.text('invoice_number')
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
                                      if (!invoice &&
                                          row
                                              .text('previous_item_id')
                                              .isNotEmpty) ...[
                                        Text(
                                          "Previous time   ${localTime(row.text('previous_time'))}",
                                        ),
                                        Text(
                                          "Replacement time   ${localTime(row.text('scheduled_at'))}",
                                        ),
                                      ],
                                      for (final key
                                          in invoice
                                              ? [
                                                  'description',
                                                  'quantity',
                                                  'unit_price',
                                                  'tax',
                                                  'discount',
                                                  'line_total',
                                                  'charge_date',
                                                  'tariff_version',
                                                  'priced_at',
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
                                                  if (row
                                                      .text('previous_item_id')
                                                      .isEmpty)
                                                    'scheduled_at',
                                                  'starts_at',
                                                  'ends_at',
                                                  'interval_minutes',
                                                ])
                                        if (row.text(key).isNotEmpty)
                                          Text(
                                            "${careFieldLabel(key)}   ${careValue(key, row.text(key))}",
                                          ),
                                    ],
                                  ),
                                ),
                              ),
                            if (invoice)
                              Text(
                                "Total ${pkr(reviewedInvoice!.text('total'))}",
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 17,
                                ),
                              ),
                          ],
                        );
                      }
                      return LabValues(reviewReport!);
                    },
                  ),
                if (widget.preview)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Preview only. Connect the new database to save.',
                    ),
                  ),
                for (final field in widget.action.fields)
                  if (pinnedKey != field.key &&
                      (!needsEncounter || field.key == scopeKey) &&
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
                if (command == 'create_invoice' &&
                    values['encounter_id'] != null &&
                    !widget.preview)
                  VisitBillingPreview(
                    widget.controller.gateway,
                    values['encounter_id'] as String,
                    key: ValueKey(values['encounter_id']),
                    onReady: (drafts) =>
                        setState(() => existingDrafts = drafts),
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
                  waitingForDraft ||
                  identityBlocked ||
                  !reviewReady ||
                  needsEncounter
              ? null
              : _save,
          child: Text(
            saving
                ? 'Saving...'
                : command == 'create_invoice' &&
                      existingDrafts?.isNotEmpty == true
                ? 'Resume draft'
                : command == 'issue_invoice' && updatedReview
                ? 'Issue updated invoice'
                : command == 'check_in'
                ? 'Check in'
                : command == 'call' || command == 'start_consultation'
                ? widget.action.label
                : command == 'save_note' && pinnedKey == 'encounter_id'
                ? 'Save draft'
                : command == 'reconcile_dose'
                ? 'Verify record'
                : command == 'reply_consult'
                ? 'Sign reply'
                : command == 'verify_result'
                ? updatedReview
                      ? 'Confirm updated values'
                      : reviewReport == null
                      ? 'Verify report'
                      : 'Verify version ${reviewReport!.text('version_number')}'
                : command == 'accept_handover'
                ? 'Accept care'
                : widget.action.confirm
                ? 'Confirm'
                : 'Save',
          ),
        ),
      ],
    ),
  );
  bool _visible(String key) {
    if (command == 'review_result' &&
        const {'followup_owner_id', 'due_at'}.contains(key)) {
      return needsResultOwner;
    }
    if (key == 'documentation_reason') return widget.documentationException;
    if (key == 'requested_for') {
      return command == 'resolve_follow_up'
          ? values['status'] == 'deferred'
          : values['disposition'] == 'follow_up';
    }
    if (key == 'placement_reason') return placementMismatch;
    if (key == 'due_at' && command == 'sign_note') {
      return widget.record?.text('note_type') == 'consult_request' &&
          widget.record!.text('previous_note_id').isEmpty;
    }
    if (command == 'reconcile_dose' &&
        ['dose', 'administered_at'].contains(key)) {
      return values['outcome'] == 'given';
    }
    if (command == 'complete_task' && key == 'reason') return earlyTask;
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
    if (key == 'quantity') return orderType != 'procedure';
    if (key == 'instructions') return true;
    if (key == 'service_id') {
      return const ['lab', 'procedure'].contains(orderType);
    }
    if (key == 'scheduled_at') return orderType == 'nursing_task';
    return orderType == 'medication';
  }

  bool _required(FormFieldSpec f) {
    if (needsResultOwner &&
        const {'followup_owner_id', 'due_at'}.contains(f.key)) {
      return true;
    }
    if (f.required) return true;
    if (f.key == 'documentation_reason') return widget.documentationException;
    if (f.key == 'placement_reason') return placementMismatch;
    if (f.key == 'reason' && earlyTask) return true;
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
          'lab' || 'procedure' => f.key == 'service_id',
          'nursing_task' => f.key == 'instructions',
          _ => false,
        };
  }

  Map<String, dynamic> _filters(String key) {
    final command = widget.action.command;
    final row = widget.record;
    return switch (key) {
      'followup_owner_id' when needsResultOwner => {
        'encounter_id': row!.text('encounter_id'),
      },
      'order_item_id' when command == 'link_repeat_order' => {
        'review_id': row!.id,
      },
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
        'department_id':
            ?(values['department_id'] ??
            (row?.values['unassigned_emergency'] == true
                ? row?.values['department_id']
                : null)),
      },
      'service_id' when consultation => {
        'encounter_id': row!.text('encounter_id'),
      },
      'service_id' => {
        'status': 'active',
        'type': isOrderItem ? orderType : 'consultation',
        if (booking ||
            consultation ||
            (isOrderItem && orderType == 'procedure'))
          'department_id': serviceDepartment,
      },
      // The encounter board gives open and admitted visits rank zero.
      'encounter_id' when widget.schema == 'clinical' => {'queue_rank': 0},
      'encounter_id' when command == 'allocate_bed' => {
        'type': 'ipd',
        'status': 'admitted',
        if (pinnedKey == 'bed_id') 'department_id': selectedDepartment,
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

  Future<void> _pickDate(FormFieldSpec field) async {
    // The editable wall time is always Karachi time, even on a device abroad.
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    final today = DateTime(now.year, now.month, now.day);
    final input = controllers[field.key]!;
    final parsed = DateTime.tryParse(
      input.text.trim().replaceFirst('+05:00', ''),
    );
    final first = field.key == 'requested_for' ? today : DateTime(1800);
    final last = field.key == 'date_of_birth' ? today : DateTime(2200, 12, 31);
    final inRange =
        parsed != null &&
        !parsed.isBefore(first) &&
        !DateUtils.dateOnly(parsed).isAfter(last);
    final day = await showDatePicker(
      context: context,
      helpText: field.label,
      initialDate: inRange ? parsed : today,
      firstDate: first,
      lastDate: last,
      currentDate: today,
    );
    if (day == null || !mounted) return;
    var result = day.toIso8601String().substring(0, 10);
    if (field.kind == 'datetime') {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(parsed ?? now),
        helpText: 'Time in Karachi',
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      );
      if (time == null || !mounted) return;
      result +=
          " ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}";
    }
    setState(() {
      rejectedEdits.remove(field.key);
      input.text = result;
    });
    _draftChanged();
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
      final pickerLabel =
          f.key == 'service_id' && isOrderItem && orderType == 'procedure'
          ? 'Procedure'
          : f.label;
      final hint = _pickerHint(f.key);
      final fixedMembership = membership && widget.record != null;
      return FormField<String>(
        key: ValueKey((f.key, values[f.key])),
        initialValue: values[f.key] as String?,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (_) =>
            _required(f) && (values[f.key]?.toString().trim().isEmpty ?? true)
            ? 'Choose ${pickerLabel.toLowerCase()}'
            : null,
        builder: (state) => InputDecorator(
          decoration: InputDecoration(
            labelText: '$pickerLabel${_required(f) ? ' *' : ''}',
            errorText: state.errorText,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  checkingPatient && f.key == scopeKey
                      ? 'Checking patient…'
                      : labels[f.key]?.isNotEmpty == true
                      ? labels[f.key]!
                      : hint ?? 'Select ${pickerLabel.toLowerCase()}',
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
                  tooltip: 'Choose $pickerLabel',
                  onPressed:
                      saving ||
                          widget.preview ||
                          hint != null ||
                          (f.key == 'service_id' &&
                              orderType == 'procedure' &&
                              (identityBlocked || serviceDepartment == null)) ||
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
                              title: pickerLabel,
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
                              if (f.key == 'bed_id') {
                                if (selectedBed?.id != selected.id) {
                                  controllers['placement_reason']?.clear();
                                }
                                selectedBed = selected;
                              }
                              if (f.key == 'encounter_id' ||
                                  f.key == 'doctor_id') {
                                selectedDepartment =
                                    selected.values['department_id'] as String?;
                                final dependent = f.key == 'encounter_id'
                                    ? 'bed_id'
                                    : 'service_id';
                                if (pinnedKey != dependent &&
                                    values.containsKey(dependent) &&
                                    values[f.key] != selected.id) {
                                  if (dependent == 'bed_id') selectedBed = null;
                                  controllers['placement_reason']?.clear();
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
                              if (f.key == 'encounter_id' &&
                                  command == 'create_invoice' &&
                                  selected.id != values[f.key]) {
                                existingDrafts = null;
                              }
                              if (f.key == 'service_id' && consultation) {
                                selectedFee = selected;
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
                              labels[f.key] = selectionLabel(
                                selected,
                                source: f.source,
                              );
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
            DropdownMenuItem(
              value: option,
              child: Text(
                f.key == 'allergy_status'
                    ? staffValue(f.key, option)
                    : humanLabel(option),
              ),
            ),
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
                  if (command == 'review_result' &&
                      f.key == 'action' &&
                      values[f.key] != v) {
                    values['followup_owner_id'] = null;
                    labels.remove('followup_owner_id');
                    controllers['due_at']?.clear();
                    rejectedEdits.remove('due_at');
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
            : f.kind == 'date' || f.kind == 'datetime'
            ? IconButton(
                tooltip: 'Choose ${f.label}',
                onPressed: saving || restoringDraft ? null : () => _pickDate(f),
                icon: const Icon(Icons.calendar_month_outlined),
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
    if (saving ||
        restoringDraft ||
        waitingForDraft ||
        identityBlocked ||
        !reviewReady ||
        needsEncounter) {
      return;
    }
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
      if (command == 'assign_nurse')
        'expected_nurse_id': widget.record!.values['nurse_id'],
      if (command == 'collect_specimen')
        'expected_rejected_specimen_id':
            widget.record!.values['rejected_specimen_id'],
      if (command == 'issue_invoice') ...{
        'draft_revision': reviewedInvoice!.values['draft_revision'],
        'reviewed_total': reviewedInvoice!.text('total'),
      },
      if (command == 'add_charge') ...{
        'expected_price': widget.record!.text('unit_price'),
        'tariff_version': widget.record!.values['tariff_version'],
      },
      if (consultation && selectedFee != null) ...{
        'expected_price': selectedFee!.text('price'),
        'tariff_version': selectedFee!.values['tariff_version'],
      },
      if (command == 'request_correction') ...{
        'invoice_id': widget.record!.text('invoice_id'),
        'payment_id': widget.record!.text('payment_id'),
      },
      if (command == 'verify_result')
        'review_revision': int.parse(reviewReport!.text('review_revision')),
      if (widget.record?.values.containsKey('revision') == true)
        'revision': widget.record!.values['revision'],
      if (command == 'reassign' &&
          widget.record?.values['unassigned_emergency'] == true)
        'assignment_only': true,
      if (widget.action.edge && widget.record != null)
        'staff_id': widget.record!.id,
      ...values,
      if (widget.action.command == 'save_note' && !requestingRecipient)
        'recipient_id': null,
      // The service on an existing billable nursing task is read-only.
      // Never take a hidden service from a recovered draft for another type.
      if (isOrderItem && !const ['lab', 'procedure'].contains(orderType))
        'service_id': widget.record?.values['service_id'],
      if (isOrderItem && orderType == 'procedure') 'quantity': 1,
      if (booking && !values.containsKey('doctor_id'))
        'doctor_id': widget.draftOwner,
      if (values.containsKey('use_current_definition'))
        'use_current_definition': values['use_current_definition'] == 'yes',
    };
    for (final field in widget.action.fields) {
      if (!controllers.containsKey(field.key) || !_visible(field.key)) continue;
      final value = controllers[field.key]!.text;
      if (command == 'edit_order_item' &&
          field.key == 'scheduled_at' &&
          value == initialFieldText(field, widget.record?.values[field.key])) {
        // Preserve the exact timestamp, including any fractional seconds.
        continue;
      }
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
    if (orderAction && !await _reviewIdentity(payload)) return;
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
        if (result is CommandSaved) widget.onSaved?.call(result, payload);
        await draft?.clear();
        if (mounted) Navigator.pop(context, true);
      case AppFailure<void>(:final message):
        setState(() {
          if (orderAction && message.contains('Patient details changed')) {
            _loadPatient(checkingVisit ?? patientContext!.id);
          }
          final staleReview =
              (command == 'verify_result' &&
                  message.contains('result changed')) ||
              (command == 'issue_invoice' && message.contains('draft changed'));
          if (staleReview) {
            requestId = _uuid();
            updatedReview = true;
            resultValues = _loadReview();
          }
          if (needsResultOwner && message.contains('eligible doctor')) {
            values['followup_owner_id'] = null;
            labels.remove('followup_owner_id');
          }
          if (['allocate_bed', 'transfer_bed'].contains(command) &&
              (message.contains('bed was just taken') ||
                  message.contains('bed is unavailable') ||
                  message.contains('available bed in'))) {
            // Let reception retry without losing the admission or committing another claim.
            replaceBed = true;
            values['bed_id'] = null;
            labels.remove('bed_id');
            selectedBed = null;
            controllers['placement_reason']?.clear();
            requestId = _uuid();
          }
          saving = false;
          error = staleReview ? null : message;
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

String handoverName(HmsRecord row, String field, String fallback) {
  final name = row.text(field).trim();
  return name.isEmpty || containsInternalKey(name) ? fallback : name;
}

const _patientPickers = {
  'patient.patients',
  'patient.encounter_board',
  'patient.awaiting_bed',
};

String _pickerTitle(String? source, HmsRecord row) =>
    _patientPickers.contains(source) ? row.patientName : row.label;

String selectionLabel(HmsRecord row, {String? source}) {
  if (_patientPickers.contains(source)) {
    return row.hasPatientIdentity
        ? '${row.patientName} / ${row.mrNumber}'
        : 'Name unavailable';
  }
  if (row.label == 'Name unavailable') return row.label;
  if (row.text('location').isNotEmpty) {
    return '${row.label} / ${row.text('location')}';
  }
  final mr = row.mrNumber;
  return mr.isEmpty || row.label.contains(mr)
      ? row.label
      : '${row.label} / $mr';
}

String pickerSummary(String source, HmsRecord row) {
  final person = source == 'patient.patients';
  final visit = source == 'patient.encounter_board';
  final admission = source == 'patient.awaiting_bed';
  final title = _pickerTitle(source, row);
  final fields = person
      ? ['mr_number', 'gender', 'date_of_birth']
      : visit
      ? ['mr_number', 'department_name', 'type', 'status']
      : admission
      ? [
          'mr_number',
          'department_name',
          'expected_ward_type',
          'admission_urgency',
        ]
      : [
          'location',
          'capacity_label',
          'code',
          'full_name',
          'mr_number',
          'specialization',
          'barcode',
          'order_type',
          'type',
          if (!setupSource(source)) 'status',
          'department_name',
          'expected_ward_type',
          'admission_urgency',
          'category',
        ];
  final parts = <String>[];
  void add(String value) {
    if (value.isNotEmpty &&
        !containsInternalKey(value) &&
        !title.contains(value) &&
        !parts.contains(value)) {
      parts.add(value);
    }
  }

  for (final key in fields) {
    add(careValue(key, row.text(key)));
  }
  if (admission) {
    final approval = row.text('approved_at');
    final start = row.text('started_at');
    if (DateTime.tryParse(approval) != null) {
      add('Approved ${localTime(approval)} Karachi');
    } else if (DateTime.tryParse(start) != null) {
      add('Visit ${localTime(start)} Karachi');
    }
  } else if (!person) {
    if (row.text('type') != 'ipd' &&
        row.text('token_number').isNotEmpty &&
        !title.contains('Token ')) {
      add("Token ${row.text('token_number')}");
    }
    for (final key in ['started_at', 'scheduled_at']) {
      final time = row.text(key);
      if (DateTime.tryParse(time) != null) {
        add(
          "${key == 'started_at' ? 'Visit' : 'Scheduled'} ${localTime(time)} Karachi",
        );
      }
    }
    if (row.text('price').isNotEmpty) add(pkr(row.text('price')));
    add(row.text('pricing'));
    if (row.text('due').isNotEmpty) add("Due ${pkr(row.text('due'))}");
  }
  return parts.join(' / ');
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
    insetPadding: const EdgeInsets.all(12),
    contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    title: MediaQuery.viewInsetsOf(context).bottom > 0
        ? null
        : Text('Choose ${widget.title.toLowerCase()}'),
    content: SizedBox(
      width: 500,
      height: setupSource(widget.source)
          ? min(400.0, 116.0 + max(1, records.length) * 80)
          : 400,
      child: Column(
        children: [
          TextField(
            maxLength: 250,
            decoration: InputDecoration(
              counterText: '',
              labelText: 'Search all records',
              prefixIcon: MediaQuery.textScalerOf(context).scale(16) > 18
                  ? null
                  : const Icon(Icons.search),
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
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    title: Text(_pickerTitle(widget.source, record)),
                    subtitle: Text(pickerSummary(widget.source, record)),
                    onTap:
                        record.label == 'Name unavailable' ||
                            ((_patientPickers.contains(widget.source) ||
                                    widget.source ==
                                        'clinical.draft_order_choices') &&
                                !record.hasPatientIdentity)
                        ? null
                        : () => Navigator.pop(context, record),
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
