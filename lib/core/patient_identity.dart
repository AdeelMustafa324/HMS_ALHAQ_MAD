String? canonicalNationalId(String value) {
  final text = value.trim();
  if (!RegExp(r'^(?:[0-9]{13}|[0-9]{5}-[0-9]{7}-[0-9])$').hasMatch(text)) {
    return null;
  }
  return text.replaceAll('-', '');
}

String displayNationalId(String? value) {
  if (value == null || value.isEmpty) return 'Not provided';
  final digits = canonicalNationalId(value);
  if (digits == null) return value;
  return '${digits.substring(0, 5)}-${digits.substring(5, 12)}-${digits[12]}';
}

String? canonicalMobile(String value) {
  final compact = value.replaceAll(RegExp(r'[\s()-]'), '');
  if (!RegExp(r'^(?:0|\+92|92)3[0-9]{9}$').hasMatch(compact)) return null;
  return '+92${compact.substring(compact.length - 10)}';
}

String? validateOptionalNationalId(String? value) =>
    (value ?? '').trim().isEmpty || canonicalNationalId(value!) != null
    ? null
    : 'Enter a 13-digit CNIC or B-Form number';

String? validateOptionalMobile(String? value) =>
    (value ?? '').trim().isEmpty || canonicalMobile(value!) != null
    ? null
    : 'Enter a Pakistani mobile number, e.g. 03001234567';

bool isMedicalRecordNumber(String value) =>
    RegExp(r'^MR-[A-Z0-9]+(?:-[A-Z0-9]+)*$')
        .hasMatch(value.trim().toUpperCase());
