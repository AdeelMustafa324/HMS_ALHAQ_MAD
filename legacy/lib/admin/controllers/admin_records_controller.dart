// Loads and mutates Admin catalog, configuration, audit, and report tables.
import 'package:flutter/foundation.dart';

import '../../core/app_result.dart';
import '../../core/repositories/admin_repository.dart';
import '../models/admin_record_definition.dart';

class AdminRecordsController extends ChangeNotifier {
  AdminRecordsController(this._repository, this.definition);

  final AdminRepository _repository;
  final AdminRecordDefinition definition;

  List<Map<String, dynamic>> records = const [];
  bool isLoading = false;
  String? errorMessage;
  int _loadRequest = 0;

  Future<void> load({String? searchQuery}) async {
    final request = ++_loadRequest;
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    final result = await _repository.listAdminRecords(
      definition.table,
      orderBy: definition.orderBy,
      ascending: definition.table == 'admin_operational_report_summary',
      searchQuery: searchQuery,
    );
    if (request != _loadRequest) return;
    switch (result) {
      case AppSuccess<List<Map<String, dynamic>>>(:final data):
        records = data;
      case AppFailure<List<Map<String, dynamic>>>(:final message):
        errorMessage = message;
    }
    isLoading = false;
    notifyListeners();
  }

  Future<AppResult<void>> create(Map<String, dynamic> values) =>
      _perform(() => _repository.saveRecord(definition, values));

  Future<AppResult<void>> createWardWithCapacity(
    Map<String, dynamic> values,
  ) => _perform(() => _repository.createWardWithCapacity(values));

  Future<AppResult<void>> update(String id, Map<String, dynamic> values) =>
      _perform(() => _repository.saveRecord(definition, values, id: id));

  Future<AppResult<void>> delete(String id) =>
      _perform(() => _repository.deleteAdminRecord(definition.table, id));

  Future<AppResult<List<Map<String, dynamic>>>> loadReferenceOptions(
    String table, {
    String? selectedId,
  }) => _repository.listReferenceOptions(table, selectedId: selectedId);

  Future<AppResult<void>> _perform(
    Future<AppResult<void>> Function() operation,
  ) async {
    final result = await operation();
    switch (result) {
      case AppSuccess<void>():
        await load();
      case AppFailure<void>(:final message):
        errorMessage = message;
        notifyListeners();
    }
    return result;
  }
}
