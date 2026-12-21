enum UserRole {
  administrator,
  receptionist,
  doctor,
  nurse,
  headNurse,
  laboratory,
  billing,
}

extension UserRoleLabel on UserRole {
  String get value => switch (this) {
    UserRole.administrator => 'admin',
    UserRole.receptionist => 'receptionist',
    UserRole.doctor => 'doctor',
    UserRole.nurse => 'nurse',
    UserRole.headNurse => 'head_nurse',
    UserRole.laboratory => 'lab',
    UserRole.billing => 'billing',
  };
  String get label => switch (this) {
    UserRole.administrator => 'Administrator',
    UserRole.receptionist => 'Receptionist',
    UserRole.doctor => 'Doctor',
    UserRole.nurse => 'Nurse',
    UserRole.headNurse => 'Head Nurse',
    UserRole.laboratory => 'Laboratory',
    UserRole.billing => 'Billing',
  };
  static UserRole? parse(String value) {
    for (final role in UserRole.values) {
      if (role.value == value) return role;
    }
    return null;
  }
}

bool validStaffRoles(List<String> roles) {
  if (roles.length == 1) return UserRoleLabel.parse(roles.single) != null;
  return roles.length == 2 &&
      (roles.toSet().containsAll(['receptionist', 'billing']) ||
          roles.toSet().containsAll(['nurse', 'head_nurse']));
}

class StaffProfile {
  const StaffProfile({
    required this.id,
    required this.username,
    required this.fullName,
    required this.roles,
    required this.mustChangePassword,
    this.departmentId,
    this.designation,
  });
  final String id, username, fullName;
  final List<UserRole> roles;
  final bool mustChangePassword;
  final String? departmentId, designation;
  factory StaffProfile.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic> appMetadata = const {},
  }) {
    if (json['status'] != 'active') {
      throw const FormatException(
        'This staff account is inactive. Contact an administrator.',
      );
    }
    final values = json['roles'];
    if (values is! List ||
        !validStaffRoles(values.whereType<String>().toList()) ||
        values.any((v) => v is! String)) {
      throw const FormatException(
        'This account needs a valid staff role assignment.',
      );
    }
    final roles = values
        .cast<String>()
        .map((v) => UserRoleLabel.parse(v)!)
        .toList();
    return StaffProfile(
      id: json['id'] as String,
      username: json['username'] as String,
      fullName: json['full_name'] as String,
      roles: List.unmodifiable(roles),
      mustChangePassword: appMetadata['must_change_password'] == true,
      departmentId: json['department_id'] as String?,
      designation: json['designation'] as String?,
    );
  }
}
