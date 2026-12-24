import '../core/auth/input_rules.dart';
import '../core/auth/staff_profile.dart';
import '../core/repositories/hospital_settings.dart';
import 'catalog.dart';

const roleHint =
    'Choose one role, Receptionist + Billing, or Nurse + Head Nurse';
String? validateRoles(List<String> roles) =>
    validStaffRoles(roles) ? null : roleHint;

const _limits = {'low', 'high', 'critical_low', 'critical_high'};
const _observations = {
  'bp_systolic',
  'bp_diastolic',
  'temperature',
  'weight_kg',
  'pulse',
  'spo2',
  'respiratory_rate',
  'pain_score',
  'consciousness',
  'triage_priority',
};
const _positive = {
  'amount',
  'quantity',
  'interval_minutes',
  'weight_kg',
  'bp_systolic',
  'bp_diastolic',
  'pulse',
  'respiratory_rate',
  'temperature',
  'spo2',
};

int fieldLimit(FormFieldSpec field) => switch (field.key) {
  'username' => 30,
  'employee_code' => 32,
  'room_number' => 4,
  'bed_number' => 8,
  'bed_capacity' => 2,
  'name' when field.kind == 'setupName' => 80,
  'code' when field.kind == 'setupCode' => 16,
  'daily_rate' => 9,
  'price' => 10,
  'registration_number' || 'code' || 'component_code' => 64,
  'barcode' => 128,
  'full_name' || 'emergency_contact_name' => 160,
  'message' || 'reason' || 'definition_change_reason' || 'reaction' => 4000,
  'instructions' => 8000,
  'content' || 'diagnosis_data' => 32000,
  'address' || 'value' || 'reference_range' => 1000,
  _ => switch (field.kind) {
    'integer' => 10,
    'money' => 15,
    'number' => 32,
    'phone' => 16,
    'cnic' => 15,
    'date' => 10,
    'datetime' => 25,
    'password' => 128,
    'multiline' => 4000,
    _ => 200,
  },
};

// Reject the whole edit. Stripping individual characters from a paste could
// silently change an identifier, payment or measured value.
String? editError(FormFieldSpec field, String input) {
  if (input.isEmpty) return null;
  final value = input.trim();
  if (field.key == 'price' || field.key == 'daily_rate') {
    final price = field.key == 'price';
    if (!(price
            ? RegExp(r'^\d{0,7}(\.\d{0,2})?$')
            : RegExp(r'^\d{0,6}(\.\d{0,2})?$'))
        .hasMatch(value)) {
      return price
          ? 'Use up to 7 digits and 2 decimal places'
          : 'Use up to 6 digits and 2 decimal places';
    }
  }
  if (field.key == 'bed_capacity' && (int.tryParse(value) ?? 0) > 50) {
    return 'Use 1 to 50 beds';
  }
  if (field.kind == 'setupName' ||
      field.kind == 'setupCode' ||
      const [
        'bed_number',
        'designation',
        'specialization',
        'qualification',
        'full_name',
        'emergency_contact_name',
        'name',
        'code',
        'specimen_type',
        'employee_code',
        'registration_number',
      ].contains(field.key)) {
    if (RegExp(
      r'(\p{L})\1{3,}',
      unicode: true,
      caseSensitive: false,
    ).hasMatch(value)) {
      return 'Check the repeated letters';
    }
  }
  if (field.kind == 'setupName' &&
      (RegExp(r'\S{33}').hasMatch(value) ||
          RegExp(
            r'[^\p{L}\p{M}\p{N} .,/&()+\u2019\x27_-]',
            unicode: true,
          ).hasMatch(value))) {
    return 'Use a short name with standard punctuation';
  }
  if (field.kind == 'setupCode' &&
      !RegExp(r'^[A-Za-z0-9_-]*$').hasMatch(value)) {
    return 'Use letters, digits, hyphens or underscores';
  }
  if (field.key == 'room_number' &&
      !RegExp(r'^[1-9][0-9]{0,3}$').hasMatch(input)) {
    return 'Enter a room number from 1 to 9999 without leading zeros';
  }
  if (field.key == 'quantity' &&
      !RegExp(r'^\d{0,10}(\.\d{0,4})?$').hasMatch(value)) {
    return 'Use up to 10 digits and 4 decimal places';
  }
  if (field.key == 'bed_number' &&
      (!RegExp(r'^[A-Za-z0-9-]*$').hasMatch(value) ||
          RegExp(r'\d{4}').hasMatch(value))) {
    return 'Use a short bed label such as 1 or A-2';
  }
  final max = fieldLimit(field);
  if (input.length > max && input.runes.length > max) {
    return 'Use at most $max characters';
  }
  if (RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(input) ||
      (!['multiline', 'diagnoses'].contains(field.kind) &&
          RegExp(r'[\r\n\t]').hasMatch(input))) {
    return 'Remove control characters';
  }
  if (field.key == 'username' &&
      !RegExp(r'^[a-zA-Z0-9._-]*$').hasMatch(value)) {
    return 'Use letters, digits, dots, underscores or hyphens';
  }
  if (field.key == 'employee_code' &&
      !RegExp(r'^[a-zA-Z0-9._/-]*$').hasMatch(value)) {
    return 'Use letters, digits, dots, slashes, underscores or hyphens';
  }
  if (field.kind == 'phone' &&
      (!RegExp(r'^\+?[0-9 -]*$').hasMatch(value) ||
          value.replaceAll(RegExp(r'[ -]'), '').length >
              (value.startsWith('+') ? 13 : 11))) {
    return 'Use 03XXXXXXXXX or +923XXXXXXXXX';
  }
  if (field.kind == 'cnic' &&
      (!RegExp(r'^[0-9-]*$').hasMatch(value) ||
          value.replaceAll('-', '').length > 13)) {
    return 'Enter 13 CNIC digits';
  }
  if (field.kind == 'integer' && !RegExp(r'^[0-9]*$').hasMatch(value)) {
    return 'Use whole numbers only';
  }
  if (field.kind == 'money' &&
      !RegExp(r'^\d{0,12}(\.\d{0,2})?$').hasMatch(value)) {
    return 'Use up to 12 digits and 2 decimal places';
  }
  if (field.kind == 'number' &&
      !(_limits.contains(field.key)
              ? RegExp(r'^-?\d*\.?\d*$')
              : RegExp(r'^\d*\.?\d*$'))
          .hasMatch(value)) {
    return 'Enter a decimal number';
  }
  if (field.kind == 'date' && !RegExp(r'^[0-9-]*$').hasMatch(value) ||
      field.kind == 'datetime' && !RegExp(r'^[0-9 T:+-]*$').hasMatch(value)) {
    return 'Use the date format shown';
  }
  return null;
}

String? validateField(FormFieldSpec field, String input) {
  final invalid = editError(field, input);
  if (invalid != null) return invalid;
  final value = input.trim();
  if (value.isEmpty) {
    return field.required ? '${field.label} is required' : null;
  }
  if (field.kind == 'setupName' && value.runes.length < 2) {
    return 'Enter at least two characters';
  }
  if (field.kind == 'setupCode' &&
      !RegExp(r'^[A-Za-z0-9]+(?:[-_][A-Za-z0-9]+)*$').hasMatch(value)) {
    return 'Enter a code such as LAB-01';
  }
  if (field.key == 'bed_capacity' &&
      !RegExp(r'^(?:[1-9]|[1-4][0-9]|50)$').hasMatch(value)) {
    return 'Use 1 to 50 beds';
  }
  if (field.key == 'bed_number' &&
      (!RegExp(r'^(?:[a-zA-Z]{1,3}|[a-zA-Z]{0,5}-?[0-9]+[a-zA-Z]?)$')
              .hasMatch(value) ||
          value.startsWith('-') ||
          RegExp(r'^0+$').hasMatch(value))) {
    return 'Use a short label such as 1, A or QA-2';
  }
  if (field.key == 'username' && !validUsername(value)) {
    return 'Choose a non-reserved username of 3 to 30 characters';
  }
  if ([
        'full_name',
        'emergency_contact_name',
        'name',
        'specimen_type',
        'designation',
        'specialization',
        'qualification',
      ].contains(field.key) &&
      !RegExp(r'\p{L}', unicode: true).hasMatch(value)) {
    return 'Include a letter in ${field.label.toLowerCase()}';
  }
  if ([
        'employee_code',
        'registration_number',
        'code',
        'bed_number',
        'barcode',
      ].contains(field.key) &&
      !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(value)) {
    return 'Include a letter or digit';
  }
  if (field.key == 'employee_code' &&
      !RegExp(r'^[a-zA-Z0-9]').hasMatch(value)) {
    return 'Start the employee code with a letter or digit';
  }
  if (field.kind == 'diagnoses') {
    // Saving and reopening inserts a space after each colon.
    var storedLength = 0;
    for (final line in value.split('\n')) {
      final match = RegExp(r'^(primary|secondary):\s*(\S.*)$')
          .firstMatch(line.trim());
      if (match == null) {
        return 'Start each diagnosis with primary: or secondary: and enter its text';
      }
      final text = match[2]!;
      if (RegExp(r'[\r\t]').hasMatch(text)) {
        return 'Remove tabs and carriage returns inside a diagnosis';
      }
      if (storedLength > 0) storedLength++; // Newline between diagnoses.
      storedLength += match[1]!.length + 2 + text.runes.length;
    }
    if (storedLength > fieldLimit(field)) {
      return 'Keep diagnoses within 32000 characters including spaces after colons';
    }
  }
  if (field.kind == 'password' && (input.length < 8 || input.length > 128)) {
    return 'Use 8 to 128 characters';
  }
  if (field.kind == 'cnic' &&
      !RegExp(r'^(?:\d{13}|\d{5}-\d{7}-\d)$').hasMatch(value)) {
    return 'Use 13 digits or XXXXX-XXXXXXX-X';
  }
  if (field.kind == 'phone' &&
      !RegExp(r'^(?:03\d{2}|\+92[ -]?3\d{2})[ -]?\d{3}[ -]?\d{4}$')
          .hasMatch(value)) {
    return 'Use 03XXXXXXXXX or +923XXXXXXXXX';
  }
  if (field.kind == 'money' &&
      !RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(value)) {
    return 'Enter a nonnegative amount with up to 2 decimal places';
  }
  if (field.kind == 'integer' &&
      (int.tryParse(value) ?? double.infinity) > 2147483647) {
    return 'Enter a whole number up to 2147483647';
  }
  if (['number', 'money', 'integer'].contains(field.kind)) {
    final n = double.tryParse(value);
    if (n == null || !n.isFinite) return 'Enter a valid number';
    // The client serializes these fields as doubles. Do not round user input
    // into a different measurement on the way to the database.
    if (field.kind == 'number' &&
        value
                .replaceAll(RegExp(r'[-.]'), '')
                .replaceFirst(RegExp(r'^0+'), '')
                .length >
            15) {
      return 'Use up to 15 significant digits';
    }
    if (_positive.contains(field.key) && n <= 0) {
      return 'Enter a positive value';
    }
    if (field.key == 'spo2' && n > 100) return 'SpO2 cannot exceed 100%';
    if (field.key == 'pain_score' && n > 10) {
      return 'Use a pain score from 0 to 10';
    }
  }
  if (['date', 'datetime'].contains(field.kind)) {
    final pattern = field.kind == 'date'
        ? r'^\d{4}-\d{2}-\d{2}$'
        : r'^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(:\d{2})?([+]05:00)?$';
    if (!RegExp(pattern).hasMatch(value)) {
      return 'Use ${field.kind == 'date' ? 'YYYY-MM-DD' : 'YYYY-MM-DD HH:MM'}';
    }
    final year = int.parse(value.substring(0, 4));
    final month = int.parse(value.substring(5, 7));
    final day = int.parse(value.substring(8, 10));
    final date = DateTime.utc(year, month, day);
    if (year == 0 ||
        date.year != year ||
        date.month != month ||
        date.day != day ||
        (field.kind == 'datetime' &&
            (int.parse(value.substring(11, 13)) > 23 ||
                int.parse(value.substring(14, 16)) > 59 ||
                (value.length >= 19 &&
                    value[16] == ':' &&
                    int.parse(value.substring(17, 19)) > 59)))) {
      return 'Enter a valid calendar date and time';
    }
    if (field.key == 'date_of_birth' &&
        date.isAfter(DateTime.now().toUtc().add(const Duration(hours: 5)))) {
      return 'Date of birth cannot be in the future';
    }
  }
  return null;
}

dynamic normalizeField(FormFieldSpec field, String input) {
  if (field.kind == 'password') return input;
  final value = input.trim();
  if (field.kind == 'diagnoses') {
    return value.isEmpty
        ? []
        : value.split('\n').map((line) {
            final i = line.indexOf(':');
            return {
              'kind': line.substring(0, i).trim(),
              'text': line.substring(i + 1).trim(),
            };
          }).toList();
  }
  if (value.isEmpty) return null;
  if (field.kind == 'phone') {
    final phone = value.replaceAll(RegExp(r'[\s-]'), '');
    return phone.startsWith('03') ? '+92${phone.substring(1)}' : phone;
  }
  if (field.kind == 'cnic') return value.replaceAll('-', '');
  if (field.key == 'username') return value.toLowerCase();
  if (field.kind == 'setupCode' || field.key == 'bed_number') {
    return value.toUpperCase();
  }
  if (field.kind == 'integer') return int.parse(value);
  if (field.kind == 'number') return double.parse(value);
  if (field.kind == 'datetime') {
    return value.endsWith('+05:00')
        ? value
        : '${value.replaceAll(' ', 'T')}+05:00';
  }
  return value;
}

bool numericComponent(Map? definition) =>
    definition != null && _limits.any((k) => definition[k] != null);

// Server totals already have two decimal places. Compare in paisa.
int? _paisa(dynamic value) {
  final n = double.tryParse(value?.toString() ?? '');
  return n == null || !n.isFinite ? null : (n * 100).round();
}

String? workflowError(
  String command,
  Map<String, dynamic> data, {
  Map<String, dynamic>? record,
  dynamic invoiceDue,
  DateTime? now,
}) {
  switch (command) {
    case 'review_result':
    case 'assign_result_work':
      if (command == 'assign_result_work' ||
          const {'follow_up', 'repeat_test'}.contains(data['action'])) {
        if ((data['followup_owner_id']?.toString() ?? '').isEmpty) {
          return 'Choose an eligible doctor for this visit.';
        }
        final due = DateTime.tryParse(data['due_at']?.toString() ?? '');
        if (due == null || !due.isAfter(now ?? DateTime.now())) {
          return 'Choose a future due time for this request.';
        }
      }
    case 'save_department':
      final inferred = inferDepartmentType(data['name'], data['code']);
      if (inferred != 'clinical' && data['department_type'] != inferred) {
        return 'Choose the $inferred department type for this name or code.';
      }
    case 'rename-staff':
      if (data['username'] == record?['username']) {
        return 'Choose a different username.';
      }
    case 'record_vitals':
      if (!_observations.any(
        (key) => data[key]?.toString().trim().isNotEmpty == true,
      )) {
        return 'Record at least one observation or triage priority.';
      }
      final systolic = data['bp_systolic'] as int?;
      final diastolic = data['bp_diastolic'] as int?;
      if (systolic != null && diastolic != null && systolic <= diastolic) {
        return 'Systolic pressure must be higher than diastolic pressure.';
      }
    case 'book_follow_up':
    case 'reschedule_appointment':
    case 'book_appointment':
      final start = DateTime.parse(data['scheduled_at']);
      if (!DateTime.parse(data['end_at']).isAfter(start)) {
        return 'Choose an end time after the start time.';
      }
      if (!start.isAfter(now ?? DateTime.now())) {
        return 'Choose a future appointment time.';
      }
    case 'configure_schedule':
      final duration = DateTime.parse(data['ends_at'])
          .difference(DateTime.parse(data['starts_at']));
      if (duration.isNegative) {
        return 'The last dose cannot precede the first dose.';
      }
      final minutes = data['interval_minutes'] as int;
      if (minutes <= 0) return 'Enter a positive interval in minutes.';
      final intervalSeconds = minutes * 60;
      if (duration.inSeconds > intervalSeconds * 10000) {
        return 'The schedule exceeds 10,000 intervals. Review the times and interval.';
      }
      if (duration.inSeconds % intervalSeconds != 0) {
        return 'Choose a last dose time that falls on the prescribed interval.';
      }
    case 'save_test_component':
      num? previous;
      for (final key in ['critical_low', 'low', 'high', 'critical_high']) {
        final limit = data[key] as num?;
        if (limit == null) continue;
        if (previous != null && limit < previous) {
          return 'Check the order of critical low, lower, upper and critical high limits.';
        }
        previous = limit;
      }
    case 'request_correction':
      final remaining = _paisa(record?['amount']);
      final requested = _paisa(data['amount']);
      if (requested == null ||
          requested <= 0 ||
          remaining == null ||
          requested > remaining) {
        return 'Choose a positive amount within the remaining applied payment.';
      }
    case 'allocate_payment':
      final amount = _paisa(data['amount'])!;
      final advance = _paisa(record?['advance']);
      final due = _paisa(invoiceDue);
      if (advance != null && amount > advance) {
        return 'Allocation exceeds the available advance.';
      }
      if (due != null && amount > due) {
        return 'Allocation exceeds the invoice balance.';
      }
    case 'set_discount':
      final total = _paisa(record?['line_total']);
      if (total != null &&
          _paisa(data['discount'])! >
              total +
                  (_paisa(record?['discount']) ?? 0) -
                  (_paisa(record?['tax']) ?? 0)) {
        return 'Discount exceeds the line amount.';
      }
  }
  return null;
}
