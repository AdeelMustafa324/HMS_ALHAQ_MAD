// Staff account model used by the Admin staff page and host integration.
/// A staff account record.
class StaffMember {
  /// Unique identifier.
  final String id;

  /// Display name.
  final String fullName;

  /// Login name.
  final String username;

  /// Assigned role.
  final String role;

  /// Last login display value.
  final String lastActiveLogin;

  /// Account state.
  final String status;

  /// Whether this consultant account is linked to a doctor profile.
  final bool hasDoctorProfile;

  /// Creates a staff record.
  const StaffMember({
    required this.id,
    required this.fullName,
    required this.username,
    required this.role,
    required this.lastActiveLogin,
    required this.status,
    this.hasDoctorProfile = false,
  });

  /// Creates a record from an API map.
  factory StaffMember.fromJson(Map<String, dynamic> json) => StaffMember(
    id: json['id'] as String? ?? '',
    fullName: json['full_name'] as String? ?? json['fullName'] as String? ?? '',
    username: json['username'] as String? ?? '',
    role: json['role'] as String? ?? '',
    lastActiveLogin:
        json['last_login_at'] as String? ??
        json['lastActiveLogin'] as String? ??
        'Never',
    status: json['status'] as String? ?? '',
    hasDoctorProfile:
        json['has_doctor_profile'] as bool? ??
        ((json['doctors'] as List?)?.isNotEmpty ?? false),
  );

  /// Converts this record to an API map.
  Map<String, dynamic> toJson() => {
    'id': id,
    'full_name': fullName,
    'username': username,
    'role': role,
    'last_login_at': lastActiveLogin,
    'status': status,
    'has_doctor_profile': hasDoctorProfile,
  };

  /// Copies this record with replacements.
  StaffMember copyWith({
    String? id,
    String? fullName,
    String? username,
    String? role,
    String? lastActiveLogin,
    String? status,
    bool? hasDoctorProfile,
  }) => StaffMember(
    id: id ?? this.id,
    fullName: fullName ?? this.fullName,
    username: username ?? this.username,
    role: role ?? this.role,
    lastActiveLogin: lastActiveLogin ?? this.lastActiveLogin,
    status: status ?? this.status,
    hasDoctorProfile: hasDoctorProfile ?? this.hasDoctorProfile,
  );
}
