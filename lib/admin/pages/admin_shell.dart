// Shared Admin shell with responsive sidebar, top bar, and content area.
import 'package:flutter/material.dart';

import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_strings.dart';
import '../core/constants/app_text_styles.dart';

/// A menu entry displayed in the Admin sidebar.
class AdminMenuItem {
  /// Route name.
  final String route;

  /// Label.
  final String label;

  /// Icon.
  final IconData icon;

  /// Creates a menu entry.
  const AdminMenuItem(this.route, this.label, this.icon);
}

/// Shared Admin application shell.
class AdminShell extends StatefulWidget {
  /// Current route label.
  final String selectedRoute;

  /// Logged-in administrator display name.
  final String adminName;

  /// Content page.
  final Widget child;

  /// Navigation callback.
  final ValueChanged<String> onNavigate;
  final VoidCallback? onLogout;

  /// Creates the shell.
  const AdminShell({
    super.key,
    required this.selectedRoute,
    required this.adminName,
    required this.child,
    required this.onNavigate,
    this.onLogout,
  });
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  bool collapsed = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final mobile = constraints.maxWidth < 800;
      final sidebar = _Sidebar(
        item: widget.selectedRoute,
        onNavigate: widget.onNavigate,
        adminName: widget.adminName,
        onLogout: widget.onLogout,
      );
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: mobile
            ? AppBar(
                title: Text(
                  AppStrings.moduleTitle,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            : null,
        drawer: mobile ? Drawer(child: SafeArea(child: sidebar)) : null,
        body: Row(
          children: [
            if (!mobile && !collapsed)
              SizedBox(width: AppSpacing.sidebarWidth, child: sidebar),
            Expanded(
              child: Column(
                children: [
                  if (!mobile)
                    _TopBar(
                      onToggle: () => setState(() => collapsed = !collapsed),
                      adminName: widget.adminName,
                    ),
                  Expanded(child: widget.child),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Sidebar extends StatelessWidget {
  final String item;
  final String adminName;
  final ValueChanged<String> onNavigate;
  final VoidCallback? onLogout;
  const _Sidebar({
    required this.item,
    required this.onNavigate,
    required this.adminName,
    this.onLogout,
  });
  @override
  Widget build(BuildContext context) {
    final items = [
      const AdminMenuItem(
        '/admin',
        AppStrings.dashboard,
        Icons.dashboard_outlined,
      ),
      const AdminMenuItem(
        '/admin/staff',
        AppStrings.staff,
        Icons.people_outline,
      ),
      const AdminMenuItem(
        '/admin/clinical-staff',
        'Clinical Staff Management',
        Icons.medical_information_outlined,
      ),
      const AdminMenuItem(
        '/admin/doctors',
        AppStrings.doctors,
        Icons.medical_services_outlined,
      ),
      const AdminMenuItem('/admin/rooms', 'Rooms', Icons.meeting_room_outlined),
      const AdminMenuItem('/admin/wards', 'Wards', Icons.apartment_outlined),
      const AdminMenuItem(
        '/admin/lab-catalogue',
        'Lab Test Catalogue',
        Icons.science_outlined,
      ),
      const AdminMenuItem(
        '/admin/lab-parameters',
        'Lab Parameters',
        Icons.tune,
      ),
      const AdminMenuItem(
        '/admin/fee-schedules',
        'Fee Schedules',
        Icons.receipt_long_outlined,
      ),
      const AdminMenuItem(
        '/admin/procedure-checklist',
        'Procedure Checklist',
        Icons.checklist_outlined,
      ),
      const AdminMenuItem('/admin/audit-log', 'Audit Log', Icons.history),
      const AdminMenuItem(
        '/admin/print-log',
        'Print Log',
        Icons.print_outlined,
      ),
      const AdminMenuItem(
        '/admin/reports',
        'Reports',
        Icons.bar_chart_outlined,
      ),
    ];
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                backgroundColor: AppColors.selected,
                foregroundColor: AppColors.primary,
                child: Icon(Icons.local_hospital_outlined),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(AppStrings.moduleTitle, style: AppTextStyles.title),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          Expanded(
            child: ListView(
              children: items
                  .map(
                    (entry) => Material(
                      color: Colors.transparent,
                      child: ListTile(
                        selected: item == entry.route,
                        selectedTileColor: AppColors.selected,
                        selectedColor: AppColors.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radius,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        dense: true,
                        leading: Icon(entry.icon),
                        title: Text(entry.label),
                        onTap: () {
                          final scaffold = Scaffold.maybeOf(context);
                          if (scaffold?.isDrawerOpen == true) {
                            scaffold!.closeDrawer();
                          }
                          onNavigate(entry.route);
                        },
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const Divider(),
          if (onLogout != null)
            Material(
              color: Colors.transparent,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.logout),
                title: const Text('Log out'),
                onTap: onLogout,
              ),
            ),
          Text(
            adminName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption,
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final VoidCallback onToggle;
  final String adminName;
  const _TopBar({required this.onToggle, required this.adminName});
  @override
  Widget build(BuildContext context) => Container(
    height: 64,
    color: AppColors.surface,
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Toggle navigation',
          onPressed: onToggle,
          icon: const Icon(Icons.menu),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            adminName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.text),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        const CircleAvatar(child: Icon(Icons.person_outline)),
      ],
    ),
  );
}
