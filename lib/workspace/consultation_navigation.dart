part of 'workspace_shell.dart';

/// This lookup deliberately ignores the visible queue, paging and search. A
/// different visit can be open even when a search returns exactly one patient.
extension _ConsultationNavigation on _WorkspaceShellState {
  Future<void> _refreshConsultation() async {
    final request = ++consultationRequest;
    final result = await widget.gateway.list(
      'patient',
      'encounter_board',
      filters: {
        'doctor_id': widget.profile.id,
        'queue_status': 'in_consultation',
        'status': 'open',
      },
    );
    if (!mounted ||
        _leaving ||
        !doctorQueue ||
        request != consultationRequest) {
      return;
    }
    final rows = result is AppSuccess<List<HmsRecord>> ? result.data : null;
    final row = rows?.length == 1 ? rows!.single : null;
    final valid =
        row != null &&
        _myOpenVisit(row) &&
        row.text('queue_status') == 'in_consultation';
    currentConsultation = valid ? row : null;
    consultationUnavailable = rows == null || (rows.isNotEmpty && !valid);
    _changed();
  }

  bool _myOpenVisit(HmsRecord visit) =>
      visit.id.isNotEmpty &&
      visit.hasPatientIdentity &&
      visit.text('status') == 'open' &&
      visit.text('doctor_id') == widget.profile.id;

  bool _sameVisit(HmsRecord previous, HmsRecord now) =>
      _myOpenVisit(now) &&
      previous.id == now.id &&
      previous.mrNumber == now.mrNumber &&
      previous.text('patient_id') == now.text('patient_id');

  bool _stillOnQueue(int selection) =>
      mounted && !_leaving && doctorQueue && selectionGeneration == selection;

  Future<void> _doctorStep(WorkAction action, HmsRecord selected) async {
    if (checkingConsultation || !_myOpenVisit(selected)) return;
    final selection = selectionGeneration;
    FocusManager.instance.primaryFocus?.unfocus();
    checkingConsultation = true;
    _changed();
    try {
      // Keep both confirmations tied to the chosen encounter, even if it
      // moves out of the Waiting filter immediately after the call.
      if (action.command == 'call') {
        final visit = await _find('patient', 'encounter_board', selected.id);
        if (!_stillOnQueue(selection) || visit == null) return;
        if (!_sameVisit(selected, visit) ||
            visit.text('queue_status') != 'waiting') {
          await _queueChanged();
          return;
        }
        if (!await _editCare(action, schema: 'patient', record: visit) ||
            !_stillOnQueue(selection)) {
          return;
        }
      }
      await _refreshConsultation();
      if (!_stillOnQueue(selection)) return;
      if (consultationUnavailable) {
        _notice(
          'Could not check your current consultation. Refresh before continuing.',
        );
        return;
      }
      final current = currentConsultation;
      if (current != null) {
        if (!_sameVisit(selected, current)) {
          if (action.command == 'resume_visit' || current.id == selected.id) {
            await _queueChanged();
            return;
          }
          final decision = await _choose(
            'One consultation is open',
            current,
            'This is your current patient. Finish this visit before starting another. The next patient stays in the Called list.',
            const {'resume': 'Resume current visit'},
            done: 'Back to queue',
          );
          if (decision != 'resume' || !_stillOnQueue(selection)) return;
        }
        await _consultationSheet(current);
        return;
      }
      if (action.command == 'resume_visit') {
        await _queueChanged();
        return;
      }
      final called = await _find('patient', 'encounter_board', selected.id);
      if (!_stillOnQueue(selection) || called == null) return;
      if (!_sameVisit(selected, called) ||
          called.text('queue_status') != 'called') {
        await _queueChanged();
        return;
      }
      final start = page.actions.firstWhere(
        (a) => a.command == 'start_consultation',
      );
      final saved = await _editCare(start, schema: 'patient', record: called);
      if (!_stillOnQueue(selection)) return;
      if (!saved) {
        // A second session may have started a visit during confirmation.
        await _refreshConsultation();
        return;
      }
      final started = currentConsultation;
      if (started == null || !_sameVisit(selected, started)) {
        await _queueChanged();
        return;
      }
      await _consultationSheet(started, justStarted: true);
    } finally {
      checkingConsultation = false;
      if (mounted && !_leaving) _changed();
    }
  }

  Future<void> _queueChanged() async {
    _notice(
      'The visit has changed. Check the refreshed queue and patient details.',
    );
    await _load(reset: false);
  }

  Future<void> _consultationSheet(
    HmsRecord visit, {
    bool justStarted = false,
  }) async {
    final selection = selectionGeneration;
    // Use the same review as the completion form to give the right next step.
    // The form reads it again before closing, including after any other work.
    final review = await loadReviewRows(
      widget.gateway,
      'clinical',
      'transition_review',
      {'encounter_id': visit.id},
    );
    if (!mounted || !_stillOnQueue(selection)) return;
    final pending = review is AppSuccess<List<HmsRecord>> ? review.data : null;
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Colors.white,
      builder: (dialog) =>
          _VisitSheet(visit: visit, justStarted: justStarted, pending: pending),
    );
    if (!_stillOnQueue(selection) || selected == null) return;
    final current = await _find('patient', 'encounter_board', visit.id);
    if (!_stillOnQueue(selection) || current == null) return;
    if (!_sameVisit(visit, current) ||
        current.text('queue_status') != 'in_consultation') {
      await _queueChanged();
      return;
    }
    if (selected == 'note_board') {
      await _select(
        pages.indexWhere((p) => p.table == selected),
        forVisit: current,
      );
      return;
    }
    final options = [
      ..._shortcuts(current),
      ...page.actions.where(
        (a) => canShowAction(a, current, role, widget.profile.id),
      ),
      const WorkAction('Patient history', 'timeline', row: true),
    ];
    final step = options.where((a) => a.command == selected).firstOrNull;
    if (step != null) await _act(step, current);
  }

  Widget _currentVisitBar() {
    final visit = currentConsultation;
    if (consultationUnavailable) {
      return Material(
        color: const Color(0xfffff4de),
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          title: const Text('Could not check for an open consultation.'),
          trailing: IconButton(
            tooltip: 'Retry consultation lookup',
            icon: const Icon(Icons.refresh),
            onPressed: _refreshConsultation,
          ),
        ),
      );
    }
    if (visit == null) return const SizedBox.shrink();
    return Material(
      color: const Color(0xff0e3949),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap:
            checkingConsultation ||
                controller.saving ||
                controller.loading ||
                controller.error != null
            ? null
            : () => _act(
                const WorkAction('Resume', 'resume_visit', row: true),
                visit,
              ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Current consultation',
                      style: TextStyle(
                        color: Color(0xff9ce5d8),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      visit.patientName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      visit.mrNumber,
                      style: const TextStyle(
                        color: Color(0xffe0f0f4),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'Resume',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _VisitSheet extends StatelessWidget {
  const _VisitSheet({
    required this.visit,
    required this.justStarted,
    required this.pending,
  });
  final HmsRecord visit;
  final bool justStarted;
  final List<HmsRecord>? pending;

  @override
  Widget build(BuildContext context) {
    final entries = pending;
    final needsNote =
        entries?.any((item) => item.text('kind') == 'documentation') == true;
    final draft = entries?.any((item) => item.text('kind') == 'note') == true;
    final ready = entries?.isEmpty == true;
    final (step, title, symbol, tip) = switch ((ready, draft, needsNote)) {
      (true, _, _) => (
        'complete_visit',
        'Complete visit',
        Icons.task_alt,
        'No unfinished items found. Check the visit outcome before confirming.',
      ),
      (_, true, _) => (
        'note_board',
        'Notes for this visit',
        Icons.description_outlined,
        'A note is still in draft. Review the author and signature before completing this visit.',
      ),
      (_, _, true) => (
        'note_here',
        'Write note',
        Icons.edit_note,
        'Write and sign the visit note. Add any orders before completing the visit.',
      ),
      _ => (
        'note_here',
        'Write note',
        Icons.edit_note,
        entries == null
            ? 'The work check is unavailable. Complete visit will check again.'
            : 'Choose Complete visit to review unfinished work. You can return here without closing the visit.',
      ),
    };
    Widget option(String command, String title, IconData icon) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      leading: Icon(icon, color: const Color(0xff006d69)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.pop(context, command),
    );
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    justStarted
                        ? 'Consultation started'
                        : 'Current consultation',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Back to queue',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            PatientBanner(visit),
            CareFlags(visit, extra: [visit.text('priority')]),
            const SizedBox(height: 12),
            Text(tip),
            const SizedBox(height: 14),
            FilledButton.icon(
              icon: Icon(symbol),
              label: Text(title),
              onPressed: () => Navigator.pop(context, step),
            ),
            const SizedBox(height: 8),
            if (step != 'note_here')
              option('note_here', 'Write note', Icons.edit_note),
            if (step != 'note_board')
              option(
                'note_board',
                'Notes for this visit',
                Icons.description_outlined,
              ),
            option('order_here', 'Create order', Icons.post_add),
            option('timeline', 'Patient history', Icons.history),
            const Divider(),
            if (!ready)
              option('complete_visit', 'Complete visit', Icons.task_alt),
            option(
              'approve_admission',
              'Approve admission',
              Icons.bed_outlined,
            ),
          ],
        ),
      ),
    );
  }
}
