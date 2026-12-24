part of 'workspace_shell.dart';

extension _WorkspaceNavigation on _WorkspaceShellState {
  Future<void> _pageHelp() async {
    final selection = selectionGeneration;
    final destination = await showPageHelp(context, role, page);
    if (!mounted ||
        _leaving ||
        selectionGeneration != selection ||
        destination == null) {
      return;
    }
    final index = pages.indexWhere((p) => p.table == destination);
    if (index >= 0) await _select(index);
  }

  Map<String, List<int>> get _pageGroups {
    final groups = <String, List<int>>{};
    for (final (index, item) in pages.indexed) {
      final group = switch (item.table) {
        'notification_board' || 'staff_messages' => 'Communication',
        'dashboard' || 'ward_summary' => 'Overview',
        'profiles' || 'nurse_roster' => 'Staff',
        'doctor_directory' when role == UserRole.doctor => 'My schedule',
        'doctor_directory' => 'Staff',
        'departments' ||
        'services' when role == UserRole.administrator => 'Hospital setup',
        'wards' ||
        'rooms' ||
        'beds' ||
        'bed_board' ||
        'bed_history' ||
        'awaiting_bed' when role != UserRole.headNurse => 'Wards and beds',
        'encounter_board' ||
        'bed_board' ||
        'bed_history' when role == UserRole.headNurse => 'Ward care',
        'order_directory' ||
        'item_board' ||
        'procedure_board' ||
        'schedule_board' ||
        'nursing_tasks' ||
        'scheduled_doses' => 'Orders and tasks',
        'result_inbox' || 'result_worklist' => 'Test results',
        'document_board' => 'Files',
        'appointment_board' || 'follow_up_board' => 'Appointments',
        'audit_logs' => 'Activity',
        'pending_orders' || 'specimen_board' => 'Samples',
        'result_board' ||
        'component_board' ||
        'verification_queue' ||
        'released_reports' => 'Lab results',
        'services' => 'Laboratory setup',
        'unbilled_charges' ||
        'bed_reconciliation' ||
        'invoice_dues' ||
        'line_board' => 'Charges and invoices',
        'receipt_board' ||
        'outstanding_dues' ||
        'allocation_board' ||
        'approval_board' => 'Payments and review',
        _ => 'Patient care',
      };
      (groups[group] ??= []).add(index);
    }
    return groups;
  }

  // Resolve destinations from the signed-in role's catalog. The drawer
  // retains every workspace including modules outside the three shortcuts.
  List<(String, String)> get _shortTabs => switch (role) {
    UserRole.administrator => const [
      ('dashboard', 'Home'),
      ('profiles', 'Staff'),
      ('rooms', 'Rooms'),
    ],
    UserRole.doctor => const [
      ('encounter_board', 'Patients'),
      ('order_directory', 'Orders'),
      ('result_inbox', 'Results'),
    ],
    UserRole.receptionist => const [
      ('patients', 'Patients'),
      ('encounter_board', 'Queue'),
      ('appointment_board', 'Bookings'),
    ],
    UserRole.nurse => const [
      ('encounter_board', 'Patients'),
      ('nursing_tasks', 'Tasks'),
      ('scheduled_doses', 'Doses'),
    ],
    UserRole.headNurse => const [
      ('ward_summary', 'Wards'),
      ('encounter_board', 'Assign'),
      ('bed_board', 'Beds'),
    ],
    UserRole.laboratory => const [
      ('pending_orders', 'Orders'),
      ('specimen_board', 'Samples'),
      ('verification_queue', 'Verify'),
    ],
    UserRole.billing => const [
      ('unbilled_charges', 'Charges'),
      ('invoice_dues', 'Invoices'),
      ('receipt_board', 'Payment'),
    ],
  };

  Widget _quickNavigation(BuildContext scaffoldContext) {
    final tabs = _shortTabs;
    final current = tabs.indexWhere((tab) => tab.$1 == page.table);
    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Color(0xffd8e3e8))),
          ),
          child: Row(
            children: [
              for (final (table, label) in tabs) ...[
                if (pages.indexWhere((p) => p.table == table)
                    case final int index when index >= 0)
                  _TabButton(
                    icon: pages[index].icon,
                    label: label,
                    selected: page.table == table,
                    onTap: () => _select(index),
                  ),
              ],
              _TabButton(
                icon: Icons.grid_view_rounded,
                label: 'More',
                selected: current < 0,
                onTap: () => Scaffold.of(scaffoldContext).openDrawer(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? const Color(0xff005e59) : const Color(0xff506675);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 54,
                  height: 28,
                  decoration: BoxDecoration(
                    color: selected ? const Color(0xffd8f1ed) : null,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
