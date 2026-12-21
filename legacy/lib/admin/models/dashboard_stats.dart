// Dashboard metric models used by the Admin dashboard.
/// A dashboard summary value.
class DashboardStats {
  /// Registrations value.
  final String registrations;

  /// Occupancy value.
  final String occupancyRate;

  /// Revenue value.
  final String revenue;

  /// Active operating theatre cases.
  final String activeOtCases;

  /// Creates dashboard statistics.
  const DashboardStats({
    required this.registrations,
    required this.occupancyRate,
    required this.revenue,
    required this.activeOtCases,
  });

  /// Creates stats from an API map.
  factory DashboardStats.fromJson(Map<String, dynamic> json) => DashboardStats(
    registrations: json['registrations'] as String? ?? '',
    occupancyRate: json['occupancyRate'] as String? ?? '',
    revenue: json['revenue'] as String? ?? '',
    activeOtCases: json['activeOtCases'] as String? ?? '',
  );

  /// Converts stats to an API map.
  Map<String, dynamic> toJson() => {
    'registrations': registrations,
    'occupancyRate': occupancyRate,
    'revenue': revenue,
    'activeOtCases': activeOtCases,
  };

  /// Copies stats with replacements.
  DashboardStats copyWith({
    String? registrations,
    String? occupancyRate,
    String? revenue,
    String? activeOtCases,
  }) => DashboardStats(
    registrations: registrations ?? this.registrations,
    occupancyRate: occupancyRate ?? this.occupancyRate,
    revenue: revenue ?? this.revenue,
    activeOtCases: activeOtCases ?? this.activeOtCases,
  );
}
