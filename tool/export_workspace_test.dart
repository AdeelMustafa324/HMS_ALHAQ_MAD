import 'dart:convert';
import 'dart:io';

import 'package:flutter_application_1/core/auth/staff_profile.dart';
import 'package:flutter_application_1/core/repositories/schema_repository.dart';
import 'package:flutter_application_1/workspace/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('export the running role catalog for authenticated API checks', () {
    final result = {
      for (final role in UserRole.values)
        role.value: [
          for (final page in pagesFor(role))
            {
              'title': page.title,
              'schema': page.schema,
              'table': page.table,
              'columns': page.columns,
              'order': recordOrdering(page.table)
                  .map((item) => item.$1)
                  .toList(),
              'sources': page.actions
                  .expand((a) => a.fields)
                  .map((f) => f.source)
                  .whereType<String>()
                  .toSet()
                  .toList(),
              'actions': page.actions.map((a) => a.command).toList(),
            },
        ],
    };
    expect(result.length, 7);
    File('build/workspaces.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));
  });
}
