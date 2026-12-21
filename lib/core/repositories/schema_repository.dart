import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_result.dart';
import '../supabase_client.dart';
import '../supabase_config.dart';
import 'hospital_settings.dart';

class HmsRecord {
  HmsRecord(Map<String, dynamic> values) : values = Map.unmodifiable(values);
  final Map<String, dynamic> values;
  String get id => text('id');
  String text(String key) => values[key]?.toString() ?? '';
  String get label {
    for (final key in [
      'display_name',
      'invoice_number',
      'receipt_number',
      'full_name',
      'name',
      'mr_number',
      'barcode',
      'room_number',
      'bed_number',
      'component_name',
      'message',
      'content',
    ]) {
      if (text(key).isNotEmpty) return text(key);
    }
    return id;
  }
}

abstract interface class DataGateway {
  bool get connected;
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  });
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  );
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload);
}

final class SupabaseDataGateway implements DataGateway {
  const SupabaseDataGateway();
  static const _settings = HospitalSettings();
  Future<AppResult<List<HmsRecord>>> _records(
    String schema,
    String table,
    List rows,
  ) async {
    final records = <HmsRecord>[];
    for (final row in rows) {
      final data = Map<String, dynamic>.from(row as Map);
      records.add(
        HmsRecord(
          schema == 'hospital' ? await _settings.populate(table, data) : data,
        ),
      );
    }
    return AppSuccess(records);
  }

  @override
  bool get connected => SupabaseConfig.isConfigured;
  @override
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async {
    if (!connected) {
      return const AppFailure(
        'Database not connected. Connect the new project to load records.',
      );
    }
    try {
      if (search.trim().isNotEmpty) {
        final data = await supabaseClient
            .schema('security')
            .rpc(
              'search_records',
              params: {
                'p_schema': schema,
                'p_table': table,
                'p_search': search.trim(),
                'p_offset': offset,
                'p_filters': filters,
              },
            );
        return await _records(schema, table, data as List);
      }
      var query = supabaseClient.schema(schema).from(table).select();
      for (final entry in filters.entries) {
        query = query.eq(entry.key, entry.value);
      }
      final ordering = recordOrdering(table);
      var ordered = query.order(
        ordering.first.$1,
        ascending: ordering.first.$2,
        nullsFirst: false,
      );
      for (final order in ordering.skip(1)) {
        ordered = ordered.order(
          order.$1,
          ascending: order.$2,
          nullsFirst: false,
        );
      }
      final rows = await ordered.range(offset, offset + 49);
      return await _records(schema, table, rows);
    } on Exception catch (error) {
      return AppFailure(_message(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    if (!connected) {
      return const AppFailure('Connect the new database before saving.');
    }
    try {
      final result = await supabaseClient
          .schema(schema)
          .rpc(
            'hms_command',
            params: {'p_action': action, 'p_payload': payload},
          );
      if (schema == 'hospital' &&
          ['save_room', 'save_department'].contains(action)) {
        try {
          await _settings.remember(action, payload, result as Map);
        } catch (_) {
          return const AppFailure(
            'Record saved, but the local setting was not stored. Enable browser storage and retry with the same values.',
          );
        }
      }
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(_message(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> staff(
    String action,
    Map<String, dynamic> payload,
  ) async {
    if (!connected) {
      return const AppFailure('Connect the new database before saving.');
    }
    try {
      final response = await supabaseClient.functions.invoke(
        action,
        body: payload,
      );
      final data = response.data;
      if (data is Map &&
          data['one_time_password'] is String &&
          data['username'] is String) {
        return IssuedCredentials(
          data['username'] as String,
          data['one_time_password'] as String,
        );
      }
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(_message(error), cause: error);
    }
  }

  String _message(Exception error) {
    if (error is PostgrestException) {
      if (error.code == '23505') {
        if (error.message.contains('doctor_consultation_unique')) {
          return 'Finish your current consultation before starting another.';
        }
        return 'This record already exists or another user just claimed it. Refresh and try again.';
      }
      if (error.code == '23514' ||
          error.code == '23502' ||
          error.code == '22003') {
        return 'Check the required fields, amounts and dates. The record did not meet the database rules.';
      }
      if (error.code == '42501') {
        return 'Your account is not allowed to perform this action.';
      }
      if (error.code == 'P0001') return error.message;
      if ((error.code?.startsWith('PGRST') ?? false) ||
          error.code == '42P01' ||
          error.code == '42883') {
        return 'The new database setup is incomplete. Ask your administrator to check the reviewed SQL files.';
      }
    }
    if (error is FunctionException && error.details is Map) {
      return (error.details as Map)['error']?.toString() ??
          'The staff operation failed. Please retry.';
    }
    return 'The request could not be completed. Check your connection and retry. Your form is still available.';
  }
}

abstract class SchemaRepository {
  const SchemaRepository(this.gateway, this.schema);
  final DataGateway gateway;
  final String schema;
  Future<AppResult<List<HmsRecord>>> list(
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) => gateway.list(
    schema,
    table,
    offset: offset,
    filters: filters,
    search: search,
  );
  Future<AppResult<void>> command(
    String action,
    Map<String, dynamic> payload,
  ) => gateway.command(schema, action, payload);
}

final class SecurityRepository extends SchemaRepository {
  const SecurityRepository(DataGateway gateway) : super(gateway, 'security');
}

final class HospitalRepository extends SchemaRepository {
  const HospitalRepository(DataGateway gateway) : super(gateway, 'hospital');
}

final class PatientRepository extends SchemaRepository {
  const PatientRepository(DataGateway gateway) : super(gateway, 'patient');
}

final class ClinicalRepository extends SchemaRepository {
  const ClinicalRepository(DataGateway gateway) : super(gateway, 'clinical');
}

final class LaboratoryRepository extends SchemaRepository {
  const LaboratoryRepository(DataGateway gateway)
    : super(gateway, 'laboratory');
}

final class FinanceRepository extends SchemaRepository {
  const FinanceRepository(DataGateway gateway) : super(gateway, 'finance');
}

final class CommonRepository extends SchemaRepository {
  const CommonRepository(DataGateway gateway) : super(gateway, 'common');
}

// Stable secondary keys prevent rows moving between offset pages on equal times.
List<(String, bool)> recordOrdering(String table) => switch (table) {
  'appointment_board' => [('scheduled_at', false), ('id', true)],
  'bed_history' => [('start_at', false), ('id', true)],
  'encounter_board' => [
    ('queue_rank', true),
    ('priority_rank', true),
    ('queue_date', false),
    ('token_number', true),
    ('id', true),
  ],
  'notification_board' => [
    ('critical_pending', false),
    ('created_at', false),
    ('id', true),
  ],
  'notifications' ||
  'staff_messages' ||
  'audit_logs' => [('created_at', false), ('id', true)],
  'receipt_board' || 'payments' => [('paid_at', false), ('id', true)],
  'payment_allocations' => [('payment_id', true), ('invoice_id', true)],
  'encounter_timeline' => [('occurred_at', false), ('id', true)],
  'medication_history' => [('scheduled_at', false), ('id', true)],
  'document_board' => [('uploaded_at', false), ('id', true)],
  'scheduled_doses' => [('scheduled_at', true), ('id', true)],
  'vital_signs' => [('recorded_at', false), ('id', true)],
  'released_reports' ||
  'results_to_review' => [('released_at', false), ('id', true)],
  _ => [('id', true)],
};

Future<AppResult<List<HmsRecord>>> loadResultValues(
  DataGateway gateway,
  String resultId,
) => loadReviewRows(gateway, 'laboratory', 'lab_result_values', {
  'result_id': resultId,
});

Future<AppResult<List<HmsRecord>>> loadReviewRows(
  DataGateway gateway,
  String schema,
  String table,
  Map<String, dynamic> filters,
) async {
  final rows = <HmsRecord>[];
  for (var offset = 0; ; offset += 50) {
    final result = await gateway.list(
      schema,
      table,
      offset: offset,
      filters: filters,
    );
    if (result is AppFailure<List<HmsRecord>>) return result;
    final page = (result as AppSuccess<List<HmsRecord>>).data;
    rows.addAll(page);
    if (page.length < 50) return AppSuccess(rows);
  }
}
