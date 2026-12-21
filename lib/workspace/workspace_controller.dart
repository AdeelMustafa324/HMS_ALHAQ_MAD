import 'package:flutter/foundation.dart';

import '../core/app_result.dart';
import '../core/repositories/schema_repository.dart';

class WorkspaceController extends ChangeNotifier {
  WorkspaceController(this.gateway);
  final DataGateway gateway;
  late final repositories = <String, SchemaRepository>{
    'security': SecurityRepository(gateway),
    'hospital': HospitalRepository(gateway),
    'patient': PatientRepository(gateway),
    'clinical': ClinicalRepository(gateway),
    'laboratory': LaboratoryRepository(gateway),
    'finance': FinanceRepository(gateway),
    'common': CommonRepository(gateway),
  };
  final labels = <String, String>{};
  static const referenceSources = {
    'patient_id': 'patient.patients',
    'order_id': 'clinical.order_directory',
    'encounter_id': 'patient.encounter_board',
    'doctor_id': 'security.doctor_directory',
    'nurse_id': 'security.staff_directory',
    'user_id': 'security.staff_directory',
    'sender_id': 'security.staff_directory',
    'recipient_id': 'security.staff_directory',
    'entered_by': 'security.staff_directory',
    'ordered_by': 'security.staff_directory',
    'author_id': 'security.staff_directory',
    'recorded_by': 'security.staff_directory',
    'uploaded_by': 'security.staff_directory',
    'department_id': 'hospital.departments',
    'ward_id': 'hospital.wards',
    'head_nurse_id': 'security.staff_directory',
    'room_id': 'hospital.rooms',
    'service_id': 'hospital.services',
    'invoice_id': 'finance.invoices',
    'specimen_id': 'laboratory.lab_specimens',
  };
  Object display(String key, dynamic value) {
    if (value is Map || value is List) return value;
    if (value == null) return 'Not recorded';
    return labels['$key:$value'] ?? value.toString();
  }

  Future<void> _resolveLabels(
    List<HmsRecord> records,
    int generation,
    List<String>? columns,
  ) async {
    final pending = <String, Future<void>>{};
    for (final row in records) {
      for (final entry in referenceSources.entries) {
        if (columns != null && !columns.contains(entry.key)) continue;
        final id = row.text(entry.key);
        final cacheKey = '${entry.key}:$id';
        if (id.isEmpty ||
            labels.containsKey(cacheKey) ||
            pending.containsKey(cacheKey)) {
          continue;
        }
        final source = entry.value.split('.');
        pending[cacheKey] = repositories[source[0]]!
            .list(source[1], filters: {'id': id})
            .then((result) {
              if (!_closed &&
                  generation == _generation &&
                  result is AppSuccess<List<HmsRecord>> &&
                  result.data.isNotEmpty) {
                labels[cacheKey] = result.data.first.label;
              }
            });
      }
    }
    await Future.wait(pending.values);
    if (!_closed && generation == _generation) notifyListeners();
  }

  List<HmsRecord> rows = [];
  bool loading = false, saving = false, hasMore = false;
  String? error;
  int offset = 0, _generation = 0;
  bool _closed = false;
  void invalidate() {
    _generation++;
    offset = 0;
    rows = [];
    hasMore = false;
    loading = false;
    error = null;
    if (!_closed) notifyListeners();
  }

  Future<void> load(
    String schema,
    String table, {
    bool reset = true,
    String search = '',
    Map<String, dynamic> filters = const {},
    List<String>? columns,
  }) async {
    final generation = ++_generation;
    if (reset) {
      offset = 0;
      rows = [];
    }
    loading = true;
    error = null;
    notifyListeners();
    final result = await repositories[schema]!.list(
      table,
      offset: offset,
      search: search,
      filters: filters,
    );
    if (_closed || generation != _generation) return;
    switch (result) {
      case AppSuccess<List<HmsRecord>>(:final data):
        rows = data;
        hasMore = data.length == 50;
        _resolveLabels(rows, generation, columns);
      case AppFailure<List<HmsRecord>>(:final message):
        error = message;
    }
    loading = false;
    notifyListeners();
  }

  Future<AppResult<void>> save(
    String schema,
    String action,
    Map<String, dynamic> payload, {
    bool edge = false,
  }) async {
    if (saving) return const AppFailure('A save is already in progress.');
    saving = true;
    notifyListeners();
    try {
      return edge
          ? await gateway.staff(action, payload)
          : await repositories[schema]!.command(action, payload);
    } finally {
      saving = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
