import 'package:flutter_application_1/laboratory/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pending synthetic reference data never produces a clinical flag', () {
    final parameter = ParamDef.fromJson({
      'clinical_verification_required': true,
      'reference_high': 10,
      'critical_high': 20,
    });
    expect(parameter.hasReferenceRange, isFalse);
    expect(parameter.evaluate(21), isNull);
  });

  test('report uses its recorded unit and range after catalogue changes', () {
    final result = LabResult.fromJson({
      'reference_snapshot': {
        'clinical_verification_required': false,
        'unit': 'test units',
        'reference_low': 1,
        'reference_high': 10,
      },
    });
    expect(result.unit, 'test units');
    expect(result.range, '1 - 10');
    expect(LabResult.fromJson({}).range, 'Historical range unavailable');
  });
}
