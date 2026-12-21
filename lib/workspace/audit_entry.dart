import 'package:flutter/material.dart';

import '../core/repositories/schema_repository.dart';
import 'catalog.dart';

String _label(String key) => humanLabel(key.replaceAll('-', '_'));

class AuditEntry {
  AuditEntry(this.row, this.staff);
  final HmsRecord row;
  final String staff;
  Map get changes =>
      row.values['changes'] is Map ? row.values['changes'] as Map : const {};
  String get action {
    final raw = row.text('action');
    final key = raw == 'command' ? changes['action']?.toString() ?? '' : raw;
    return switch (key) {
      'print' => 'Print requested',
      'insert' => 'Created',
      'update' => 'Updated',
      'delete' => 'Deleted',
      '' => 'Recorded action',
      _ => _label(key),
    };
  }

  String get area => row.text('table_name').split('.').map(_label).join(' / ');
  String get actor => row.text('user_id').isEmpty
      ? 'System'
      : staff == row.text('user_id')
      ? 'Staff account unavailable'
      : staff;
  String value(String key) => switch (key) {
    'action' => action,
    'table_name' => area,
    'user_id' => actor,
    _ => row.text(key),
  };

  // Only describe safe administrative fields. Do not render raw JSON,
  // fingerprints, patient content or staff contact information.
  List<String> get summary {
    if (changes['content_redacted'] == true) {
      return ['Record contents are protected.'];
    }
    final before = changes['before'] is Map
        ? changes['before'] as Map
        : const {};
    final after = changes['after'] is Map ? changes['after'] as Map : const {};
    if (!row.text('table_name').startsWith('hospital.') ||
        (before.isEmpty && after.isEmpty)) {
      return [];
    }
    return [
      for (final key in [
        'name',
        'code',
        'type',
        'department_type',
        'bed_capacity',
        'room_number',
        'category',
        'bed_number',
        'price',
        'daily_rate',
        'status',
        'operational_status',
      ])
        if (before[key] != after[key])
          '${_label(key)}   ${[before[key], after[key]].whereType<Object>().join(' \u2192 ')}',
    ];
  }
}

class AuditDetails extends StatelessWidget {
  const AuditDetails(this.entry, this.when, {super.key});
  final AuditEntry entry;
  final String when;
  @override
  Widget build(BuildContext context) {
    final row = entry.row;
    final result = entry.changes['result'];
    final refs = <String, String>{
      'Audit entry': row.id,
      'Staff account': row.text('user_id'),
      if (row.text('action') == 'command')
        'Request': row.text('record_key')
      else
        'Record': row.text('record_key'),
      if (result is Map && result['id'] != null)
        'Affected record': result['id'].toString(),
    };
    return AlertDialog(
      title: Text(entry.action),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in {
                'Staff member': entry.actor,
                'Area': entry.area,
                'Karachi time': when,
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.key,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      Text(item.value),
                    ],
                  ),
                ),
              for (final line in entry.summary)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(line),
                ),
              const Divider(),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Technical references'),
                children: [
                  for (final ref in refs.entries)
                    if (ref.value.isNotEmpty)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(ref.key),
                        subtitle: SelectableText(ref.value),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
