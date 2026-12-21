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

// Existing installations lack these columns. Local settings only apply to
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
    final local = await store.read(_key(field, row['id'] as String));
    return {
      ...row,
      field: field == 'bed_capacity'
          ? int.tryParse(local ?? '') ?? defaultCapacity
          : departmentTypes.contains(local)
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
    if (field == null || data[field] == null || result.containsKey(field)) {
      return;
    }
    final id = result['id'] as String;
    await store.write(_key(field, id), data[field].toString());
  }
}
