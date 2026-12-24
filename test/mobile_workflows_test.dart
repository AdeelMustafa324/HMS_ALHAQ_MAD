import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/core/app_result.dart';
import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/core/theme/hms_theme.dart';
import 'package:flutter_application_1/workspace/workspace_shell.dart';

HmsRecord _visit(
  String id,
  String state, {
  String doctor = 'doctor',
  String? mr,
}) => HmsRecord({
  'id': id,
  'patient_id': 'person-$id',
  'full_name': 'Patient $id',
  'mr_number': mr ?? 'MR-$id',
  'doctor_id': doctor,
  'status': 'open',
  'type': 'opd',
  'priority': 'urgent',
  'queue_status': state,
  'token_number': 6,
  'waiting_minutes': 18,
  'allergy_status': 'none_known',
});

class _MobileGateway implements DataGateway {
  List<HmsRecord> visits = [
    _visit('one', 'in_consultation'),
    _visit('two', 'called'),
    _visit('three', 'waiting'),
  ];
  List<HmsRecord>? overrideLookup;
  bool lookupFails = false;
  List<HmsRecord> review = [];
  final writes = <(String, String)>[];

  @override
  bool get connected => true;

  @override
  Future<AppResult<List<HmsRecord>>> list(
    String schema,
    String table, {
    int offset = 0,
    Map<String, dynamic> filters = const {},
    String search = '',
  }) async {
    if (table == 'notification_summary') {
      return AppSuccess([
        HmsRecord({'unread': 1, 'critical': 0}),
      ]);
    }
    if (table == 'dashboard') {
      return AppSuccess([
        HmsRecord({'id': 'visits', 'metric': 'Visits today', 'value': 52}),
        HmsRecord({'id': 'waiting', 'metric': 'Waiting', 'value': 7}),
        HmsRecord({'id': 'admitted', 'metric': 'Admitted', 'value': 12}),
        HmsRecord({'id': 'available', 'metric': 'Available beds', 'value': 41}),
        HmsRecord({'id': 'occupied', 'metric': 'Occupied beds', 'value': 10}),
        HmsRecord({
          'id': 'cash',
          'metric': 'Cash received today (PKR)',
          'value': '26850.50',
        }),
      ]);
    }
    if (table == 'transition_review') return AppSuccess(review);
    if (table != 'encounter_board') return const AppSuccess([]);
    if (filters['queue_status'] == 'in_consultation') {
      expect(filters, {
        'queue_status': 'in_consultation',
        'doctor_id': 'doctor',
        'status': 'open',
      });
      expect(search, isEmpty);
      expect(offset, 0);
      if (lookupFails) return const AppFailure('Offline');
      if (overrideLookup != null) return AppSuccess(overrideLookup!);
    }
    return AppSuccess(
      visits
          .where(
            (row) =>
                filters.entries.every((f) => row.values[f.key] == f.value) &&
                (search.isEmpty || row.mrNumber.contains(search)),
          )
          .toList(),
    );
  }

  @override
  Future<AppResult<void>> command(
    String schema,
    String action,
    Map<String, dynamic> payload,
  ) async {
    final id = payload['id'] as String;
    writes.add((action, id));
    if (action == 'call' || action == 'start_consultation') {
      visits = [
        for (final old in visits)
          if (old.id == id)
            _visit(id, action == 'call' ? 'called' : 'in_consultation')
          else
            old,
      ];
    }
    return CommandSaved(id);
  }

  @override
  Future<AppResult<void>> staff(String action, Map<String, dynamic> payload) =>
      throw UnimplementedError();
}

Future<void> _open(
  WidgetTester t,
  _MobileGateway gateway, {
  List<UserRole> roles = const [UserRole.doctor],
  Size size = const Size(360, 760),
  double scale = 1,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: buildHmsTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: WorkspaceShell(
        gateway: gateway,
        onLogout: () {},
        profile: StaffProfile(
          id: roles.first.value,
          username: 'example',
          fullName: 'Example User',
          roles: roles,
          mustChangePassword: false,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _press(WidgetTester t, String label) async {
  final target = find.text(label).last;
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

void main() {
  testWidgets(
    'search never hides the current consultation or starts another visit',
    (t) async {
      final gateway = _MobileGateway();
      await _open(t, gateway);
      await t.enterText(find.byType(TextField), 'MR-two');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Patient one'), findsOneWidget);
      expect(find.text('Patient three'), findsNothing);
      await _press(t, 'Start consultation');
      expect(find.text('One consultation is open'), findsOneWidget);
      await _press(t, 'Resume current visit');
      expect(find.text('Current consultation').hitTestable(), findsOneWidget);
      expect(find.text('Patient one').hitTestable(), findsOneWidget);
      await _press(t, 'Complete visit');
      expect(find.text('Patient one').hitTestable(), findsOneWidget);
      await _press(t, 'Cancel');
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    'calling from Waiting list keeps the same visit through start and cancel',
    (t) async {
      final gateway = _MobileGateway()..visits = [_visit('three', 'waiting')];
      await _open(t, gateway);
      await _press(t, 'Waiting list');
      await _press(t, 'Call patient');
      expect(gateway.writes, isEmpty);
      await _press(t, 'Call patient');
      expect(find.text('Patient called'), findsOneWidget);
      await _press(t, 'Cancel');
      expect(gateway.writes, [('call', 'three')]);
      expect(find.text('Patient three'), findsOneWidget);
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Called'))
            .selected,
        isTrue,
      );
      await _press(t, 'Start consultation');
      await _press(t, 'Start consultation');
      expect(find.text('Consultation started'), findsOneWidget);
      expect(gateway.writes, [
        ('call', 'three'),
        ('start_consultation', 'three'),
      ]);
    },
  );

  for (final scenario in [
    'network failure',
    'wrong doctor',
    'no identity',
    'two active records',
  ]) {
    testWidgets(
      'cannot start when checking the active consultation returns $scenario',
      (t) async {
        final gateway = _MobileGateway()..visits = [_visit('two', 'called')];
        gateway.lookupFails = scenario == 'network failure';
        gateway.overrideLookup = switch (scenario) {
          'wrong doctor' => [
            _visit('other', 'in_consultation', doctor: 'someone-else'),
          ],
          'no identity' => [_visit('other', 'in_consultation', mr: '')],
          'two active records' => [
            _visit('one', 'in_consultation'),
            _visit('two', 'in_consultation'),
          ],
          _ => null,
        };
        await _open(t, gateway);
        expect(find.byTooltip('Retry consultation lookup'), findsOneWidget);
        expect(find.text('Patient other'), findsNothing);
        await _press(t, 'Start consultation');
        expect(find.text('Patient called'), findsNothing);
        expect(gateway.writes, isEmpty);
        gateway.overrideLookup = null;
        gateway.lookupFails = false;
        await t.tap(find.byTooltip('Retry consultation lookup'));
        await t.pumpAndSettle();
        expect(find.byTooltip('Retry consultation lookup'), findsNothing);
      },
    );
  }

  testWidgets('a reassignment after the list loaded prevents a stale call', (
    t,
  ) async {
    final gateway = _MobileGateway()..visits = [_visit('three', 'waiting')];
    await _open(t, gateway);
    gateway.visits = [_visit('three', 'waiting', doctor: 'someone-else')];
    await _press(t, 'Call patient');
    expect(find.text('Call this patient?'), findsNothing);
    expect(gateway.writes, isEmpty);
  });

  testWidgets(
    'phone dashboard formats totals and navigates to rooms without editing',
    (t) async {
      final gateway = _MobileGateway();
      await _open(
        t,
        gateway,
        roles: [UserRole.administrator],
        size: const Size(320, 640),
      );
      expect(find.text('Available beds'), findsOneWidget);
      await t.scrollUntilVisible(find.text('PKR 26,850.50'), 120,
        scrollable: find.byType(Scrollable).first);
      expect(find.text('PKR 26,850.50'), findsOneWidget);
      final rooms = find.widgetWithText(OutlinedButton, 'Rooms');
      await t.ensureVisible(rooms);
      await t.pumpAndSettle();
      await t.tap(rooms);
      await t.pumpAndSettle();
      expect(find.text('Add room'), findsOneWidget);
      await t.tap(find.byTooltip('Help with this page'));
      await t.pumpAndSettle();
      expect(find.textContaining('1 to 9999'), findsOneWidget);
      await _press(t, 'Beds');
      expect(find.text('Add bed'), findsOneWidget);
      expect(gateway.writes, isEmpty);
    },
  );

  for (final role in UserRole.values) {
    testWidgets(
      '${role.label} phone home and help fit 320 px at 160% text size',
      (t) async {
        final gateway = _MobileGateway();
        await _open(
          t,
          gateway,
          roles: [role],
          size: const Size(320, 640),
          scale: 1.6,
        );
        expect(t.takeException(), isNull);
        if (role == UserRole.nurse) {
          expect(find.text('Assigned Patients'), findsOneWidget);
        }
        if (role == UserRole.laboratory) {
          expect(find.text('Pending Orders'), findsOneWidget);
        }
        await t.tap(find.byTooltip('Help with this page'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.tap(find.byTooltip('Close help'));
        await t.pumpAndSettle();
        await _press(t, 'More');
        expect(find.text('Log out'), findsOneWidget);
        expect(gateway.writes, isEmpty);
      },
    );
  }

  testWidgets(
    'switching a dual role clears a previous patient search and changes shortcuts',
    (t) async {
      final gateway = _MobileGateway();
      await _open(t, gateway, roles: [UserRole.nurse, UserRole.headNurse]);
      await t.enterText(find.byType(TextField), 'MR-two');
      await t.tap(find.byTooltip('Switch role'));
      await t.pumpAndSettle();
      await _press(t, 'Head Nurse');
      expect(find.text('Ward Summary'), findsOneWidget);
      expect(find.text('Assign'), findsOneWidget);
      expect(find.text('Doses'), findsNothing);
      await _press(t, 'Assign');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(gateway.writes, isEmpty);
    },
  );
}
