// Doctor profile model used by the Admin doctors page.
/// A doctor registry record.
class Doctor {
  /// Unique identifier.
  final String id;

  /// Full name.
  final String fullName;

  /// Category.
  final String category;

  /// Specialty.
  final String specialization;

  /// Profile state.
  final String status;

  /// Creates a doctor record.
  const Doctor({
    required this.id,
    required this.fullName,
    required this.category,
    required this.specialization,
    required this.status,
  });

  /// Creates a doctor from an API map.
  factory Doctor.fromJson(Map<String, dynamic> json) => Doctor(
    id: json['id'] as String? ?? '',
    fullName: json['fullName'] as String? ?? '',
    category: json['category'] as String? ?? '',
    specialization: json['specialization'] as String? ?? '',
    status: json['status'] as String? ?? '',
  );

  /// Converts this doctor to an API map.
  Map<String, dynamic> toJson() => {
    'id': id,
    'fullName': fullName,
    'category': category,
    'specialization': specialization,
    'status': status,
  };

  /// Copies this doctor with replacements.
  Doctor copyWith({
    String? id,
    String? fullName,
    String? category,
    String? specialization,
    String? status,
  }) => Doctor(
    id: id ?? this.id,
    fullName: fullName ?? this.fullName,
    category: category ?? this.category,
    specialization: specialization ?? this.specialization,
    status: status ?? this.status,
  );
}
