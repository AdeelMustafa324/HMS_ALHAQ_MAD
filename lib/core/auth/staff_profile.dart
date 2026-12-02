// Authenticated staff identity and database role used for application routing.
enum UserRole {
  administrator,
  consultant,
  laboratory,
  receptionist,
  nurse,
  headNurse,
  medicalOfficer,
}

extension UserRoleLabel on UserRole {
  String get label => switch (this) {
    UserRole.administrator => 'Administrator',
    UserRole.consultant => 'Consultant',
    UserRole.laboratory => 'Laboratory',
    UserRole.receptionist => 'Receptionist',
    UserRole.nurse => 'Nurse',
    UserRole.headNurse => 'Head Nurse',
    UserRole.medicalOfficer => 'Medical Officer',
  };

  static UserRole? parse(String value) => switch (value) {
    'admin' => UserRole.administrator,
    'consultant' => UserRole.consultant,
    'lab' => UserRole.laboratory,
    'receptionist' => UserRole.receptionist,
    'nurse' => UserRole.nurse,
    'head_nurse' => UserRole.headNurse,
    'medical_officer' => UserRole.medicalOfficer,
    _ => null,
  };
}

class StaffProfile {
  const StaffProfile({
    required this.id,
    required this.username,
    required this.fullName,
    required this.role,
    required this.mustChangePassword,
  });

  final String id;
  final String username;
  final String fullName;
  final UserRole role;
  final bool mustChangePassword;

  factory StaffProfile.fromJson(Map<String, dynamic> json) {
    final role = UserRoleLabel.parse(json['role'] as String? ?? '');
    if (role == null) {
      throw const FormatException('The staff account has an unsupported role.');
    }
    if (json['status'] != 'active') {
      throw const FormatException('This staff account is disabled.');
    }

    return StaffProfile(
      id: json['id'] as String,
      username: json['username'] as String,
      fullName: json['full_name'] as String,
      role: role,
      mustChangePassword: json['must_change_password'] as bool? ?? false,
    );
  }
}
