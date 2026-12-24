import 'package:flutter_application_1/core/auth/input_rules.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_application_1/workspace/workflow_validation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart'
    show displayValue;
import 'package:flutter_application_1/workspace/audit_entry.dart';
import 'package:flutter_application_1/workspace/setup_choices.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/core/repositories/hospital_settings.dart';

void main() {
  final admin = pagesFor(UserRole.administrator).expand((p) => p.actions);
  test('admin create and edit rules block the screenshot inputs', () {
    for (final a in admin) {
      for (final f in a.fields) {
        if (['name', 'code', 'bed_number', 'room_number'].contains(f.key)) {
          expect(editError(f, 'qqqq'), isNotNull, reason: a.command);
        }
        if ([
          'bed_number',
          'room_number',
          'price',
          'daily_rate',
        ].contains(f.key)) {
          expect(editError(f, '111111111111'), isNotNull);
        }
        if (f.key == 'bed_capacity') {
          for (final bad in ['0', '-1', '51', '1.5', '1000000000']) {
            expect(validateField(f, bad), isNotNull);
          }
          for (final valid in ['1', '4', '50']) {
            expect(validateField(f, valid), isNull);
          }
        }
        if (f.key == 'category') expect(f.options, contains('general'));
        if (f.key == 'room_number') {
          expect(f.kind, 'integer');
          for (final n in ['1', '101', '9999']) {
            expect(validateField(f, n), isNull);
            expect(normalizeField(f, n), int.parse(n));
          }
          for (final n in [
            '',
            'A',
            'QA-2',
            '1B',
            '0',
            '01',
            ' 1',
            '+1',
            '-1',
            '1.5',
            '10000',
          ]) {
            expect(validateField(f, n), isNotNull, reason: n);
          }
        }
        if (f.key == 'bed_number') {
          for (final n in ['1', 'A', 'QA-2', 'DEMO-1']) {
            expect(validateField(f, n), isNull);
          }
          expect(validateField(f, '0'), isNotNull);
        }
      }
    }
  });
  test('department scope follows role and service type', () {
    expect(inferDepartmentType('DEMO Laboratory', 'QA-LAB'), 'laboratory');
    expect(inferDepartmentType('Pharmacy', 'PH'), 'support');
    expect(inferDepartmentType('Medicine', 'MED'), 'clinical');
    expect(departmentScope('save_ward', {}), 'clinical');
    expect(departmentScope('save_service', {'type': 'lab'}), 'laboratory');
    expect(
      departmentScope('save_service', {'type': 'consultation'}),
      'clinical',
    );
    expect(
      departmentScope('create-staff', {
        'roles': ['lab'],
      }),
      'laboratory',
    );
    expect(roomCapacity(HmsRecord({})), 4);
  });
  test('audit summary describes changes without raw JSON or hidden values', () {
    final entry = AuditEntry(
      HmsRecord({
        'user_id': 'user',
        'action': 'update',
        'table_name': 'hospital.rooms',
        'changes': {
          'before': {'bed_capacity': 4},
          'after': {'bed_capacity': 6, 'private_field': 'SECRET'},
          'fingerprint': 'SECRET',
        },
      }),
      'Admin',
    );
    expect(entry.area, 'Hospital / Rooms');
    expect(entry.actor, 'Admin');
    expect(entry.summary.single, contains('Bed Capacity'));
    expect(entry.summary.join(), isNot(contains('SECRET')));
  });
  final actions = UserRole.values
      .expand(pagesFor)
      .expand((page) => page.actions);
  final fields = actions
      .expand((a) => a.fields)
      .where((f) => f.options.isEmpty && f.source == null && f.kind != 'roles');
  FormFieldSpec field(String key) => fields.firstWhere((f) => f.key == key);
  test(
    'registration, specimen and component labels reject repeated letters',
    () {
      for (final key in ['emergency_contact_name', 'specimen_type']) {
        expect(editError(field(key), 'Qqqq'), isNotNull);
        expect(validateField(field(key), 'Example name'), isNull);
      }
      final component = actions.firstWhere(
        (a) => a.command == 'save_test_component',
      );
      for (final f in component.fields.where(
        (f) => ['code', 'name'].contains(f.key),
      )) {
        expect(editError(f, 'qQqQ'), isNotNull);
        expect(validateField(f, 'HbA1c'), isNull);
      }
      expect(validateField(field('barcode'), '00112233445566'), isNull);
      expect(validateField(field('content'), 'AAAA'), isNull);
    },
  );

  test('nested record details show labels and retain the complete text', () {
    final text = displayValue([
      {'kind': 'primary', 'text': 'Test finding'},
    ]);
    expect(text, contains('Kind  primary'));
    expect(text, contains('Text  Test finding'));
    expect(text, isNot(contains('{')));
  });

  test(
    'every editable workflow field across the seven workspaces has a limit',
    () {
      for (final f in fields) {
        expect(
          validateField(f, 'x' * (fieldLimit(f) + 1)),
          isNotNull,
          reason: f.key,
        );
        expect(
          validateField(f, '  '),
          f.required ? isNotNull : isNull,
          reason: f.key,
        );
      }
    },
  );
  test('roles match all singletons and only the two permitted pairs in both orders', () {
    for (final a in UserRole.values) {
      expect(validateRoles([a.value]), isNull);
      for (final b in UserRole.values) {
        final pair = [a.value, b.value]..sort();
        final allowed = [
          'billing,receptionist',
          'head_nurse,nurse',
        ].contains(pair.join(','));
        expect(validateRoles([a.value, b.value]) == null, allowed);
      }
    }
    for (final roles in [
      <String>[],
      ['unknown'],
      ['admin', 'doctor', 'billing'],
    ]) {
      expect(validateRoles(roles), isNotNull);
    }
  });
  test('identity formats allow international names and local identifiers', () {
    for (final key in ['phone', 'emergency_contact_phone']) {
      for (final value in [
        '03001234567',
        '+923001234567',
        '+92 300 123 4567',
        '0300-1234567',
      ]) {
        expect(validateField(field(key), value), isNull);
        expect(normalizeField(field(key), value), '+923001234567');
      }
      for (final value in [
        '03abc001234567',
        '0300--1234567',
        '030012345678',
        '+9203001234567',
        '04001234567',
      ]) {
        expect(validateField(field(key), value), isNotNull);
      }
    }
    expect(validateField(field('full_name'), "O'Neil-Smith"), isNull);
    expect(validateField(field('full_name'), '\u0639\u0644\u06cc'), isNull);
    expect(validateField(field('full_name'), '1234'), isNotNull);
    expect(validateField(field('cnic'), '12345-1234567-8'), isNull);
    expect(validateField(field('cnic'), '1-234512345678'), isNotNull);
    expect(validateField(field('date_of_birth'), '0000-01-01'), isNotNull);
    expect(validateField(field('date_of_birth'), '2024-02-29'), isNull);
    expect(validateField(field('employee_code'), 'EMP-12/A'), isNull);
    expect(validateField(field('employee_code'), 'AB' * 16), isNull);
    expect(validateField(field('employee_code'), 'E!1'), isNotNull);
    expect(validUsername('Root'), isFalse);
    expect(validUsername('---'), isFalse);
    expect(validUsername('one..two'), isFalse);
    expect(validateField(field('quantity'), '0.0001'), isNull);
    expect(validateField(field('quantity'), '9999999999.9999'), isNull);
    expect(validateField(field('quantity'), '0.33333'), isNotNull);
    expect(validateField(field('quantity'), '10000000000'), isNotNull);
    expect(newPasswordError('       ', ['fixture']), isNotNull);
    expect(newPasswordError('Fixture123', ['fixture']), isNotNull);
  });
  test('integer, decimal, money and observation checks', () {
    for (final key in [
      'bp_systolic',
      'bp_diastolic',
      'pulse',
      'respiratory_rate',
      'weight_kg',
      'quantity',
      'interval_minutes',
      'temperature',
      'spo2',
      'amount',
    ]) {
      for (final value in ['0', '-1', 'inf', 'NaN', '1e99', '0x10']) {
        expect(
          validateField(field(key), value),
          isNotNull,
          reason: '$key $value',
        );
      }
    }
    expect(validateField(field('pain_score'), '0'), isNull);
    expect(validateField(field('spo2'), '100.1'), isNotNull);
    expect(validateField(field('spo2'), '100'), isNull);
    expect(validateField(field('pulse'), '2147483648'), isNotNull);
    expect(validateField(field('low'), '-1.25'), isNull);
    expect(validateField(field('price'), '9999999.99'), isNull);
    expect(validateField(field('price'), '1000000000000'), isNotNull);
    expect(validateField(field('amount'), '1.005'), isNotNull);
    expect(
      workflowError('record_vitals', {'encounter_id': 'X', 'weight_kg': null}),
      isNotNull,
    );
    expect(
      workflowError('record_vitals', {'encounter_id': 'X', 'pain_score': 0}),
      isNull,
    );
  });
  test(
    'only actual observations count and paired pressures must be ordered',
    () {
      String? check(Map<String, dynamic> values) =>
          workflowError('record_vitals', values);
      expect(check({'other': 'metadata', 'consciousness': '  '}), isNotNull);
      expect(check({'triage_priority': 'green'}), isNull);
      expect(check({'pulse': 80}), isNull);
      expect(check({'bp_systolic': 120, 'bp_diastolic': 80}), isNull);
      for (final lower in [80, 120]) {
        expect(check({'bp_systolic': 80, 'bp_diastolic': lower}), isNotNull);
      }
      for (final score in ['0', '10']) {
        expect(validateField(field('pain_score'), score), isNull);
      }
      expect(validateField(field('pain_score'), '11'), isNotNull);
    },
  );
  test('the last scheduled dose must be an actual occurrence', () {
    String? check(String end, int interval) =>
        workflowError('configure_schedule', {
          'starts_at': '2026-01-01T12:00:00+05:00',
          'ends_at': end,
          'interval_minutes': interval,
        });
    expect(check('2026-01-01T13:30:00+05:00', 60), isNotNull);
    expect(check('2026-01-01T13:00:01+05:00', 60), isNotNull);
    expect(check('2026-01-01T13:00:00+05:00', 0), isNotNull);
    expect(check('2026-01-02T01:30:00+05:00', 90), isNull);
    expect(check('2026-01-08T10:40:00+05:00', 1), isNull);
    expect(check('2026-01-08T10:41:00+05:00', 1), isNotNull);
  });
  test('diagnoses fit the stored format and contain no embedded controls', () {
    expect(validateField(diagnosisField, 'primary: A\tB'), isNotNull);
    expect(validateField(diagnosisField, 'primary: A\r\nsecondary: B'), isNull);
    expect(validateField(diagnosisField, 'primary:${'a' * 31992}'), isNotNull);
    expect(validateField(diagnosisField, 'primary: ${'a' * 31991}'), isNull);
  });
  test('ordered times, partial limits and cash bounds', () {
    const time = '2026-01-01T12:00:00+05:00';
    expect(
      workflowError('configure_schedule', {
        'starts_at': time,
        'ends_at': time,
        'interval_minutes': 60,
      }),
      isNull,
    );
    for (final end in [
      '2026-01-01T11:00:00+05:00',
      '2026-02-01T12:00:00+05:00',
    ]) {
      expect(
        workflowError('configure_schedule', {
          'starts_at': time,
          'ends_at': end,
          'interval_minutes': 1,
        }),
        isNotNull,
      );
    }
    expect(
      workflowError('book_appointment', {
        'scheduled_at': time,
        'end_at': '2026-01-01T13:00:00+05:00',
      }, now: DateTime.utc(2027)),
      isNotNull,
    );
    expect(
      workflowError('save_test_component', {'critical_low': 3, 'high': 2}),
      isNotNull,
    );
    expect(
      workflowError('save_test_component', {'critical_low': -3, 'high': 2}),
      isNull,
    );
    expect(
      workflowError(
        'allocate_payment',
        {'amount': '12.01'},
        record: {'advance': 12},
        invoiceDue: 15,
      ),
      isNotNull,
    );
    expect(
      workflowError(
        'allocate_payment',
        {'amount': '12.01'},
        record: {'advance': 13},
        invoiceDue: 12,
      ),
      isNotNull,
    );
    expect(
      workflowError(
        'set_discount',
        {'discount': '10.00'},
        record: {'line_total': '9.99', 'discount': '0.01'},
      ),
      isNull,
    );
    expect(
      workflowError(
        'set_discount',
        {'discount': '10.01'},
        record: {'line_total': '9.99', 'discount': '0.01'},
      ),
      isNotNull,
    );
  });
}
