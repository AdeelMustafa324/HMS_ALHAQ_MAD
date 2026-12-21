// Laboratory data access boundary for live orders, ranges, results, and alerts.
import '../app_result.dart';
import '../supabase_client.dart';
import '../../laboratory/models.dart';
import 'repository_base.dart';

final class LaboratoryRepository extends RepositoryBase {
  const LaboratoryRepository();

  Future<void> logOutput(String orderId, String kind, String key) async {
    await supabaseClient.rpc(
      'log_lab_output',
      params: {'target_order': orderId, 'output_kind': kind, 'event_key': key},
    );
  }

  static const _orderProjection = '''
    id, priority, status, ordered_at, completed_at, lab_test_id,
    lab_tests(id, name, lab_test_parameters(id, name, unit, reference_low, reference_high, critical_low, critical_high, clinical_verification_required)),
    encounters(id, patient_id, doctor_id, patients(id, full_name, medical_record_number), doctors(id, full_name)),
    lab_results(id, parameter_name, result_value, flag, observations, reference_snapshot)
  ''';

  Stream<List<LabOrder>> watchQueue() => supabaseClient
      .from('lab_orders')
      .stream(primaryKey: ['id'])
      .order('ordered_at', ascending: false)
      .asyncMap((_) => _fetchQueue());

  Future<List<LabOrder>> _fetchQueue() async {
    final rows = await supabaseClient
        .from('lab_orders')
        .select(_orderProjection)
        .order('ordered_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows)
        .map(LabOrder.fromJson)
        .toList();
  }

  Future<AppResult<LabOrder>> loadOrder(String orderId) async {
    try {
      final row = await supabaseClient
          .from('lab_orders')
          .select(_orderProjection)
          .eq('id', orderId)
          .single();
      return AppSuccess(LabOrder.fromJson(row));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<List<Map<String, dynamic>>>> loadCriticalAlerts() async {
    try {
      final rows = await supabaseClient
          .from('critical_alerts')
          .select(
            'id, message, created_at, acknowledged_by, acknowledged_at, lab_orders(id, lab_tests(name), encounters(patients(full_name, medical_record_number)))',
          )
          .order('created_at', ascending: false);
      return AppSuccess(List<Map<String, dynamic>>.from(rows));
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> acknowledgeCriticalAlert(String alertId) async {
    final staffId = supabaseClient.auth.currentUser?.id;
    if (staffId == null) {
      return const AppFailure('Sign in before acknowledging a critical alert.');
    }
    try {
      final acknowledged = await supabaseClient.rpc<bool>(
        'acknowledge_critical_alert',
        params: {'target_alert': alertId},
      );
      if (!acknowledged) {
        return const AppFailure(
          'This alert was already acknowledged or is no longer available.',
        );
      }
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> saveResults({
    required String orderId,
    required List<Map<String, String?>> results,
  }) async {
    final staffId = supabaseClient.auth.currentUser?.id;
    if (staffId == null) {
      return const AppFailure('Sign in before saving laboratory results.');
    }
    if (results.isEmpty) {
      return const AppFailure('Enter at least one result.');
    }

    try {
      await supabaseClient.rpc(
        'save_lab_order_results',
        params: {'target_order': orderId, 'result_data': results},
      );
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }
}
