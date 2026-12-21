enum Priority { routine, stat }

enum OrderStatus { pending, inProgress, completed, cancelled }

enum Flag { unverified, normal, low, high, criticalLow, criticalHigh }

extension FlagX on Flag {
  bool get isNormal => this == Flag.normal;
  bool get isCritical => this == Flag.criticalLow || this == Flag.criticalHigh;

  String get label => switch (this) {
    Flag.unverified => 'No reference range set',
    Flag.normal => 'Normal Range',
    Flag.low => 'ABNORMAL / LOW VALUE',
    Flag.high => 'ABNORMAL / HIGH VALUE',
    Flag.criticalLow => 'CRITICAL / LOW VALUE',
    Flag.criticalHigh => 'CRITICAL / HIGH VALUE',
  };

  String get pdfLabel => switch (this) {
    Flag.unverified => 'Unverified',
    Flag.normal => 'Normal',
    Flag.low => 'LOW',
    Flag.high => 'HIGH',
    Flag.criticalLow => 'CRITICAL LOW',
    Flag.criticalHigh => 'CRITICAL HIGH',
  };

  static Flag? parse(String? value) => switch (value) {
    'normal' => Flag.normal,
    'low' => Flag.low,
    'high' => Flag.high,
    'critical_low' => Flag.criticalLow,
    'critical_high' => Flag.criticalHigh,
    _ => null,
  };
}

String fmtNum(double value) => value == value.truncateToDouble()
    ? value.toInt().toString()
    : value.toString();

String fmtDateTime(DateTime? date) {
  if (date == null) return '—';
  final local = date.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month/${local.year}  '
      '${hour.toString().padLeft(2, '0')}:$minute '
      '${local.hour >= 12 ? 'PM' : 'AM'}';
}

class ParamDef {
  const ParamDef({
    required this.name,
    required this.unit,
    this.id,
    this.low,
    this.high,
    this.critLow,
    this.critHigh,
  });

  final String? id;
  final String name;
  final String unit;
  final double? low;
  final double? high;
  final double? critLow;
  final double? critHigh;

  bool get hasReferenceRange => low != null || high != null;

  String get range {
    if (!hasReferenceRange) return 'No reference range set';
    return '${low == null ? '—' : fmtNum(low!)} - '
        '${high == null ? '—' : fmtNum(high!)}';
  }

  Flag? evaluate(double value) {
    if (critLow != null && value < critLow!) return Flag.criticalLow;
    if (critHigh != null && value > critHigh!) return Flag.criticalHigh;
    if (low != null && value < low!) return Flag.low;
    if (high != null && value > high!) return Flag.high;
    if (hasReferenceRange) return Flag.normal;
    return null;
  }

  factory ParamDef.fromJson(Map<String, dynamic> json) {
    final approved = json['clinical_verification_required'] == false;
    double? threshold(String key) =>
        approved ? (json[key] as num?)?.toDouble() : null;
    return ParamDef(
      id: json['id'] as String?,
      name: json['name'] as String? ?? '',
      unit: json['unit'] as String? ?? '',
      low: threshold('reference_low'),
      high: threshold('reference_high'),
      critLow: threshold('critical_low'),
      critHigh: threshold('critical_high'),
    );
  }
}

class LabResult {
  const LabResult({
    required this.parameterName,
    required this.value,
    required this.flag,
    this.unit = '',
    this.range,
    this.observations = '',
  });

  final String parameterName;
  final String value;
  final String unit;
  final String? range;
  final Flag? flag;
  final String observations;

  factory LabResult.fromJson(Map<String, dynamic> json) {
    final parameter = _firstMap(json['reference_snapshot']);
    return LabResult(
      parameterName: json['parameter_name'] as String? ?? '',
      value: json['result_value'] as String? ?? '',
      unit: parameter?['unit'] as String? ?? '',
      range: parameter == null
          ? 'Historical range unavailable'
          : ParamDef.fromJson(parameter).range,
      flag: FlagX.parse(json['flag'] as String?),
      observations: json['observations'] as String? ?? '',
    );
  }
}

class LabOrder {
  LabOrder({
    required this.id,
    required this.patientName,
    required this.patientId,
    required this.testName,
    required this.doctor,
    required this.priority,
    required this.orderedAt,
    required this.status,
    required this.params,
    required this.results,
    this.doctorId,
    this.observations = '',
    this.completedAt,
  });

  final String id;
  final String patientName;
  final String patientId;
  final String testName;
  final String doctor;
  final String? doctorId;
  final Priority priority;
  final DateTime? orderedAt;
  final DateTime? completedAt;
  final OrderStatus status;
  final List<ParamDef> params;
  final List<LabResult> results;
  final String observations;

  bool get hasCriticalResult =>
      results.any((result) => result.flag?.isCritical == true);

  factory LabOrder.fromJson(Map<String, dynamic> json) {
    final test = _firstMap(json['lab_tests']) ?? const <String, dynamic>{};
    final encounter =
        _firstMap(json['encounters']) ?? const <String, dynamic>{};
    final patient =
        _firstMap(encounter['patients']) ?? const <String, dynamic>{};
    final doctor = _firstMap(encounter['doctors']) ?? const <String, dynamic>{};
    final rawParams = test['lab_test_parameters'] as List? ?? const [];
    final params = rawParams
        .whereType<Map>()
        .map((row) => ParamDef.fromJson(Map<String, dynamic>.from(row)))
        .toList();
    if (params.isEmpty) {
      params.add(ParamDef(name: test['name'] as String? ?? 'Result', unit: ''));
    }
    final rawResults = json['lab_results'] as List? ?? const [];
    final status = switch (json['status']) {
      'in_progress' => OrderStatus.inProgress,
      'completed' => OrderStatus.completed,
      'cancelled' => OrderStatus.cancelled,
      _ => OrderStatus.pending,
    };
    return LabOrder(
      id: json['id'] as String,
      patientName: patient['full_name'] as String? ?? 'Patient',
      patientId:
          patient['medical_record_number'] as String? ??
          encounter['patient_id']?.toString() ??
          '',
      testName: test['name'] as String? ?? 'Investigation',
      doctor: doctor['full_name'] as String? ?? 'Doctor',
      doctorId: encounter['doctor_id'] as String?,
      priority: json['priority'] == 'stat' ? Priority.stat : Priority.routine,
      orderedAt: DateTime.tryParse(json['ordered_at']?.toString() ?? ''),
      completedAt: DateTime.tryParse(json['completed_at']?.toString() ?? ''),
      status: status,
      params: params,
      results: rawResults
          .whereType<Map>()
          .map((row) => LabResult.fromJson(Map<String, dynamic>.from(row)))
          .toList(),
      observations: rawResults
          .whereType<Map>()
          .map((row) => row['observations'] as String? ?? '')
          .where((value) => value.isNotEmpty)
          .join('\n'),
    );
  }
}

Map<String, dynamic>? _firstMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  if (value is List && value.isNotEmpty && value.first is Map) {
    return Map<String, dynamic>.from(value.first as Map);
  }
  return null;
}
