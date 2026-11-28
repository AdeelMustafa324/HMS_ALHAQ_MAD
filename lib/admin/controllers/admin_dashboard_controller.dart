// ChangeNotifier connection layer for the Admin dashboard.
import 'package:flutter/foundation.dart';

import '../../core/app_result.dart';
import '../../core/repositories/admin_repository.dart';
import '../models/dashboard_stats.dart';
import '../models/activity_log_entry.dart';

/// Dashboard state and backend integration hooks.
class AdminDashboardController extends ChangeNotifier {
  AdminDashboardController(this._repository);

  final AdminRepository _repository;

  /// Current metrics, when loaded.
  DashboardStats? stats;

  /// Recent activity entries.
  List<ActivityLogEntry> activities = const [];

  /// Consultant chart values.
  List<MapEntry<String, double>> consultantLoad = const [];

  /// Medical officer chart values.
  List<MapEntry<String, double>> officerLoad = const [];

  /// Whether data is loading.
  bool isLoading = false;

  /// Current error message.
  String? errorMessage;

  /// Requests dashboard data from the backend.
  Future<void> load() async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    final results = await Future.wait([
      _repository.listAdminRecords('admin_dashboard_summary'),
      _repository.listAdminRecords('admin_doctor_load'),
      _repository.listAdminRecords('audit_logs', orderBy: 'occurred_at'),
    ]);
    final summary = results[0];
    final doctors = results[1];
    final audit = results[2];
    if (summary case AppFailure<List<Map<String, dynamic>>>(:final message)) {
      errorMessage = message;
    } else if (doctors
        case AppFailure<List<Map<String, dynamic>>>(:final message)) {
      errorMessage = message;
    } else if (audit case AppFailure<List<Map<String, dynamic>>>(:final message)) {
      errorMessage = message;
    } else {
      final summaryRows =
          (summary as AppSuccess<List<Map<String, dynamic>>>).data;
      final doctorRows =
          (doctors as AppSuccess<List<Map<String, dynamic>>>).data;
      final auditRows = (audit as AppSuccess<List<Map<String, dynamic>>>).data;
      if (summaryRows.isNotEmpty) {
        final row = summaryRows.first;
        stats = DashboardStats(
          registrations: '${row['registrations_today'] ?? 0}',
          occupancyRate: '${row['occupancy_rate'] ?? 0}%',
          revenue: 'Rs. ${row['revenue_today'] ?? 0}',
          activeOtCases: '${row['active_ot_cases'] ?? 0}',
        );
      } else {
        stats = const DashboardStats(
          registrations: '0',
          occupancyRate: '0%',
          revenue: 'Rs. 0',
          activeOtCases: '0',
        );
      }
      consultantLoad = _loadFor(doctorRows, 'consultant');
      officerLoad = _loadFor(doctorRows, 'officer');
      activities = auditRows.map((row) {
        final timestamp = DateTime.tryParse(
          row['occurred_at'] as String? ?? '',
        );
        final changed = (row['changed_columns'] as List<dynamic>? ?? const [])
            .join(', ');
        return ActivityLogEntry(
          time: timestamp?.toLocal().toString() ?? '',
          username: row['actor_username'] as String? ?? 'System',
          category: row['table_name'] as String? ?? '',
          description:
              '${row['action'] ?? ''}${changed.isEmpty ? '' : ': $changed'}',
        );
      }).toList();
    }
    isLoading = false;
    notifyListeners();
  }

  List<MapEntry<String, double>> _loadFor(
    List<Map<String, dynamic>> rows,
    String category,
  ) => rows
      .where(
        (row) => (row['category'] as String? ?? '')
            .toLowerCase()
            .contains(category),
      )
      .map((row) {
        final count = (row['encounters_today'] as num?)?.toDouble() ?? 0;
        return MapEntry(row['doctor_name'] as String? ?? '', count);
      })
      .toList();
}
