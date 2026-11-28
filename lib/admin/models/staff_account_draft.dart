// Short-lived form input; password exists only in memory until the Edge Function call.
class StaffAccountDraft {
  const StaffAccountDraft({
    required this.fullName,
    required this.username,
    required this.password,
    required this.role,
    required this.status,
  });

  final String fullName;
  final String username;
  final String password;
  final String role;
  final String status;
}
