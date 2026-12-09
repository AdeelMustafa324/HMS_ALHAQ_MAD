import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/repositories/laboratory_repository.dart';
import 'screens/enter_result_screen.dart';
import 'screens/test_queue_screen.dart';
import 'theme.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.onLogout});

  final VoidCallback? onLogout;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _repository = const LaboratoryRepository();
  int _index = 0;
  String? _selectedOrderId;
  late Future<AppResult<List<Map<String, dynamic>>>> _alerts;

  @override
  void initState() {
    super.initState();
    _alerts = _repository.loadCriticalAlerts();
  }

  void _openResult(String orderId) {
    setState(() {
      _selectedOrderId = orderId;
      _index = 1;
    });
  }

  void _goQueue() {
    setState(() {
      _index = 0;
      _selectedOrderId = null;
      _alerts = _repository.loadCriticalAlerts();
    });
  }

  void _selectNav(int index) {
    Navigator.of(context).pop();
    setState(() {
      _index = index;
      _selectedOrderId = null;
    });
  }

  Future<void> _logout() async {
    Navigator.of(context).pop();
    final okay = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('Log Out', style: inter(16, w: FontWeight.w700)),
        content: Text(
          'Do you want to log out of the Lab Terminal?',
          style: inter(13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: inter(13, color: AppColors.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Log Out',
              style: inter(13, w: FontWeight.w600, color: AppColors.red),
            ),
          ),
        ],
      ),
    );
    if (okay == true && mounted) widget.onLogout?.call();
  }

  Future<void> _showAlerts() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: FutureBuilder<AppResult<List<Map<String, dynamic>>>>(
              future: _alerts,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final result = snapshot.data;
                if (result == null) return const Text('No records yet');
                return switch (result) {
                  AppFailure<List<Map<String, dynamic>>>(:final message) =>
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(message),
                        TextButton(
                          onPressed: () {
                            setState(
                              () => _alerts = _repository.loadCriticalAlerts(),
                            );
                            Navigator.pop(context);
                            _showAlerts();
                          },
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  AppSuccess<List<Map<String, dynamic>>>(:final data) =>
                    _alertList(
                      data,
                      onAcknowledge: (alertId) async {
                        final result = await _repository
                            .acknowledgeCriticalAlert(alertId);
                        if (!mounted) return;
                        switch (result) {
                          case AppFailure<void>(:final message):
                            ScaffoldMessenger.of(this.context)
                                .showSnackBar(SnackBar(content: Text(message)));
                          case AppSuccess<void>():
                            final refreshedAlerts = _repository
                                .loadCriticalAlerts();
                            setState(() => _alerts = refreshedAlerts);
                            if (context.mounted) setSheetState(() {});
                        }
                      },
                    ),
                };
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _alertList(
    List<Map<String, dynamic>> alerts, {
    required Future<void> Function(String alertId) onAcknowledge,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Critical Alerts', style: inter(16, w: FontWeight.w700)),
      const SizedBox(height: 12),
      if (alerts.isEmpty)
        Text('No records yet', style: inter(13, color: AppColors.muted))
      else
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final alert in alerts)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.redSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${alert['message'] ?? 'Critical result'} · ${alert['created_at'] ?? ''}',
                        style: inter(12.5, color: AppColors.red),
                      ),
                      const SizedBox(height: 8),
                      if (alert['acknowledged_at'] == null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () =>
                                onAcknowledge(alert['id'].toString()),
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('Acknowledge'),
                          ),
                        )
                      else
                        Text(
                          'Acknowledged by ${alert['acknowledged_by'] ?? 'unknown'} · ${alert['acknowledged_at']}',
                          style: inter(11, color: AppColors.muted),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
    ],
  );

  Widget _navItem(IconData icon, String title, int index) {
    final selected = _index == index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: selected ? AppColors.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _selectNav(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? AppColors.primary : AppColors.muted,
                ),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: inter(
                    13,
                    w: FontWeight.w600,
                    color: selected ? AppColors.primary : AppColors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _drawer() => Drawer(
    backgroundColor: Colors.white,
    child: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.local_hospital,
                      color: AppColors.primary,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'AL-HAQ HMS',
                      style: inter(
                        16,
                        w: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Eye, Maternity & General Hospital',
                  style: inter(10.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.bg,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: AppColors.primary,
                    child: Text(
                      'LT',
                      style: inter(10, w: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lab Terminal',
                        style: inter(12.5, w: FontWeight.w600),
                      ),
                      Text(
                        'Laboratory staff',
                        style: inter(10.5, color: AppColors.muted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _navItem(Icons.grid_view_rounded, 'Test Queue', 0),
          _navItem(Icons.bar_chart_rounded, 'Enter Results', 1),
          const Spacer(),
          const Divider(height: 1),
          InkWell(
            onTap: _logout,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
              child: Row(
                children: [
                  const Icon(Icons.logout, size: 18, color: AppColors.red),
                  const SizedBox(width: 10),
                  Text(
                    'Log Out',
                    style: inter(13, w: FontWeight.w600, color: AppColors.red),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = _index == 0
        ? 'Laboratory Investigation Backlog Queue'
        : 'Diagnostic Report Entry Panel';
    return Scaffold(
      drawer: _drawer(),
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 0,
        title: Text(
          title,
          maxLines: 2,
          style: inter(15, w: FontWeight.w700, height: 1.25),
        ),
        actions: [
          FutureBuilder<AppResult<List<Map<String, dynamic>>>>(
            future: _alerts,
            builder: (context, snapshot) {
              final result = snapshot.data;
              final hasAlerts =
                  result is AppSuccess<List<Map<String, dynamic>>> &&
                  result.data.any((alert) => alert['acknowledged_at'] == null);
              return IconButton(
                onPressed: _showAlerts,
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(
                      Icons.notifications_none_rounded,
                      color: AppColors.muted,
                    ),
                    if (hasAlerts)
                      Positioned(
                        right: 1,
                        top: 1,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: AppColors.red,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.only(right: 14, left: 2),
            child: CircleAvatar(
              radius: 15,
              backgroundColor: AppColors.primary,
              child: Icon(
                Icons.science_outlined,
                color: Colors.white,
                size: 17,
              ),
            ),
          ),
        ],
      ),
      body: _index == 0
          ? TestQueueScreen(onEnterResult: _openResult)
          : EnterResultScreen(
              key: ValueKey(_selectedOrderId),
              orderId: _selectedOrderId,
              onFinished: _goQueue,
            ),
    );
  }
}
