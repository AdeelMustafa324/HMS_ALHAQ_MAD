// Activity log model used by the Admin dashboard.
/// A dashboard activity log entry.
class ActivityLogEntry {
  /// Time display.
  final String time;

  /// Actor username.
  final String username;

  /// Category label.
  final String category;

  /// Description.
  final String description;

  /// Creates an activity entry.
  const ActivityLogEntry({
    required this.time,
    required this.username,
    required this.category,
    required this.description,
  });

  /// Creates an entry from an API map.
  factory ActivityLogEntry.fromJson(Map<String, dynamic> json) =>
      ActivityLogEntry(
        time: json['time'] as String? ?? '',
        username: json['username'] as String? ?? '',
        category: json['category'] as String? ?? '',
        description: json['description'] as String? ?? '',
      );

  /// Converts this entry to an API map.
  Map<String, dynamic> toJson() => {
    'time': time,
    'username': username,
    'category': category,
    'description': description,
  };

  /// Copies this entry with replacements.
  ActivityLogEntry copyWith({
    String? time,
    String? username,
    String? category,
    String? description,
  }) => ActivityLogEntry(
    time: time ?? this.time,
    username: username ?? this.username,
    category: category ?? this.category,
    description: description ?? this.description,
  );
}
