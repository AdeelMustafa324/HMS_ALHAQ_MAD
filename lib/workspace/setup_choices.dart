import '../core/app_result.dart';
import '../core/repositories/hospital_settings.dart';
import '../core/repositories/schema_repository.dart';

String? departmentScope(String action, Map<String, dynamic> values) {
  if (action == 'save_ward' || action == 'create_encounter') return 'clinical';
  if (action == 'save_service') {
    return switch (values['type']) {
      'lab' => 'laboratory',
      'other' => null,
      _ => 'clinical',
    };
  }
  final roles = values['roles'];
  if (roles is List) {
    if (roles.contains('lab')) return 'laboratory';
    if (roles.any(['doctor', 'nurse', 'head_nurse'].contains)) {
      return 'clinical';
    }
  }
  return null;
}

String departmentType(HmsRecord row) =>
    row.values['department_type'] ??
    inferDepartmentType(row.text('name'), row.text('code'));
int roomCapacity(HmsRecord row) =>
    int.tryParse(row.text('bed_capacity')) ?? defaultCapacity;

bool setupSource(String source) => const [
  'hospital.departments',
  'hospital.wards',
  'hospital.rooms',
].contains(source);

// Resolve the hierarchy before searching or paging, so a search cannot
// reintroduce an inactive parent, an unrelated department or a full room.
Future<AppResult<List<HmsRecord>>> setupChoices(
  DataGateway gateway,
  String source, {
  String? scope,
  String? editingRoom,
  String? departmentId,
  String? headNurseId,
}) async {
  Future<List<HmsRecord>> read(String table) async {
    final rows = await loadReviewRows(
      gateway,
      'hospital',
      table,
      table == 'beds' ? {} : {'status': 'active'},
    );
    if (rows is AppFailure<List<HmsRecord>>) throw rows;
    return (rows as AppSuccess<List<HmsRecord>>).data
        .where((r) => table == 'beds' || r.text('status') == 'active')
        .toList();
  }

  try {
    final departments = {
      for (final d in await read('departments'))
        if ((scope == null || departmentType(d) == scope) &&
            (departmentId == null || departmentId == d.id))
          d.id: d,
    };
    if (source == 'hospital.departments') {
      return AppSuccess(departments.values.toList());
    }
    final wards = {
      for (final w in await read('wards'))
        if (departments.containsKey(w.text('department_id')) &&
            (headNurseId == null || w.text('head_nurse_id') == headNurseId))
          w.id: HmsRecord({
            ...w.values,
            'location': departments[w.text('department_id')]!.label,
          }),
    };
    if (source == 'hospital.wards') return AppSuccess(wards.values.toList());
    final rooms = await read('rooms');
    final counts = <String, int>{};
    for (final bed in await read('beds')) {
      final id = bed.text('room_id');
      counts[id] = (counts[id] ?? 0) + 1;
    }
    final choices = <HmsRecord>[];
    for (final room in rooms) {
      final ward = wards[room.text('ward_id')];
      final count = counts[room.id] ?? 0;
      final capacity = roomCapacity(room);
      if (ward == null || (count >= capacity && room.id != editingRoom)) {
        continue;
      }
      choices.add(
        HmsRecord({
          ...room.values,
          'location': '${ward.label} / ${ward.text('location')}',
          'capacity_label': '$count of $capacity beds',
        }),
      );
    }
    return AppSuccess(choices);
  } on AppFailure<List<HmsRecord>> catch (e) {
    return e;
  }
}

Future<String?> checkSetup(
  DataGateway gateway,
  String action,
  Map<String, dynamic> data,
  HmsRecord? record,
) async {
  if (action == 'save_department' &&
      record != null &&
      (data['department_type'] != departmentType(record) ||
          data['status'] != record.text('status'))) {
    final services = await loadReviewRows(gateway, 'hospital', 'services', {
      'department_id': record.id,
      'status': 'active',
    });
    if (services is! AppSuccess<List<HmsRecord>>) {
      return 'Could not check active services. Try again.';
    }
    for (final service in services.data) {
      final scope = departmentScope('save_service', service.values);
      if (data['status'] != 'active' ||
          (scope != null && scope != data['department_type'])) {
        return 'Deactivate incompatible services before changing this department.';
      }
    }
  }
  if (action == 'save_department' &&
      record != null &&
      (data['department_type'] != 'clinical' || data['status'] != 'active')) {
    final wards = await gateway.list(
      'hospital',
      'wards',
      filters: {'department_id': record.id, 'status': 'active'},
    );
    if (wards is! AppSuccess<List<HmsRecord>>) {
      return 'Could not check wards. Try again.';
    }
    if (wards.data.isNotEmpty) {
      return 'Move or deactivate active wards before changing this department.';
    }
  }
  HmsRecord? room;
  if (action == 'save_room' || action == 'save_bed') {
    Future<HmsRecord?> active(String table, String id) async {
      final rows = await gateway.list(
        'hospital',
        table,
        filters: {'status': 'active', 'id': id},
      );
      if (rows is AppSuccess<List<HmsRecord>> &&
          rows.data.length == 1 &&
          rows.data.first.id == id &&
          rows.data.first.text('status') == 'active') {
        return rows.data.first;
      }
      return null;
    }

    if (action == 'save_bed') {
      room = await active('rooms', data['room_id']);
      if (room == null) return 'Choose an active room.';
    }
    final ward = await active(
      'wards',
      room?.text('ward_id') ?? data['ward_id'],
    );
    final department = ward == null
        ? null
        : await active('departments', ward.text('department_id'));
    if (department == null || departmentType(department) != 'clinical') {
      return 'Choose a ward in an active clinical department.';
    }
  }
  if (action == 'save_bed' || (action == 'save_room' && record != null)) {
    final bed = action == 'save_bed';
    final id = bed ? data['room_id'] as String : record!.id;
    final beds = await loadReviewRows(gateway, 'hospital', 'beds', {
      'room_id': id,
    });
    if (beds is! AppSuccess<List<HmsRecord>>) {
      return 'Could not check the room. Try again.';
    }
    final existing = beds.data
        .where((r) => !bed || r.id != record?.id)
        .toList();
    if (!bed) {
      if (existing.length > data['bed_capacity']) {
        return 'This room already has ${existing.length} beds. Move beds before reducing capacity.';
      }
    } else {
      final capacity = roomCapacity(room!);
      if (existing.length >= capacity) {
        return 'Room full. All $capacity bed spaces are in use. Choose another room.';
      }
      if (existing.any(
        (r) => r.text('bed_number').toUpperCase() == data['bed_number'],
      )) {
        return 'This bed number already exists in this room.';
      }
    }
  }
  if ([
        'save_ward',
        'save_service',
        'create_encounter',
        'create-staff',
        'update_profile',
      ].contains(action) &&
      data['department_id'] != null) {
    final scope = departmentScope(action, data);
    final result = await gateway.list(
      'hospital',
      'departments',
      filters: {'id': data['department_id'], 'status': 'active'},
    );
    if (result is! AppSuccess<List<HmsRecord>> ||
        !result.data.any(
          (d) =>
              d.id == data['department_id'] &&
              d.text('status') == 'active' &&
              (scope == null || departmentType(d) == scope),
        )) {
      return 'Choose an active department that matches this record.';
    }
  }
  return null;
}
