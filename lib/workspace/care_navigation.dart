part of 'workspace_shell.dart';

/// Shortcuts always use the original role's field definitions and commands.
extension _CareNavigation on _WorkspaceShellState {
  List<WorkAction> _shortcuts(HmsRecord row) {
    final active =
        ['open', 'admitted'].contains(row.text('status')) &&
        row.text('queue_status') != 'no_show';
    final clinical = role == UserRole.nurse || role == UserRole.doctor;
    final mine = row.text('doctor_id') == widget.profile.id;
    return [
      if (page.table == 'notification_board' &&
          row.text('work_id').isNotEmpty &&
          _workLabels.containsKey(row.text('work_type')))
        WorkAction(
          _workLabels[row.text('work_type')]!,
          'open_notice',
          row: true,
        ),
      if (page.table == 'patients') ...[
        if (role == UserRole.receptionist) ...const [
          WorkAction('Start visit', 'visit_here', row: true),
          WorkAction('Book appointment', 'book_here', row: true),
        ],
        if (role == UserRole.nurse)
          const WorkAction('Start emergency visit', 'visit_here', row: true),
      ],
      if (page.table == 'bed_board' &&
          role == UserRole.receptionist &&
          row.values['can_allocate'] == true)
        const WorkAction('Allocate this bed', 'bed_here', row: true),
      if (page.table == 'awaiting_bed' && role == UserRole.receptionist)
        const WorkAction('Choose a bed', 'place_admission', row: true),
      if (page.table == 'encounter_board' && active) ...[
        if (role == UserRole.receptionist &&
            row.values['unassigned_emergency'] == true)
          const WorkAction(
            'Assign doctor',
            'reassign',
            schema: 'patient',
            row: true,
            fields: [doctorField, reasonField],
          ),
        if (clinical) ...[
          if (row.values['allergy_pending'] == true ||
              row.values['allergy_review'] == true) ...const [
            WorkAction('Record allergy details', 'allergy_here', row: true),
            WorkAction('Review allergy status', 'review_here', row: true),
          ],
          if (role == UserRole.nurse)
            const WorkAction('Record observations', 'triage_here', row: true),
          if (role == UserRole.doctor &&
              mine &&
              row.text('status') == 'open' &&
              row.text('queue_status') == 'in_consultation')
            const WorkAction('Open consultation', 'resume_visit', row: true),
          if (role == UserRole.doctor && mine) ...const [
            WorkAction('Write note', 'note_here', row: true),
            WorkAction('Create order', 'order_here', row: true),
          ],
        ],
      ],
      if (page.table == 'order_directory' &&
          row.text('status') == 'draft' &&
          row.text('ordered_by') == widget.profile.id)
        const WorkAction('Continue draft', 'resume_draft', row: true),
    ];
  }

  WorkAction? _primary(HmsRecord row) {
    final shortcuts = _shortcuts(row);
    final candidates = page.actions.where(
      (a) =>
          !(SupabaseConfig.practice && a.edge) &&
          canShowAction(
            a,
            row,
            role,
            widget.profile.id,
            invoiceStatus: row.text('invoice_status'),
          ),
    );
    for (final command in [
      'open_notice',
      'accept_result_work',
      'complete_result_work',
      'link_repeat_order',
      'assign_result_work',
      'review_result',
      'open_report',
      'collect_specimen',
      'receive_specimen',
      'verify_result',
      'release_result',
      'accept_handover',
      'reassign',
      'visit_here',
      'bed_here',
      'place_admission',
      'resume_draft',
      'resume_invoice',
      'add_charge',
      'review_bed_day',
      'request_correction',
      'approve_billing',
      'reconcile_dose',
      'accept_nursing_work',
      'assign_nurse',
      'resume_visit',
      'start_consultation',
      'call',
      'check_in',
      'book_follow_up',
      'accept_consult',
      'reply_consult',
      'complete_procedure',
      'complete_task',
      'record_scheduled_dose',
      'recall',
      'allergy_here',
      'triage_here',
      'note_here',
      'reschedule_appointment',
      'sign_note',
      'open_document',
      'update_profile',
      'update_doctor',
      'save_department',
      'update_service',
      'save_ward',
      'save_room',
      'save_bed',
      'set_nurse_ward',
      'occupy_bed',
      'release_bed',
      'allocate_payment',
      'print',
    ]) {
      for (final action in [...shortcuts, ...candidates]) {
        if (action.command != command) continue;
        if (command == 'assign_result_work' &&
            row.text('status') != 'needs_assignment') {
          continue;
        }
        if (command == 'reassign' &&
            row.values['unassigned_emergency'] != true) {
          continue;
        }
        if (command == 'assign_nurse' && row.values['needs_nurse'] != true) {
          continue;
        }
        if (command == 'reschedule_appointment' &&
            row.values['needs_review'] != true) {
          continue;
        }
        return action;
      }
    }
    return null;
  }

  void _notice(String text) {
    if (!mounted || _leaving) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<HmsRecord?> _find(
    String schema,
    String table,
    String id, {
    String field = 'id',
  }) async {
    final read = await widget.gateway.list(schema, table, filters: {field: id});
    if (!mounted || _leaving) return null;
    if (read is AppSuccess<List<HmsRecord>> && read.data.length == 1) {
      return read.data.single;
    }
    _notice(
      'This record is no longer available here. Refresh the list before continuing.',
    );
    return null;
  }

  Future<void> _runCareForm(WorkAction action, HmsRecord? record) async {
    final command = action.command;
    if (command == 'resume_invoice' && !widget.preview) {
      await _invoiceSteps(record!.id);
      return;
    }
    if (command == 'review_bed_day' && !widget.preview) {
      await _bedDay(record!);
      return;
    }
    if (command == 'resume_draft') {
      await _draftSteps(record!.id);
      return;
    }
    final shortcut = switch (command) {
      'visit_here' => (
        role == UserRole.nurse
            ? pages.firstWhere((p) => p.table == 'patients')
            : visitPage,
        'create_encounter',
        'patient_id',
      ),
      'book_here' => (appointmentsPage, 'book_appointment', 'patient_id'),
      'order_here' => (ordersPage, 'create_order', 'encounter_id'),
      'note_here' => (notesPage(false), 'save_note', 'encounter_id'),
      'triage_here' => (vitalsPage, 'record_vitals', 'encounter_id'),
      'allergy_here' => (allergiesPage, 'record_allergy', 'encounter_id'),
      'review_here' => (allergiesPage, 'set_allergy_status', 'encounter_id'),
      'bed_here' => (allocationsPage, 'allocate_bed', 'bed_id'),
      'place_admission' => (allocationsPage, 'allocate_bed', 'encounter_id'),
      _ => null,
    };
    if (shortcut != null) {
      final (source, operation, key) = shortcut;
      await _editCare(
        source.actions.firstWhere((a) => a.command == operation),
        schema: source.schema,
        pin: (key, record!),
      );
      return;
    }
    final schema = action.schema ?? page.schema;
    if (!widget.preview && record != null) {
      if ([
            'complete_visit',
            'approve_admission',
            'discharge',
          ].contains(command) &&
          !await _readyToClose(action, record)) {
        return;
      }
      if (['update_service', 'update_doctor'].contains(command) &&
          !await _bookingImpact(command, record)) {
        return;
      }
    }
    if (mounted && !_leaving) {
      await _editCare(action, schema: schema, record: record);
    }
  }

  Future<bool> _editCare(
    WorkAction action, {
    required String schema,
    HmsRecord? record,
    (String, HmsRecord)? pin,
    bool continueFlow = true,
    bool documentationException = false,
  }) async {
    if (!mounted || _leaving) return false;
    CommandSaved? receipt;
    Map<String, dynamic> data = const {};
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => WorkflowForm(
        action: action,
        record: record,
        pinned: pin,
        documentationException: documentationException,
        controller: controller,
        draftOwner: widget.profile.id,
        staffDepartment: widget.profile.departmentId,
        role: role,
        schema: action.schema ?? schema,
        preview: widget.preview,
        onSaved: (saved, submitted) {
          receipt = saved;
          data = submitted;
        },
      ),
    );
    if (result != true || !mounted || _leaving) return false;
    controller.labels.clear();
    final saved = receipt;
    if (saved?.resumedDraft == true) {
      _notice('Existing draft resumed.');
    } else if (saved?.existingTicket != true &&
        !(doctorQueue &&
            const {'call', 'start_consultation'}.contains(action.command))) {
      _notice(switch (action.command) {
        'call' =>
          'Patient called. The assigned doctor can start the consultation.',
        'complete_visit' => 'Visit completed.',
        'save_note' => 'Draft saved. Review and sign it when ready.',
        'sign_note' => 'Note signed.',
        'request_split' || 'request_correction' =>
          'Request sent to Billing Approvals for a different staff member.',
        'approve_billing' =>
          'Request approved. The billing records have been updated.',
        'issue_invoice' => 'Invoice issued.',
        'complete_procedure' =>
          'Procedure completed. One charge is ready for billing.',
        _ => '${action.label} saved.',
      });
    }
    final moveToCalled =
        doctorQueue &&
        action.command == 'call' &&
        selectedFilter == 'Waiting list' &&
        focusedWork == null;
    if (moveToCalled) selectedFilter = 'Called';
    await _load(reset: moveToCalled);
    if (!mounted || _leaving || saved == null || !continueFlow) return true;
    if (action.command == 'save_note' &&
        doctorQueue &&
        pin?.$1 == 'encounter_id' &&
        currentConsultation?.id == pin?.$2.id) {
      final note = await _find('clinical', 'note_board', saved.id);
      final sign = notesPage(false).actions
          .firstWhere((a) => a.command == 'sign_note');
      if (mounted &&
          !_leaving &&
          doctorQueue &&
          note != null &&
          note.id == saved.id &&
          note.text('encounter_id') == pin!.$2.id &&
          note.hasPatientIdentity &&
          note.mrNumber == pin.$2.mrNumber &&
          canShowAction(sign, note, role, widget.profile.id)) {
        await _editCare(sign, schema: 'clinical', record: note);
      }
    } else if (action.command == 'create_invoice') {
      await _invoiceSteps(saved.id);
    } else if (action.command == 'approve_billing' &&
        record?.text('kind') == 'split') {
      await _invoiceSteps(saved.id);
    } else if (saved.existingTicket) {
      final ticket = await _find('patient', 'encounter_board', saved.id);
      if (ticket == null || !mounted) return true;
      final open = await _choose(
        'Active ticket found',
        ticket,
        'This patient already has a ticket for the same doctor today. No queue or booking was changed.',
        const {'open': 'Open visit'},
      );
      if (open == 'open' && mounted) {
        final index = pages.indexWhere((p) => p.table == 'encounter_board');
        if (index >= 0) _select(index);
        await _act(
          const WorkAction('View details', 'details', row: true),
          ticket,
        );
      }
    } else if (action.command == 'accept_nursing_work') {
      final visit = await _find('patient', 'encounter_board', saved.id);
      if (visit == null || !mounted) return true;
      final step = await _choose(
        'Outpatient assigned to you',
        visit,
        'Review this patient’s signed nursing work and scheduled doses.',
        const {
          'nursing_tasks': 'Nursing tasks',
          'scheduled_doses': 'Medication round',
        },
      );
      if (step != null && mounted) {
        final index = pages.indexWhere((p) => p.table == step);
        if (index >= 0) _select(index, forVisit: visit);
      }
    } else if (action.command == 'register_patient') {
      final patient = await _find('patient', 'patients', saved.id);
      if (patient == null || !mounted) return true;
      final step = await _choose(
        'Patient registered',
        patient,
        'The patient has a medical record. What would you like to do next?',
        {
          'visit_here': role == UserRole.nurse
              ? 'Start emergency visit'
              : 'Start visit',
          if (role == UserRole.receptionist) 'book_here': 'Book appointment',
        },
      );
      if (step != null && mounted) {
        await _runCareForm(WorkAction('', step), patient);
      }
    } else if (['create_order', 'amend_order'].contains(action.command)) {
      await _draftSteps(saved.id);
    } else if ([
      'add_order_item',
      'edit_order_item',
      'configure_schedule',
    ].contains(action.command)) {
      final id = data['order_id'] ?? record?.values['order_id'];
      if (id is String) await _draftSteps(id);
    } else if (action.command == 'complete_visit' &&
        data['disposition'] == 'follow_up') {
      final request = await _find(
        'patient',
        'follow_up_board',
        saved.id,
        field: 'encounter_id',
      );
      if (request == null || !mounted) return true;
      final step = await _choose(
        'Follow-up requested',
        request,
        'Reception can now arrange this return. A failed booking leaves the request open.',
        const {'book': 'Book now'},
        done: 'Leave with reception',
      );
      if (step == 'book') {
        await _editCare(
          followUpPage(reception: false).actions.first,
          schema: 'patient',
          record: request,
        );
      }
    } else if (action.command == 'create_encounter' &&
        data['type'] == 'emergency' &&
        data['doctor_id'] == null) {
      final visit = await _find('patient', 'encounter_board', saved.id);
      if (visit == null || !mounted) return true;
      final step = await _choose(
        'Emergency visit started',
        visit,
        'The visit is on the unassigned emergency list. Reception can assign an available doctor.',
        {
          if (role == UserRole.receptionist) 'assign': 'Assign doctor',
          if (role == UserRole.nurse) 'triage_here': 'Record observations',
        },
      );
      if (step == 'assign' && mounted) {
        await _editCare(
          const WorkAction(
            'Assign doctor',
            'reassign',
            fields: [doctorField, reasonField],
          ),
          schema: 'patient',
          record: visit,
        );
      } else if (step == 'triage_here' && mounted) {
        await _runCareForm(WorkAction('', step!), visit);
      }
    }
    return true;
  }

  Future<String?> _choose(
    String title,
    HmsRecord row,
    String message,
    Map<String, String> options, {
    String done = 'Done',
  }) {
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PatientBanner(row),
              Text(message),
              const SizedBox(height: 12),
              for (final option in options.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FilledButton.tonal(
                    onPressed: () => Navigator.pop(dialog, option.key),
                    child: Text(option.value),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(done)),
        ],
      ),
    );
  }

  Future<void> _draftSteps(String id) async {
    while (mounted && !_leaving) {
      final order = await _find('clinical', 'order_directory', id);
      if (order == null ||
          !mounted ||
          order.text('status') != 'draft' ||
          order.text('ordered_by') != widget.profile.id) {
        return;
      }
      final list = await loadReviewRows(
        widget.gateway,
        'clinical',
        'item_board',
        {'order_id': id},
      );
      if (!mounted || _leaving) return;
      if (list is AppFailure<List<HmsRecord>>) {
        _notice(list.message);
        return;
      }
      final items = (list as AppSuccess<List<HmsRecord>>).data;
      final missing = items.any(
        (i) =>
            i.text('order_type') == 'medication' && i.text('starts_at').isEmpty,
      );
      final step = await showDialog<(String, HmsRecord?)>(
        context: context,
        builder: (dialog) => AlertDialog(
          insetPadding: const EdgeInsets.all(16),
          title: Text('${humanLabel(order.text('order_type'))} draft'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PatientBanner(order),
                  Text(
                    'Started ${localTime(order.text('created_at'))} · Karachi',
                  ),
                  if (items.isEmpty)
                    const Text('Add the first item to this order.'),
                  for (final item in items)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final key in [
                              'service_name',
                              'medication_name',
                              'dose',
                              'route',
                              'frequency',
                              'instructions',
                              'scheduled_at',
                              'starts_at',
                              'ends_at',
                            ])
                              if (item.text(key).isNotEmpty)
                                Text(
                                  '${careFieldLabel(key)}   ${careValue(key, item.text(key))}',
                                ),
                            Wrap(
                              children: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog, (
                                    'edit_order_item',
                                    item,
                                  )),
                                  child: const Text('Edit item'),
                                ),
                                if (item.text('order_type') == 'medication')
                                  TextButton(
                                    onPressed: () => Navigator.pop(dialog, (
                                      'configure_schedule',
                                      item,
                                    )),
                                    child: Text(
                                      item.text('starts_at').isEmpty
                                          ? 'Set schedule'
                                          : 'Edit schedule',
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        Navigator.pop(dialog, ('add_order_item', null)),
                    icon: const Icon(Icons.add),
                    label: const Text('Add item'),
                  ),
                  const SizedBox(height: 8),
                  if (missing)
                    const Text(
                      'Set a schedule for each medication before signing.',
                      style: TextStyle(color: Color(0xff904000)),
                    ),
                  FilledButton(
                    onPressed: items.isEmpty || missing
                        ? null
                        : () => Navigator.pop(dialog, ('sign_order', null)),
                    child: const Text('Review and sign'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Resume later'),
            ),
          ],
        ),
      );
      if (step == null || !mounted || _leaving) return;
      final sign = step.$1 == 'sign_order';
      final action = (sign ? ordersPage : itemsPage).actions.firstWhere(
        (a) => a.command == step.$1,
      );
      final saved = await _editCare(
        action,
        schema: 'clinical',
        record: sign ? order : step.$2,
        pin: step.$1 == 'add_order_item' ? ('order_id', order) : null,
        continueFlow: false,
      );
      if (sign && saved) return;
    }
  }

  Future<bool> _bookingImpact(String command, HmsRecord row) async {
    final key = command == 'update_doctor' ? 'doctor_id' : 'service_id';
    final data = await loadReviewRows(
      widget.gateway,
      'patient',
      'booking_impact',
      {key: row.id},
    );
    if (!mounted || _leaving) return false;
    if (data is AppFailure<List<HmsRecord>>) {
      _notice(data.message);
      return false;
    }
    final slots = (data as AppSuccess<List<HmsRecord>>).data;
    if (slots.isEmpty) return true;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Scheduled appointments'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${slots.length} scheduled for ${row.label}. If availability changes, reception can review these bookings in Appointments.',
              ),
              const SizedBox(height: 12),
              for (final slot in slots)
                Text('${localTime(slot.text('scheduled_at'))} · Karachi'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    return confirm == true;
  }

  Future<bool> _readyToClose(WorkAction action, HmsRecord visit) async {
    if (action.command == 'approve_admission') {
      final current = await widget.gateway.list(
        'patient',
        'encounter_board',
        filters: {
          'patient_id': visit.text('patient_id'),
          'status': 'admitted',
          'type': 'ipd',
        },
      );
      if (!mounted || _leaving) return false;
      if (current is AppFailure<List<HmsRecord>>) {
        _notice(current.message);
        return false;
      }
      final stays = (current as AppSuccess<List<HmsRecord>>).data;
      if (stays.isNotEmpty) {
        final selected = await _choose(
          'Existing admission',
          stays.first,
          'Review this stay or arrange a bed transfer with reception.',
          const {'view': 'Open current stay'},
        );
        if (mounted && selected == 'view') {
          await _act(const WorkAction('View details', 'details'), stays.first);
        }
        return false;
      }
    }
    final pending = await loadReviewRows(
      widget.gateway,
      'clinical',
      'transition_review',
      {'encounter_id': visit.id},
    );
    if (!mounted || _leaving) return false;
    if (pending is AppFailure<List<HmsRecord>>) {
      _notice(pending.message);
      return false;
    }
    final entries = (pending as AppSuccess<List<HmsRecord>>).data;
    final work = entries.where((row) => row.text('kind') != 'documentation');
    if (work.isEmpty) {
      if (entries.isEmpty) return true;
      final decision = await _choose(
        'Visit note needed',
        visit,
        'Write and sign a consultation or progress note. Use an exception only when permitted. The reason is stored in the visit history.',
        const {'note': 'Write note', 'exception': 'Document an exception'},
        done: 'Back to visit',
      );
      if (!mounted || _leaving) return false;
      if (decision == 'note') {
        await _runCareForm(const WorkAction('Write note', 'note_here'), visit);
      } else if (decision == 'exception') {
        await _editCare(
          action,
          schema: action.schema ?? page.schema,
          record: visit,
          documentationException: true,
        );
      }
      return false;
    }
    final selected = await showDialog<HmsRecord>(
      context: context,
      builder: (dialog) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: const Text('Resolve unfinished work'),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                PatientBanner(visit),
                const Text(
                  'Review each item with its owner. This visit stays open until the work is resolved.',
                ),
                for (final entry in work)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "${humanLabel(entry.text('subject'))} · ${humanLabel(entry.text('status'))}",
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            entry.text('owner_name').isEmpty
                                ? 'Review with the original author'
                                : entry.text('owner_name'),
                          ),
                          if (entry.text('description').isNotEmpty)
                            Text(entry.text('description')),
                          if (entry.text('owner_id') == widget.profile.id)
                            TextButton(
                              onPressed: () => Navigator.pop(dialog, entry),
                              child: Text(switch (entry.text('kind')) {
                                'note' => 'Review and sign',
                                'dose' => 'Review outcome',
                                'consult' => 'Open consult requests',
                                _ =>
                                  entry.text('status') == 'draft'
                                      ? 'Review draft'
                                      : 'Review stop decision',
                              }),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Back to visit'),
          ),
        ],
      ),
    );
    if (!mounted || selected == null || _leaving) return false;
    final kind = selected.text('kind');
    if (kind == 'consult') {
      _select(
        pages.indexWhere((p) => p.table == 'consult_board'),
        forVisit: visit,
      );
    } else if (kind == 'order' && selected.text('status') == 'draft') {
      await _draftSteps(selected.id);
    } else {
      final (source, command) = switch (kind) {
        'note' => (notesPage(false), 'sign_note'),
        'dose' => (doseReviewsPage, 'reconcile_dose'),
        _ => (ordersPage, 'stop_order'),
      };
      final record = await _find('clinical', source.table, selected.id);
      final step = source.actions.firstWhere((a) => a.command == command);
      if (mounted &&
          record != null &&
          canShowAction(step, record, role, widget.profile.id)) {
        await _editCare(step, schema: 'clinical', record: record);
      }
    }
    return false;
  }
}
