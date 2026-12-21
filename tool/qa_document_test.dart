import 'dart:io';

import 'package:flutter_application_1/workspace/print_layout.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('create a synthetic one-page laboratory storage fixture', () async {
    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        theme: await printTheme(),
        build: (_) =>
            pw.Text('DEMO / Synthetic web QA only. No clinical values.'),
      ),
    );
    File('build/webqa-report.pdf').writeAsBytesSync(await pdf.save());
  });
}
