// Short-lived form input; password exists only in memory until the Edge Function call.
class StaffAccountDraft {
  const StaffAccountDraft({
    required this.fullName,
    required this.username,
    required this.password,
    required this.role,
    required this.status,
    this.contactPhone,
    this.departmentId,
    this.assignments = const [],
  });

  final String fullName;
  final String username;
  final String password;
  final String role;
  final String status;
  final String? contactPhone;
  final String? departmentId;
  final List<Map<String, dynamic>> assignments;
}
