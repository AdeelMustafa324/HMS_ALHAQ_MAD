// Describes the database-backed fields exposed by an Admin records page.
class AdminRecordField {
  const AdminRecordField({
    required this.name,
    required this.label,
    this.required = true,
    this.numeric = false,
    this.initialValue,
    this.options = const [],
    this.referenceTable,
    this.referenceLabelColumn = 'name',
  });

  final String name;
  final String label;
  final bool required;
  final bool numeric;
  final String? initialValue;
  final List<String> options;
  final String? referenceTable;
  final String referenceLabelColumn;
}

class AdminRecordDefinition {
  const AdminRecordDefinition({
    required this.title,
    required this.description,
    required this.table,
    required this.columns,
    this.fields = const [],
    this.orderBy = 'created_at',
  });

  final String title;
  final String description;
  final String table;
  final Map<String, String> columns;
  final List<AdminRecordField> fields;
  final String orderBy;

  bool get writable => fields.isNotEmpty;
}
