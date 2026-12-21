import 'package:flutter_application_1/core/patient_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CNIC and B-Form inputs share a canonical 13-digit lookup key', () {
    expect(canonicalNationalId(' 12345-1234567-1 '), '1234512345671');
    expect(canonicalNationalId('1234512345671'), '1234512345671');
    expect(validateOptionalNationalId(null), isNull);
    expect(canonicalNationalId(''), isNull);
    expect(validateOptionalNationalId('unknown'), isNotNull);
    expect(validateOptionalNationalId('12345-12345671'), isNotNull);
  });

  test('optional Pakistani mobiles preserve the subscriber digits', () {
    for (final input in ['0300 1234567', '+92 (300) 1234567', '923001234567']) {
      expect(canonicalMobile(input), '+923001234567');
    }
    expect(validateOptionalMobile('  '), isNull);
    expect(canonicalMobile(''), isNull);
    expect(validateOptionalMobile('02112345678'), isNotNull);
    expect(validateOptionalMobile('+92300123456x'), isNotNull);
  });

  test('MR lookup accepts the issued prefix case insensitively', () {
    expect(isMedicalRecordNumber(' mr-01AB23CD45 '), isTrue);
    expect(isMedicalRecordNumber('MR-26-1234'), isTrue);
    expect(isMedicalRecordNumber('1234512345671'), isFalse);
    expect(isMedicalRecordNumber('MR-'), isFalse);
  });
}
