// Staff state and server-mediated credential operations.
import 'package:flutter/foundation.dart';

import '../../core/app_result.dart';
import '../../core/repositories/admin_repository.dart';
import '../models/staff_account_draft.dart';
import '../models/staff_member.dart';

class StaffController extends ChangeNotifier {
  StaffController(this._repository);

  final AdminRepository _repository;
  List<StaffMember> _allStaff = const [];
  List<StaffMember> staff = const [];
  String _query = '';

  bool isLoading = false;
  String? errorMessage;

  Future<void> load() async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    final result = await _repository.listStaff();
    switch (result) {
      case AppSuccess<List<StaffMember>>(:final data):
        _allStaff = data;
        _applySearch();
      case AppFailure<List<StaffMember>>(:final message):
        errorMessage = message;
    }
    isLoading = false;
    notifyListeners();
  }

  void search(String query) {
    _query = query.trim().toLowerCase();
    _applySearch();
    notifyListeners();
  }

  Future<AppResult<StaffMember>> add(StaffAccountDraft draft) async {
    final result = await _repository.createStaff(draft);
    switch (result) {
      case AppSuccess<StaffMember>():
        await load();
      case AppFailure<StaffMember>(:final message):
        errorMessage = message;
        notifyListeners();
    }
    return result;
  }

  Future<AppResult<void>> resetPassword(
    StaffMember member,
    String password,
  ) => _perform(
    () => _repository.resetStaffPassword(member.id, password),
  );

  Future<AppResult<void>> setStatus(StaffMember member, String status) =>
      _perform(() => _repository.setStaffStatus(member.id, status));

  Future<AppResult<void>> delete(StaffMember member) =>
      _perform(() => _repository.deleteStaff(member.id));

  Future<AppResult<void>> _perform(
    Future<AppResult<void>> Function() action,
  ) async {
    final result = await action();
    switch (result) {
      case AppSuccess<void>():
        await load();
      case AppFailure<void>(:final message):
        errorMessage = message;
        notifyListeners();
    }
    return result;
  }

  void _applySearch() {
    if (_query.isEmpty) {
      staff = _allStaff;
      return;
    }
    staff = _allStaff.where((member) {
      return member.fullName.toLowerCase().contains(_query) ||
          member.username.toLowerCase().contains(_query) ||
          member.role.toLowerCase().contains(_query) ||
          member.status.toLowerCase().contains(_query);
    }).toList();
  }
}
