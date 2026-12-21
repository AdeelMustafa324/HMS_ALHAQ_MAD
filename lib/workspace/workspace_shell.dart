import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/supabase_config.dart';
import '../core/auth/input_rules.dart';
import '../core/auth/staff_profile.dart';
import '../core/repositories/schema_repository.dart';
import 'catalog.dart';
import 'audit_entry.dart';
import 'record_widgets.dart';
import 'history_dashboard.dart';
import 'document_controller.dart';
import 'print_target.dart' if (dart.library.js_interop) 'print_target_web.dart';
import 'document_upload_form.dart';
import 'workspace_controller.dart';
import 'workflow_form.dart';

class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({
    super.key,
    required this.profile,
    required this.onLogout,
    this.onChangePassword,
    this.gateway = const SupabaseDataGateway(),
    this.preview = false,
  });
  final StaffProfile profile;
  final VoidCallback onLogout;
  final Future<AppResult<void>> Function(String)? onChangePassword;
  final DataGateway gateway;
  final bool preview;
  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  late final WorkspaceController controller = WorkspaceController(
    widget.gateway,
  );
  late UserRole role = widget.profile.roles.first;
  int selected = 0, unread = 0;
  bool _leaving = false;
  void _logOut() {
    if (_leaving) return;
    _leaving = true;
    timer?.cancel();
    searchTimer?.cancel();
    widget.onLogout();
  }

  String search = '';
  Timer? timer, searchTimer;
  List<WorkPage> get pages => pagesFor(role);
  WorkPage get page => pages[selected];
  @override
  void initState() {
    super.initState();
    controller.addListener(_changed);
    _load();
    if (!widget.preview) {
      timer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!controller.saving && !controller.loading) {
          _load(reset: false);
        }
      });
    }
  }

  Future<void> _changePassword() async {
    String password = '', confirmation = '';
    String? error;
    bool busy = false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Change password'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  enabled: !busy,
                  obscureText: true,
                  onChanged: (v) => password = v,
                  decoration: const InputDecoration(labelText: 'New password'),
                ),
                const SizedBox(height: 12),
                TextField(
                  enabled: !busy,
                  obscureText: true,
                  onChanged: (v) => confirmation = v,
                  decoration: InputDecoration(
                    labelText: 'Confirm new password',
                    errorText: error,
                    errorMaxLines: 4,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final issue = newPasswordError(password, [
                        widget.profile.username,
                      ]);
                      if (issue != null) {
                        refresh(() => error = issue);
                        return;
                      }
                      if (password != confirmation) {
                        refresh(() => error = 'Passwords do not match');
                        return;
                      }
                      refresh(() => busy = true);
                      final result = await widget.onChangePassword!(password);
                      if (!dialog.mounted || !context.mounted) return;
                      if (result is AppFailure<void>) {
                        refresh(() {
                          busy = false;
                          error = result.message;
                        });
                      } else {
                        Navigator.pop(dialog, true);
                      }
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (mounted && ok == true) _logOut();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load({bool reset = true}) async {
    if (widget.preview) return;
    await controller.load(
      page.schema,
      page.table,
      reset: reset,
      search: search,
      columns: page.columns,
      filters: role == UserRole.laboratory && page.table == 'services'
          ? {'type': 'lab'}
          : role == UserRole.doctor && page.table == 'doctor_directory'
          ? {'id': widget.profile.id}
          : role == UserRole.doctor && page.table == 'appointment_board'
          ? {'doctor_id': widget.profile.id}
          : const {},
    );
    if (!mounted || _leaving) return;
    final alerts = await widget.gateway.list('common', 'notification_summary');
    if (mounted &&
        alerts is AppSuccess<List<HmsRecord>> &&
        alerts.data.isNotEmpty) {
      setState(
        () => unread = int.tryParse(alerts.data.first.text('unread')) ?? 0,
      );
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    searchTimer?.cancel();
    controller.removeListener(_changed);
    controller.dispose();
    super.dispose();
  }

  void _select(int index) {
    searchTimer?.cancel();
    setState(() {
      selected = index;
      search = '';
    });
    _load();
  }

  Widget _navigation({bool drawer = false}) => SafeArea(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 16, 8),
          child: Row(
            children: [
              Icon(Icons.local_hospital, color: Color(0xFF2563EB)),
              SizedBox(width: 10),
              Text(
                SupabaseConfig.practice ? 'HMS Practice' : 'AL-HAQ HMS',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 16, 20),
          child: Text(
            '${role.label} workspace',
            style: const TextStyle(color: Color(0xFF64748B)),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: pages.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: ListTile(
                selected: i == selected,
                selectedTileColor: const Color(0xFFE8F0FF),
                selectedColor: const Color(0xFF2563EB),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(pages[i].icon, size: 21),
                title: Text(
                  pages[i].title,
                  style: const TextStyle(fontSize: 14),
                ),
                onTap: () {
                  if (drawer) Navigator.pop(context);
                  _select(i);
                },
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        if (widget.onChangePassword != null && !SupabaseConfig.practice)
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Change password'),
            onTap: _changePassword,
          ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: Text(widget.preview ? 'Exit preview' : 'Log out'),
          onTap: _logOut,
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    return Scaffold(
      drawer: wide ? null : Drawer(child: _navigation(drawer: true)),
      body: Row(
        children: [
          if (wide)
            SizedBox(
              width: 280,
              child: Material(color: Colors.white, child: _navigation()),
            ),
          Expanded(
            child: Column(
              children: [
                Material(
                  color: Colors.white,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          if (!wide)
                            Builder(
                              builder: (context) => IconButton(
                                tooltip: 'Open navigation',
                                onPressed: () =>
                                    Scaffold.of(context).openDrawer(),
                                icon: const Icon(Icons.menu),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              page.title,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (widget.profile.roles.length > 1)
                            DropdownButton<UserRole>(
                              value: role,
                              underline: const SizedBox(),
                              items: widget.profile.roles
                                  .map(
                                    (r) => DropdownMenuItem(
                                      value: r,
                                      child: Text(r.label),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() {
                                    role = value;
                                    selected = 0;
                                    search = '';
                                  });
                                }
                                _load();
                              },
                            )
                          else if (wide)
                            Chip(label: Text(role.label)),
                          IconButton(
                            tooltip: 'Notifications',
                            onPressed: () => _select(pages.length - 2),
                            icon: Badge(
                              isLabelVisible: unread > 0,
                              label: Text('$unread'),
                              child: const Icon(Icons.notifications_outlined),
                            ),
                          ),
                          if (wide)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 190,
                                ),
                                child: Text(
                                  widget.profile.fullName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.preview)
                  _banner(
                    'Preview mode. Database not connected. Saving is unavailable.',
                    Icons.cloud_off_outlined,
                    const Color(0xFFEFF6FF),
                  ),
                if (controller.error != null)
                  _banner(
                    controller.error!,
                    Icons.info_outline,
                    const Color(0xFFFFF7ED),
                  ),
                Expanded(child: _content()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _banner(String text, IconData icon, Color color) => Container(
    width: double.infinity,
    color: color,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
    child: Row(
      children: [
        Icon(icon, size: 19),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
  Widget _content() {
    if (page.table == 'dashboard') {
      return DashboardPanel(
        gateway: widget.gateway,
        metrics: controller.rows,
        preview: widget.preview,
      );
    }
    if (page.table == 'ward_summary' && controller.rows.isNotEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [for (final row in controller.rows) WardSummaryCard(row)],
        ),
      );
    }
    final rows = controller.rows;
    return Padding(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 12 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (page.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Text(
                page.description,
                style: const TextStyle(color: Color(0xFF64748B), height: 1.5),
              ),
            ),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: min(320, MediaQuery.sizeOf(context).width - 48),
                child: TextField(
                  key: ValueKey('${role.value}-${page.title}'),
                  maxLength: 250,
                  decoration: const InputDecoration(
                    counterText: '',
                    hintText: 'Search all records',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) {
                    setState(() => search = value);
                    controller.invalidate();
                    searchTimer?.cancel();
                    searchTimer = Timer(
                      const Duration(milliseconds: 350),
                      () => _load(),
                    );
                  },
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Refresh records',
                onPressed: controller.loading
                    ? null
                    : () => _load(reset: false),
                icon: const Icon(Icons.refresh),
              ),
              for (final action in page.actions.where(
                (a) => !a.row && !(SupabaseConfig.practice && a.edge),
              ))
                FilledButton.icon(
                  onPressed: controller.saving ? null : () => _act(action),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(action.label),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (controller.loading) const LinearProgressIndicator(),
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: rows.isEmpty
                  ? _empty()
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth < 760) {
                          return ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: rows.length,
                            separatorBuilder: (_, i) => const Divider(),
                            itemBuilder: (context, i) => _recordCard(rows[i]),
                          );
                        }
                        return SingleChildScrollView(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: [
                                const DataColumn(label: Text('Actions')),
                                for (final col in page.columns)
                                  DataColumn(label: Text(_column(col))),
                              ],
                              rows: rows
                                  .map(
                                    (row) => DataRow(
                                      color:
                                          row.values['critical_pending'] == true
                                          ? const WidgetStatePropertyAll(
                                              Color(0xFFFFEBEE),
                                            )
                                          : null,
                                      cells: [
                                        DataCell(_actions(row)),
                                        for (final col in page.columns)
                                          DataCell(
                                            SizedBox(
                                              width:
                                                  col == 'content' ||
                                                      col == 'message'
                                                  ? 240
                                                  : col == 'test_config'
                                                  ? 280
                                                  : null,
                                              child:
                                                  [
                                                        'status',
                                                        'queue_status',
                                                        'allergy_status',
                                                        'occupancy',
                                                        'flag',
                                                      ].contains(col) &&
                                                      row.text(col).isNotEmpty
                                                  ? StatusChip(row.text(col))
                                                  : Text(
                                                      displayValue(
                                                        _display(row, col),
                                                      ),
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                widget.preview
                    ? 'No database connection'
                    : '${rows.isEmpty ? 0 : controller.offset + 1}-${controller.offset + rows.length} / Karachi time',
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Previous page',
                onPressed: controller.offset == 0 || controller.loading
                    ? null
                    : () {
                        controller.offset -= 50;
                        _load(reset: false);
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: !controller.hasMore || controller.loading
                    ? null
                    : () {
                        controller.offset += 50;
                        _load(reset: false);
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _empty() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            controller.error == null ? page.icon : Icons.cloud_off_outlined,
            size: 48,
            color: const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 16),
          Text(
            controller.loading
                ? 'Loading records...'
                : controller.error != null
                ? 'Records could not be loaded'
                : search.isNotEmpty
                ? 'No matching records'
                : 'No records yet',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
          ),
          const SizedBox(height: 8),
          Text(
            widget.preview
                ? 'Connect your new database to begin using this workspace.'
                : controller.error != null
                ? 'Check your connection, then try again.'
                : 'Records will appear here when they are available.',
            textAlign: TextAlign.center,
          ),
          if (controller.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: OutlinedButton.icon(
                onPressed: () => _load(reset: false),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ),
        ],
      ),
    ),
  );
  AuditEntry _audit(HmsRecord row) => AuditEntry(
    row,
    controller.display('user_id', row.values['user_id']).toString(),
  );
  String _column(String col) => page.table == 'audit_logs'
      ? const {
              'user_id': 'Staff member',
              'table_name': 'Area',
              'created_at': 'Karachi time',
            }[col] ??
            humanLabel(col)
      : WorkspaceController.referenceSources.containsKey(col)
      ? humanLabel(col.replaceFirst(RegExp(r'_id$'), ''))
      : humanLabel(col);
  Object _display(HmsRecord row, String col) => page.table == 'audit_logs'
      ? _audit(row).value(col)
      : controller.display(col, row.values[col]);
  String _recordTitle(HmsRecord row) {
    if (page.table == 'audit_logs') return _audit(row).action;
    if (row.label == row.id ||
        row.label == row.text('content') ||
        row.label == row.text('message')) {
      return row.text('note_type').isNotEmpty
          ? humanLabel(row.text('note_type'))
          : page.title;
    }
    return row.label;
  }

  Widget _recordCard(HmsRecord row) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (row.values['critical_pending'] == true)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: StatusChip('critical'),
        ),
      if (page.table == 'encounter_board') PatientBanner(row),
      Row(
        children: [
          Expanded(
            child: Text(
              _recordTitle(row),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
          _actions(row),
        ],
      ),
      for (final col in page.columns)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text('${_column(col)}: ${displayValue(_display(row, col))}'),
        ),
    ],
  );
  Widget _actions(HmsRecord row) {
    final actions = page.actions
        .where((a) => !(SupabaseConfig.practice && a.edge))
        .where(
          (a) => canShowAction(
            a,
            row,
            role,
            widget.profile.id,
            invoiceStatus: row.text('invoice_status'),
          ),
        )
        .toList();
    if (page.table == 'encounter_board' &&
        [UserRole.doctor, UserRole.nurse].contains(role)) {
      actions.add(const WorkAction('Patient history', 'timeline', row: true));
      actions.add(
        const WorkAction(
          'Print consultation slip',
          'print_consultation',
          row: true,
        ),
      );
      actions.add(
        const WorkAction('Attach document', 'upload_document', row: true),
      );
    }
    return PopupMenuButton<WorkAction>(
      tooltip: 'Record actions',
      onSelected: (action) => _act(action, row),
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: WorkAction('View details', 'details', row: true),
          child: Text('View details'),
        ),
        for (final action in actions)
          PopupMenuItem(value: action, child: Text(action.label)),
      ],
    );
  }

  DocumentController get _printer => DocumentController(
    widget.gateway,
    printFile: (name, bytes) async {
      if (!mounted || _leaving) return false;
      return sendToPrinter(context, name, bytes);
    },
  );

  Future<void> _act(WorkAction action, [HmsRecord? record]) async {
    if (action.command == 'timeline') {
      if (widget.preview) return;
      await showDialog<void>(
        context: context,
        builder: (_) =>
            EncounterTimeline(gateway: widget.gateway, patient: record!),
      );
      return;
    }
    if (action.command == 'upload_document' ||
        action.command == 'upload_lab_report') {
      if (widget.preview) return;
      final attached = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => DocumentUploadForm(
          owner: widget.profile.id,
          gateway: widget.gateway,
          encounter: action.command == 'upload_lab_report'
              ? HmsRecord({
                  'id': record!.text('encounter_id'),
                  'full_name': record.text('full_name'),
                  'mr_number': record.text('mr_number'),
                })
              : record!,
          report: action.command == 'upload_lab_report' ? record : null,
        ),
      );
      if (mounted && attached == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Document attached. Open Patient Documents to view it.',
            ),
          ),
        );
      }
      return;
    }
    if (action.command == 'open_document') {
      final result = await openPatientDocument(widget.gateway, record!);
      if (mounted && result is AppFailure<void>) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result.message)));
      }
      return;
    }
    if (action.command == 'details' && page.table == 'audit_logs') {
      final entry = _audit(record!);
      await showDialog<void>(
        context: context,
        builder: (_) =>
            AuditDetails(entry, displayValue(record.values['created_at'])),
      );
      return;
    }
    if (action.command == 'details') {
      final references = <String, String>{};
      final details = <String, String>{};
      for (final entry in record!.values.entries) {
        final key = entry.key;
        final raw = record.text(key);
        if (const [
          'queue_rank',
          'priority_rank',
          'critical_pending',
        ].contains(key)) {
          continue;
        }
        final value = _display(record, key);
        if (key == 'id' ||
            key.endsWith('_id') ||
            (entry.value is String && _uuid.hasMatch(raw))) {
          if (raw.isNotEmpty) references[humanLabel(key)] = raw;
          if (raw.isEmpty || value == raw) continue;
        }
        details[_column(key)] = displayValue(value);
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_recordTitle(record)),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (page.table == 'encounter_board') PatientBanner(record),
                  for (final entry in details.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SelectableText('${entry.key}\n${entry.value}'),
                    ),
                  if (references.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Technical references'),
                      children: [
                        for (final entry in references.entries)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(entry.key),
                            subtitle: SelectableText(entry.value),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    if (action.command == 'print_token' ||
        action.command == 'print_consultation') {
      final result = await _printer.printVisit(
        record!,
        consultation: action.command == 'print_consultation',
      );
      if (mounted && result is AppFailure<void>) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result.message)));
      }
      return;
    }
    if (action.command == 'print') {
      final result = await _printer.printRecord(page, record!);
      if (!mounted) return;
      if (result case AppFailure<void>(:final message)) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
      return;
    }

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => WorkflowForm(
        action: action,
        record: record,
        controller: controller,
        draftOwner: widget.profile.id,
        staffDepartment: widget.profile.departmentId,
        role: role,
        schema: action.schema ?? page.schema,
        preview: widget.preview,
      ),
    );
    if (result == true && mounted) {
      controller.labels.clear();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${action.label} saved.')));
      await _load(reset: false);
    }
  }
}

bool canShowAction(
  WorkAction action,
  HmsRecord row,
  UserRole role,
  String staffId, {
  String? invoiceStatus,
}) {
  if (!action.row ||
      (action.states.isNotEmpty &&
          !action.states.contains(row.text('status')) &&
          !action.states.contains(row.text('queue_status')))) {
    return false;
  }
  final signed = row.text('signed_at').isNotEmpty;
  switch (action.command) {
    case 'transfer_bed':
    case 'occupy_bed':
      return row.text('encounter_status') == 'admitted';
    case 'release_bed':
      return row.text('encounter_status') == 'discharged';
    case 'reset-password':
    case 'rename-staff':
    case 'set-staff-status':
    case 'delete-staff':
      return row.id != staffId;
    case 'verify_result':
    case 'release_result':
      return row.text('entered_by') != staffId;
    case 'override_result_flag':
      return row.text('entered_by') == staffId &&
          row.text('result_status') == 'draft';
    case 'allocate_payment':
      return (num.tryParse(row.text('advance')) ?? 0) > 0;
    case 'read_message':
      return row.text('recipient_id') == staffId && row.text('read_at').isEmpty;
    case 'read_notification':
      return row.text('read_at').isEmpty;
    case 'acknowledge_notification':
      return row.text('acknowledged_at').isEmpty;
    case 'configure_schedule':
      return row.text('order_type').isEmpty
          ? row.text('status') == 'draft'
          : row.text('order_type') == 'medication' &&
                row.text('order_status') == 'draft' &&
                row.text('ordered_by') == staffId;
    case 'edit_order_item':
      return row.text('order_status') == 'draft' &&
          row.text('ordered_by') == staffId;
    case 'stop_order':
    case 'amend_order':
    case 'sign_order':
    case 'cancel_order':
      return row.text('ordered_by') == staffId;
    case 'record_scheduled_dose':
      final scheduled = DateTime.tryParse(row.text('scheduled_at'));
      return scheduled != null && !scheduled.isAfter(DateTime.now());
    case 'approve_test_config':
      return row.values['test_config'] is Map &&
          (row.values['test_config'] as Map)['approved'] != true;
    case 'void_invoice':
      return num.tryParse(row.text('paid')) == 0;
    case 'set_discount':
    case 'remove_invoice_line':
      return invoiceStatus == 'draft';
    case 'correct_allergy':
    case 'correct_vitals':
    case 'correct_medication_outcome':
      return (action.command != 'correct_medication_outcome' ||
              (row.text('mr_number').isNotEmpty &&
                  row.text('medication_name').isNotEmpty)) &&
          row.text('entered_in_error_at').isEmpty &&
          (role == UserRole.doctor ||
              row.text('recorded_by') == staffId ||
              row.text('nurse_id') == staffId);
    case 'save_note':
    case 'sign_note':
      return !signed && row.text('author_id') == staffId;
    case 'amend_note':
      return signed && row.text('author_id') == staffId;
    case 'accept_handover':
      return signed &&
          row.text('note_type') == 'handover' &&
          row.text('accepted_at').isEmpty &&
          row.text('recipient_id') == staffId;
    case 'update_doctor':
      return role == UserRole.administrator || row.id == staffId;
    case 'complete_task':
      return role == UserRole.nurse;
    default:
      return true;
  }
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

String displayValue(dynamic value) {
  if (value == null || value == '') return 'Not recorded';
  if (value is Map && value['components'] is List) {
    final names = (value['components'] as List)
        .whereType<Map>()
        .map((c) => c['code'])
        .join(', ');
    return "${value['approved'] == true ? 'Approved' : 'Draft'} / $names";
  }
  if (value is Map) {
    return value.entries
        .map(
          (entry) =>
              '${humanLabel(entry.key.toString())}  ${displayValue(entry.value)}',
        )
        .join('\n');
  }
  if (value is List) {
    return value
        .map(displayValue)
        .join(value.any((v) => v is Map) ? '\n\n' : ', ');
  }
  final text = value.toString();
  if (RegExp(r'^\d{4}-\d\d-\d\dT').hasMatch(text)) {
    final date = DateTime.tryParse(text)?.toUtc().add(const Duration(hours: 5));
    if (date != null) {
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    }
  }
  return text;
}
