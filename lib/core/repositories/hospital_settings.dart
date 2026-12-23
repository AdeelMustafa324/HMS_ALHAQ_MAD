import '../supabase_config.dart';
import 'draft_store.dart';

const defaultCapacity = 4;
const departmentTypes = ['clinical', 'laboratory', 'support'];

String inferDepartmentType(String name, String code) {
  final label = '$name $code'.toLowerCase();
  if (RegExp(
    r'\b(labs?|laborator(?:y|ies)|pathology|microbiology|biochemistry|haematology|hematology)\b',
  ).hasMatch(label)) {
    return 'laboratory';
  }
  if (RegExp(
    r'\b(billing|finance|admin|administration|pharmacy|accounts|hr|imaging|radiology|maintenance|reception|support)\b',
  ).hasMatch(label)) {
    return 'support';
  }
  return 'clinical';
}

// Legacy installations can omit these columns. Local settings only apply to
// this project on this device. A server column always takes precedence.
class HospitalSettings {
  const HospitalSettings([this.store = const SecureDraftStore()]);
  final DraftStore store;
  String _key(String field, String id) =>
      'hms.setup.${SupabaseConfig.url}.$field.$id';

  Future<Map<String, dynamic>> populate(
    String table,
    Map<String, dynamic> row,
  ) async {
    final field = switch (table) {
      'rooms' => 'bed_capacity',
      'departments' => 'department_type',
      _ => null,
    };
    if (field == null || row[field] != null) return row;
    String? local;
    try {
      local = await store.read(_key(field, row['id'] as String));
    } on Exception {
      // A legacy server can still show a distinct default without device storage.
      local = null;
    }
    final capacity = int.tryParse(local ?? '');
    final valid = field == 'bed_capacity'
        ? capacity != null && capacity >= 1 && capacity <= 50
        : departmentTypes.contains(local);
    return {
      ...row,
      'setting_source': valid ? 'local' : 'default',
      field: field == 'bed_capacity'
          ? valid
                ? capacity
                : defaultCapacity
          : valid
          ? local
          : inferDepartmentType(row['name'] ?? '', row['code'] ?? ''),
    };
  }

  Future<void> remember(
    String action,
    Map<String, dynamic> data,
    Map result,
  ) async {
    final field = switch (action) {
      'save_room' => 'bed_capacity',
      'save_department' => 'department_type',
      _ => null,
    };
    if (field == null || data[field] == null || result[field] != null) {
      return;
    }
    final id = result['id'] as String;
    await store.write(_key(field, id), data[field].toString());
  }
}
