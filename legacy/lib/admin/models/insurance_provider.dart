// Insurance provider model used by the Admin insurance page.
/// An insurance provider record.
class InsuranceProvider {
  /// Unique identifier.
  final String id;

  /// Provider name.
  final String name;

  /// Plan types display value.
  final String planTypes;

  /// Contact information.
  final String contactInfo;

  /// Provider state.
  final String status;

  /// Creates an insurance provider.
  const InsuranceProvider({
    required this.id,
    required this.name,
    required this.planTypes,
    required this.contactInfo,
    required this.status,
  });

  /// Creates a provider from an API map.
  factory InsuranceProvider.fromJson(Map<String, dynamic> json) =>
      InsuranceProvider(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        planTypes: json['planTypes'] as String? ?? '',
        contactInfo: json['contactInfo'] as String? ?? '',
        status: json['status'] as String? ?? '',
      );

  /// Converts this provider to an API map.
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'planTypes': planTypes,
    'contactInfo': contactInfo,
    'status': status,
  };

  /// Copies this provider with replacements.
  InsuranceProvider copyWith({
    String? id,
    String? name,
    String? planTypes,
    String? contactInfo,
    String? status,
  }) => InsuranceProvider(
    id: id ?? this.id,
    name: name ?? this.name,
    planTypes: planTypes ?? this.planTypes,
    contactInfo: contactInfo ?? this.contactInfo,
    status: status ?? this.status,
  );
}
