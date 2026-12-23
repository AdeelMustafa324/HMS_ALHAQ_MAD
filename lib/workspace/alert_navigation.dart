part of 'workspace_shell.dart';

/// The server supplies an event type and a scoped reference, never an arbitrary
/// route. Resolve them under the signed-in role again immediately before use.
const _workLabels = {
  'placement': 'Allocate bed',
  'assignment': 'Assign nurse',
  'ward': 'Open ward',
  'handover': 'Open handover',
  'consult': 'Open consultation',
  'report': 'Open report',
  'result_work': 'Open follow-up',
  'recollection': 'Recollect specimen',
  'follow_up': 'Open booking request',
  'dose': 'Open dose review',
  'message': 'Open message',
};

extension _AlertNavigation on _WorkspaceShellState {
  int get _notifications =>
      pages.indexWhere((p) => p.table == 'notification_board');

  Widget _alertStrip() {
    final urgent = critical > 0;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final staleText = keyboard
        ? 'Refresh failed'
        : 'Last known count, refresh failed';
    final tight =
        MediaQuery.sizeOf(context).width < 400 &&
        (alertsStale || MediaQuery.textScalerOf(context).scale(14) > 17);
    final color = urgent ? const Color(0xff932035) : const Color(0xff824606);
    return Semantics(
      liveRegion: true,
      child: Material(
        color: urgent ? const Color(0xffffe8ec) : const Color(0xfffff2df),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: urgent
                    ? _openCritical
                    : () => _readAlerts(++alertGeneration),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      if (!tight) ...[
                        Icon(
                          urgent
                              ? Icons.warning_amber_rounded
                              : Icons.cloud_off_outlined,
                          color: color,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          urgent
                              ? 'Critical pending · $critical${alertsStale ? '\n$staleText' : ''}'
                              : 'Alert count unavailable',
                          style: TextStyle(
                            fontSize: tight && keyboard ? 12 : null,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                      if (urgent && !tight)
                        Icon(Icons.chevron_right, color: color),
                    ],
                  ),
                ),
              ),
            ),
            if (alertsStale)
              IconButton(
                tooltip: 'Retry alert count',
                onPressed: () => _readAlerts(++alertGeneration),
                icon: Icon(Icons.refresh, color: color),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCritical() async {
    // Bypass any search term, paging or normal unread filter.
    if (_notifications < 0 || _leaving) return;
    await _select(_notifications, filter: 'Critical pending');
    if (!mounted ||
        _leaving ||
        selected != _notifications ||
        selectedFilter != 'Critical pending' ||
        controller.error != null ||
        controller.rows.length != 1) {
      return;
    }
    final alert = controller.rows.single;
    if (alert.values['critical_pending'] != true) return;
    final actions = [
      ..._shortcuts(alert),
      ...notificationsPage.actions.where(
        (a) => canShowAction(a, alert, role, widget.profile.id),
      ),
    ];
    final selectedAction = await showDialog<WorkAction>(
      context: context,
      builder: (dialog) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        title: const Text('Critical alert'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (alert.text('full_name').isNotEmpty)
                PatientBanner(alert, compact: true),
              CareSummary('acknowledge_notification', alert),
              for (final action in actions)
                OutlinedButton(
                  onPressed: () => Navigator.pop(dialog, action),
                  child: Text(action.label),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (selectedAction != null && mounted && !_leaving) {
      await _act(selectedAction, alert);
    }
  }

  Future<HmsRecord?> _currentAlert(HmsRecord previous) async {
    final alert = await _find('common', 'notification_board', previous.id);
    if (!mounted || _leaving || page.table != 'notification_board') return null;
    if (alert == null ||
        alert.text('task_state') != previous.text('task_state') ||
        alert.text('work_id') != previous.text('work_id') ||
        alert.text('work_type') != previous.text('work_type') ||
        alert.values['critical_pending'] !=
            previous.values['critical_pending']) {
      await _load();
      _notice(
        alert == null
            ? 'This notice is unavailable.'
            : alert.text('task_status').isEmpty
            ? 'This notice changed. Review the latest list.'
            : '${alert.text('task_status')}. The list has been refreshed.',
      );
      return null;
    }
    return alert;
  }

  Future<void> _openWork(HmsRecord alert, {bool review = false}) async {
    final kind = alert.text('work_type'), id = alert.text('work_id');
    if (id.isEmpty || !_workLabels.containsKey(kind)) return;
    if (kind == 'report' && !review) {
      await showLabReport(
        context,
        widget.gateway,
        id,
        encounterId: alert.text('encounter_id'),
      );
      return;
    }
    final destination = switch (kind) {
      'report' => 'result_inbox',
      'handover' => 'note_board',
      'placement' => 'awaiting_bed',
      'assignment' => 'encounter_board',
      'ward' => 'wards',
      'consult' => 'consult_board',
      'follow_up' => 'follow_up_board',
      'dose' => 'dose_review_board',
      'message' => 'staff_messages',
      'result_work' => 'result_worklist',
      'recollection' => 'pending_orders',
      _ => '',
    };
    final index = pages.indexWhere((p) => p.table == destination);
    if (index < 0) {
      _notice('Switch to the responsible staff role to open this work.');
      return;
    }
    final target = pages[index];
    final row = await _find(target.schema, target.table, id);
    if (!mounted || _leaving || page.table != 'notification_board') return;
    if (row == null ||
        row.id != id ||
        (alert.text('encounter_id').isNotEmpty &&
            (['assignment', 'placement'].contains(kind)
                    ? row.id
                    : row.text('encounter_id')) !=
                alert.text('encounter_id'))) {
      await _load();
      _notice('This work is no longer available. Review the latest list.');
      return;
    }
    if (kind == 'placement') {
      await _runCareForm(
        const WorkAction('Allocate bed', 'place_admission'),
        row,
      );
      return;
    }
    final command = switch (kind) {
      'report' => 'review_result',
      'assignment' => 'assign_nurse',
      'handover' => 'accept_handover',
      'recollection' => 'collect_specimen',
      _ => null,
    };
    if (command == null) {
      _select(index, workId: id);
      return;
    }
    final action = target.actions
        .where((a) => a.command == command)
        .firstOrNull;
    if (action == null ||
        !canShowAction(action, row, role, widget.profile.id) ||
        (kind == 'assignment' && row.values['needs_nurse'] != true) ||
        (kind == 'recollection' &&
            row.values['recollection_required'] != true)) {
      await _load();
      _notice('No further action is available for this notice.');
      return;
    }
    await _editCare(action, schema: target.schema, record: row);
  }
}
