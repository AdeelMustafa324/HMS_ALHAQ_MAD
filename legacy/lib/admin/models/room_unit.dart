// Spatial unit model used by the Admin rooms page.
/// A room, ward, or operational space.
class RoomUnit {
  /// Unique identifier.
  final String id;

  /// Room or ward number.
  final String unitNumber;

  /// Unit type.
  final String type;

  /// Daily rate.
  final String dailyRate;

  /// Availability state.
  final String status;

  /// Creates a spatial unit.
  const RoomUnit({
    required this.id,
    required this.unitNumber,
    required this.type,
    required this.dailyRate,
    required this.status,
  });

  /// Creates a unit from an API map.
  factory RoomUnit.fromJson(Map<String, dynamic> json) => RoomUnit(
    id: json['id'] as String? ?? '',
    unitNumber: json['unitNumber'] as String? ?? '',
    type: json['type'] as String? ?? '',
    dailyRate: json['dailyRate'] as String? ?? '',
    status: json['status'] as String? ?? '',
  );

  /// Converts this unit to an API map.
  Map<String, dynamic> toJson() => {
    'id': id,
    'unitNumber': unitNumber,
    'type': type,
    'dailyRate': dailyRate,
    'status': status,
  };

  /// Copies this unit with replacements.
  RoomUnit copyWith({
    String? id,
    String? unitNumber,
    String? type,
    String? dailyRate,
    String? status,
  }) => RoomUnit(
    id: id ?? this.id,
    unitNumber: unitNumber ?? this.unitNumber,
    type: type ?? this.type,
    dailyRate: dailyRate ?? this.dailyRate,
    status: status ?? this.status,
  );
}
