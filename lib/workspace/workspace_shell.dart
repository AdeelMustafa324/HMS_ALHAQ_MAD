import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/supabase_config.dart';
import '../core/auth/input_rules.dart';
import '../core/auth/staff_profile.dart';
import '../core/repositories/schema_repository.dart';
import '../core/repositories/billing_document.dart';
import 'catalog.dart';
import 'care_widgets.dart';
import 'audit_entry.dart';
import 'record_widgets.dart';
import 'history_dashboard.dart';
import 'lab_report.dart';
import 'document_controller.dart';
import 'print_target.dart' if (dart.library.js_interop) 'print_target_web.dart';
import 'document_upload_form.dart';
import 'workspace_controller.dart';
import 'workflow_form.dart';

part 'care_navigation.dart';
part 'alert_navigation.dart';
part 'billing_navigation.dart';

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
  int critical = 0, alertGeneration = 0;
  int selectionGeneration = 0;
  bool alertsStale = false;
  String? focusedWork;
  bool _leaving = false;
  void _logOut() {
    if (_leaving) return;
    _leaving = true;
    timer?.cancel();
    searchTimer?.cancel();
    widget.onLogout();
  }

  String search = '';
  String? selectedFilter;
  HmsRecord? selectedVisit;
  Map<String, Map<String, dynamic>> get choices =>
      careFilters(page.table, role.name);
  Map<String, dynamic> get listFilters => {
    if (role == UserRole.laboratory && page.table == 'services') 'type': 'lab',
    if (role == UserRole.doctor && page.table == 'doctor_directory')
      'id': widget.profile.id,
    if (role == UserRole.doctor && page.table == 'appointment_board')
      'doctor_id': widget.profile.id,
    if (focusedWork != null) 'id': focusedWork,
    if (focusedWork == null && choices.isNotEmpty)
      ...?choices[selectedFilter ?? choices.keys.first],
    if (selectedVisit != null) 'encounter_id': selectedVisit!.id,
  };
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

  Future<void> _readAlerts(int request) async {
    final response = await widget.gateway.list(
      'common',
      'notification_summary',
    );
    if (!mounted || _leaving || request != alertGeneration) return;
    final summary =
        response is AppSuccess<List<HmsRecord>> && response.data.length == 1
        ? response.data.first
        : null;
    final total = int.tryParse(summary?.text('unread') ?? '');
    final pending = int.tryParse(summary?.text('critical') ?? '');
    setState(() {
      // Never clear a warning because the network, session, or summary failed.
      alertsStale =
          total == null || total < 0 || pending == null || pending < 0;
      if (!alertsStale) {
        unread = total!;
        critical = pending!;
      }
    });
  }

  Future<void> _load({bool reset = true}) async {
    if (widget.preview) return;
    final request = ++alertGeneration;
    await controller.load(
      page.schema,
      page.table,
      reset: reset,
      search: search,
      columns: page.columns,
      filters: listFilters,
    );
    if (!mounted || _leaving) return;
    if (request == alertGeneration) await _readAlerts(request);
  }

  @override
  void dispose() {
    timer?.cancel();
    searchTimer?.cancel();
    controller.removeListener(_changed);
    controller.dispose();
    super.dispose();
  }

  Future<void> _select(
    int index, {
    HmsRecord? forVisit,
    String? filter,
    String? workId,
  }) async {
    searchTimer?.cancel();
    setState(() {
      selected = index;
      selectionGeneration++;
      selectedFilter = filter;
      focusedWork = workId;
      selectedVisit = forVisit;
      search = '';
    });
    await _load();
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
              Expanded(
                child: Text(
                  SupabaseConfig.practice ? 'HMS Practice' : 'AL-HAQ HMS',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
                ),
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
    final short =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        440;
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
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: short ? 2 : 12,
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
                              maxLines: short ? 1 : 2,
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
                                    selectedFilter = null;
                                    focusedWork = null;
                                    selectedVisit = null;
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
                            onPressed: () => _select(_notifications),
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
                if (!widget.preview && (critical > 0 || alertsStale))
                  _alertStrip(),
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
    final phone = MediaQuery.sizeOf(context).width < 600;
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        530;
    return Padding(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 12 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!phone && !compact && page.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Text(
                page.description,
                style: const TextStyle(color: Color(0xFF64748B), height: 1.5),
              ),
            ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: min(320, MediaQuery.sizeOf(context).width - 90),
                child: TextField(
                  key: ValueKey((role.value, page.title, selectionGeneration)),
                  maxLength: 250,
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Search all records',
                    hintMaxLines: 2,
                    prefixIcon:
                        phone && MediaQuery.textScalerOf(context).scale(16) > 18
                        ? null
                        : const Icon(Icons.search),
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
              if (!compact)
                for (final action in page.actions.where(
                  (a) => !a.row && !(SupabaseConfig.practice && a.edge),
                ))
                  FilledButton.icon(
                    onPressed: controller.saving ? null : () => _act(action),
                    icon: Icon(
                      action.command == 'mark_all_notifications_read'
                          ? Icons.done_all
                          : Icons.add,
                      size: 18,
                    ),
                    label: Text(action.label),
                  ),
            ],
          ),
          if (focusedWork != null)
            InputChip(
              label: const Text('From notification'),
              deleteButtonTooltipMessage: 'Show all records',
              onDeleted: () => _select(selected),
            ),
          if (selectedVisit case final HmsRecord visit)
            InputChip(
              avatar: const Icon(Icons.person_outline, size: 18),
              label: Text(
                'This visit · ${visit.text('mr_number')}',
                overflow: TextOverflow.ellipsis,
              ),
              deleteButtonTooltipMessage: 'Show all visits',
              onDeleted: () {
                setState(() => selectedVisit = null);
                _load();
              },
            ),
          if (!compact && focusedWork == null && choices.isNotEmpty)
            SingleChildScrollView(
              key: ValueKey((role, page.title)),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final label in choices.keys)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(label),
                        selected:
                            (selectedFilter ?? choices.keys.first) == label,
                        onSelected: (_) {
                          searchTimer?.cancel();
                          setState(() => selectedFilter = label);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(height: phone ? 6 : 14),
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
                              dataRowMaxHeight: max(
                                68,
                                MediaQuery.textScalerOf(context).scale(56),
                              ),
                              columnSpacing: 20,
                              horizontalMargin: 14,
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
                                        DataCell(
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _actions(row),
                                              CareFlags(row),
                                            ],
                                          ),
                                        ),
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
                                                  statusFields.contains(col) &&
                                                      row.text(col).isNotEmpty
                                                  ? StatusChip(
                                                      row
                                                          .text(col)
                                                          .toLowerCase(),
                                                    )
                                                  : Text(
                                                      _fieldValue(row, col),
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
          if (!compact)
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.preview
                        ? 'No database connection'
                        : '${rows.isEmpty ? 0 : controller.offset + 1}-${controller.offset + rows.length} / Karachi time',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 12,
                    ),
                  ),
                ),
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
                : choices.isNotEmpty && !widget.preview
                ? 'No matches in this list'
                : 'No records yet',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
          ),
          const SizedBox(height: 8),
          Text(
            widget.preview
                ? 'Connect your new database to begin using this workspace.'
                : controller.error != null
                ? 'Check your connection, then try again.'
                : choices.isNotEmpty
                ? 'Choose another filter or refresh to check for new work.'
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
  String _column(String col) =>
      page.table == 'allocation_board' && col == 'amount'
      ? 'Still applied'
      : page.table == 'bed_reconciliation' && col == 'unit_price'
      ? 'Daily rate'
      : const [
              'medication_history',
              'dose_review_board',
            ].contains(page.table) &&
            !WorkspaceController.referenceSources.containsKey(col)
      ? doseFieldLabel(col)
      : page.table == 'audit_logs'
      ? const {
              'user_id': 'Staff member',
              'table_name': 'Area',
              'created_at': 'Karachi time',
            }[col] ??
            humanLabel(col)
      : WorkspaceController.referenceSources.containsKey(col)
      ? humanLabel(col.replaceFirst(RegExp(r'_id$'), ''))
      : careFieldLabel(col);
  String _fieldValue(HmsRecord row, String key) {
    if (page.table == 'bed_board' &&
        key == 'full_name' &&
        row.text('occupancy') == 'available') {
      return '—';
    }
    if (key == 'doctor_name' && row.values['unassigned_emergency'] == true) {
      return 'Assign doctor';
    }
    if (key == 'scheduled_at' && row.text(key).isEmpty) return 'No time set';
    if (key.endsWith('_at') ||
        key == 'verified_time' ||
        key == 'previous_time') {
      return row.text(key).isEmpty ? '—' : localTime(row.text(key));
    }
    return careValue(key, displayValue(_display(row, key)));
  }

  Object _display(HmsRecord row, String col) => page.table == 'audit_logs'
      ? _audit(row).value(col)
      : controller.display(col, row.values[col]);
  String _recordTitle(HmsRecord row) {
    if (page.table == 'notification_board' && row.text('full_name').isEmpty) {
      return humanLabel(row.text('type'));
    }
    if (page.table == 'audit_logs') return _audit(row).action;
    if (page.table == 'bed_board') {
      return "${row.text('ward_name')} · Bed ${row.text('bed_number')}";
    }
    if (page.table == 'order_directory' || page.table == 'bed_reconciliation') {
      return row.patientName;
    }
    if (row.label == 'Name unavailable' ||
        row.label == row.text('content') ||
        row.label == row.text('message')) {
      return row.text('note_type').isNotEmpty
          ? humanLabel(row.text('note_type'))
          : page.title;
    }
    return row.label;
  }

  Widget _recordCard(HmsRecord row) {
    final visit = page.table == 'encounter_board';
    final bed = page.table == 'bed_board';
    final dose = page.table == 'scheduled_doses';
    final confirmed =
        page.table == 'notification_board' ||
        controller.confirmed(row, page.columns);
    final primary = confirmed ? _primary(row) : null;
    final title = _recordTitle(row);
    final mr = row.mrNumber;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: visit
                  ? PatientBanner(row, compact: true)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        if (mr.isNotEmpty && !bed && !title.contains(mr))
                          Text(
                            mr,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
            ),
            _actions(row),
          ],
        ),
        if (dose)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              [
                for (final key in ['medication_name', 'dose', 'route'])
                  if (row.text(key).isNotEmpty) row.text(key),
              ].join(' · '),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        CareFlags(
          row,
          extra: [
            for (final col in page.columns)
              if (statusFields.contains(col) &&
                  !(page.table == 'medication_history' && col == 'status') &&
                  !(col == 'status' &&
                      page.columns.contains('queue_status') &&
                      row.text('queue_status').isNotEmpty &&
                      row.text('status') == 'open') &&
                  !(visit &&
                      col == 'queue_status' &&
                      row.text('status') != 'open') &&
                  !(col == 'queue_status' &&
                      row.values['unassigned_emergency'] == true))
                row.text(col).toLowerCase(),
          ],
        ),
        if (primary != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                foregroundColor: const Color(0xff075b54),
                backgroundColor: const Color(0xffd8f3eb),
                minimumSize: const Size(48, 46),
              ),
              onPressed: controller.saving ? null : () => _act(primary, row),
              icon: const Icon(Icons.arrow_forward, size: 17),
              label: Text(primary.label),
            ),
          ),
        if (visit &&
            row.text('status') == 'admitted' &&
            (row.text('ward_name').isNotEmpty ||
                row.text('bed_number').isNotEmpty))
          Text(
            [
              if (row.text('ward_name').isNotEmpty) row.text('ward_name'),
              if (row.text('bed_number').isNotEmpty)
                'Bed ${row.text('bed_number')}',
            ].join(' · '),
          ),
        if (visit &&
            isQueuedVisit(row) &&
            row.text('waiting_minutes').isNotEmpty)
          Text(
            "Elapsed   ${row.text('waiting_minutes')} min",
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        if (bed && row.text('occupancy') != 'available' && mr.isNotEmpty)
          Text(mr),
        if (!visit)
          for (final col in page.columns)
            if (!(dose &&
                    const {'medication_name', 'dose', 'route'}.contains(col)) &&
                (!statusFields.contains(col) ||
                    (page.table == 'medication_history' &&
                        col == 'status' &&
                        row.text('entered_in_error_at').isNotEmpty)) &&
                (row.text(col).isNotEmpty ||
                    (col == 'scheduled_at' &&
                        const {
                          'order_directory',
                          'pending_orders',
                        }.contains(page.table))) &&
                row.text(col) != title &&
                !(page.table == 'notification_board' &&
                    col == 'message' &&
                    row.text('task_state') != 'open') &&
                col != 'mr_number' &&
                !(bed && ['ward_name', 'bed_number'].contains(col)) &&
                !(bed &&
                    row.text('occupancy') == 'available' &&
                    col == 'full_name'))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('${_column(col)}   ${_fieldValue(row, col)}'),
              ),
        if (!confirmed && !controller.loading)
          TextButton.icon(
            onPressed: () => _load(reset: false),
            icon: const Icon(Icons.refresh),
            label: const Text('Retry patient lookup'),
          ),
        if (row.text('setting_source').isNotEmpty) Text(settingNotice(row)),
      ],
    );
  }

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
    actions.insertAll(0, _shortcuts(row));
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
        if (page.table == 'notification_board' ||
            controller.confirmed(row, page.columns))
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

  Future<void> _act(WorkAction action, [HmsRecord? selectedRow]) async {
    final isAlert = page.table == 'notification_board' && selectedRow != null;
    if (!isAlert &&
        selectedRow != null &&
        action.command != 'details' &&
        !controller.confirmed(selectedRow, page.columns)) {
      return;
    }
    final record = isAlert ? await _currentAlert(selectedRow) : selectedRow;
    if (!mounted || _leaving || (isAlert && record == null)) return;
    if (action.command == 'open_notice' || action.command == 'review_notice') {
      await _openWork(record!, review: action.command == 'review_notice');
      return;
    }
    if (action.command == 'open_report' && record != null) {
      final id = record.text('lab_result_id');
      await showLabReport(
        context,
        widget.gateway,
        id.isEmpty ? record.id : id,
        encounterId: record.text('encounter_id'),
      );
      return;
    }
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
      final details = <String, String>{};
      for (final key in staffDetailFields(page)) {
        final raw = record!.text(key);
        if (raw.isEmpty || key == 'id' || key == 'file_path') continue;
        if (page.table == 'encounter_board') {
          // The full banner already shows identity, visit time and allergies.
          if (const {
            'full_name',
            'mr_number',
            'type',
            'gender',
            'started_at',
            'token_number',
            'allergy_status',
          }.contains(key)) {
            continue;
          }
          if (key == 'waiting_minutes' && !isQueuedVisit(record)) continue;
          if (key == 'queue_status' && record.text('status') != 'open') {
            continue;
          }
        }
        final value = _fieldValue(record, key);
        if (containsInternalKey(value) ||
            value == 'Name unavailable' ||
            value == 'Loading name…' ||
            value == _recordTitle(record)) {
          continue;
        }
        details[_column(key)] = value;
      }
      if (record!.text('setting_source').isNotEmpty) {
        details['Setting source'] = settingNotice(record);
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            page.table == 'encounter_board'
                ? 'Visit details'
                : _recordTitle(record),
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (page.table == 'encounter_board') PatientBanner(record),
                    for (final entry in details.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${entry.key}\n',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              TextSpan(text: entry.value),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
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

    await _runCareForm(action, record);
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
    case 'review_result':
      return role == UserRole.doctor && row.values['can_review'] == true;
    case 'assign_result_work':
      return role == UserRole.doctor && row.values['may_assign'] == true;
    case 'accept_result_work':
    case 'complete_result_work':
    case 'link_repeat_order':
    case 'close_repeat_request':
      if (role != UserRole.doctor || row.text('owner_id') != staffId) {
        return false;
      }
      if (action.command == 'accept_result_work') return true;
      return row.text('action') ==
          (action.command == 'complete_result_work'
              ? 'follow_up'
              : 'repeat_test');
    case 'accept_nursing_work':
      return role == UserRole.nurse &&
          row.values['outpatient_work_pending'] == true;
    case 'reconcile_dose':
      return role == UserRole.doctor &&
          row.values['pending_review'] == true &&
          row.text('doctor_id') == staffId;
    case 'accept_consult':
    case 'decline_consult':
    case 'reply_consult':
      return row.text('recipient_id') == staffId;
    case 'reassign_consult':
    case 'close_consult':
      return row.text('author_id') == staffId;
    case 'check_in':
      return row.values['can_check_in'] == true;
    case 'missed_appointment':
      return row.values['expired'] == true;
    case 'reassign':
      return row.values['unassigned_emergency'] != true &&
          row.text('status') == 'open';
    case 'recall':
      return row.text('status') == 'open' && row.values['can_recall'] == true;
    case 'close_no_show':
      return row.text('status') == 'open';
    case 'complete_visit':
    case 'approve_admission':
    case 'start_consultation':
    case 'discharge':
      return row.text('doctor_id') == staffId;
    case 'call':
      return row.text('doctor_id').isNotEmpty &&
          (role == UserRole.receptionist || row.text('doctor_id') == staffId);
    case 'print_token':
      return row.text('token_number').isNotEmpty;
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
    case 'review_notice':
      return role == UserRole.doctor && row.values['can_review'] == true;
    case 'acknowledge_notification':
      return row.values['critical_pending'] == true &&
          row.text('acknowledged_at').isEmpty;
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
    case 'request_correction':
      return role == UserRole.billing &&
          (num.tryParse(row.text('amount')) ?? 0) > 0;
    case 'approve_billing':
    case 'reject_billing':
      return role == UserRole.billing &&
          row.text('requested_by').isNotEmpty &&
          row.text('requested_by') != staffId;
    case 'void_invoice':
      return row.values['has_allocations'] != true &&
          num.tryParse(row.text('paid')) == 0;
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
    case 'complete_procedure':
      return role == UserRole.doctor &&
          row.text('ordered_by') == staffId &&
          const {'signed', 'in_progress'}.contains(row.text('order_status')) &&
          const {'pending', 'in_progress'}.contains(row.text('status'));
    case 'complete_task':
      return role == UserRole.nurse;
    default:
      return true;
  }
}

// The page owns its public projection. Never render new database columns or
// raw audit metadata simply because they appeared in a response.
Set<String> staffDetailFields(WorkPage page) => {
  ...page.columns,
  ...switch (page.table) {
    'patients' => [
      'gender',
      'date_of_birth',
      'blood_group',
      'cnic',
      'address',
      'emergency_contact_name',
      'emergency_contact_phone',
      'created_at',
    ],
    'encounter_board' => [
      'bed_number',
      'ward_name',
      'bed_status',
      'waiting_minutes',
      'date_of_birth',
      'gender',
      'type',
      'started_at',
      'ended_at',
      'department_name',
      'doctor_name',
      'nurse_name',
      'reason',
      'allergy_status',
      'phone',
    ],
    'note_board' => [
      'author_name',
      'recipient_name',
      'diagnosis_data',
      'created_at',
      'accepted_at',
    ],
    'observation_board' => [
      'recorder_name',
      'temperature',
      'respiratory_rate',
      'pain_score',
      'consciousness',
      'correction_reason',
    ],
    'document_board' => ['document_type', 'visit_label'],
    'item_board' || 'procedure_board' => [
      'service_name',
      'quantity',
      'instructions',
      'dose',
      'frequency',
      'route',
      'duration',
      'scheduled_at',
      'performed_at',
      'completion_note',
    ],
    'order_directory' => ['started_at'],
    'result_board' || 'released_reports' => [
      'barcode',
      'version_number',
      'entered_at',
      'verified_at',
      'released_at',
      'amendment_reason',
    ],
    'component_board' => ['unit', 'reference_range', 'flag', 'override_reason'],
    'receipt_board' => [
      'method',
      'reference',
      'refunded',
      'reversed',
      'net_received',
    ],
    'line_board' => [
      'charge_date',
      'quantity',
      'unit_price',
      'discount',
      'tax',
      'priced_at',
      'tariff_version',
    ],
    'invoice_dues' => [
      'created_at',
      'issued_at',
      'abandoned_at',
      'abandon_reason',
      'existing_fee',
      'booking',
    ],
    'departments' => ['department_type'],
    'rooms' => ['bed_capacity'],
    'services' => ['code', 'price', 'test_definition'],
    _ => <String>[],
  },
};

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
        .where(
          (e) =>
              e.key != 'id' &&
              e.key != 'file_path' &&
              !e.key.toString().endsWith('_id') &&
              !containsInternalKey(e.value.toString()),
        )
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
