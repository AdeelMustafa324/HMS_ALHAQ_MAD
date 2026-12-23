import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'print_layout.dart';
import 'catalog.dart';
import '../core/app_result.dart';
import '../core/repositories/schema_repository.dart';

class VisitPrintData {
  const VisitPrintData(this.visit, this.doctor, this.department, this.notes);
  final HmsRecord visit;
  final String doctor, department;
  final List<HmsRecord> notes;
}

Future<AppResult<VisitPrintData>> loadVisitPrintData(
  DataGateway gateway,
  String encounterId, {
  required bool consultation,
}) async {
  final result = await gateway.list(
    'patient',
    'encounter_board',
    filters: {'id': encounterId},
  );
  if (result is AppFailure<List<HmsRecord>>) return AppFailure(result.message);
  final visits = (result as AppSuccess<List<HmsRecord>>).data;
  if (visits.isEmpty) {
    return const AppFailure(
      'This visit is no longer available to your account.',
    );
  }
  final visit = visits.first;
  Future<String> label(String schema, String table, String id) async {
    if (id.isEmpty) return 'Not assigned';
    final response = await gateway.list(schema, table, filters: {'id': id});
    if (response is AppSuccess<List<HmsRecord>> && response.data.isNotEmpty) {
      return response.data.first.label;
    }
    return 'Not available';
  }

  final names = await Future.wait([
    label('security', 'doctor_directory', visit.text('doctor_id')),
    label('hospital', 'departments', visit.text('department_id')),
  ]);
  final notes = <HmsRecord>[];
  if (consultation) {
    for (var offset = 0; ; offset += 50) {
      final response = await gateway.list(
        'clinical',
        'clinical_notes',
        offset: offset,
        filters: {'encounter_id': encounterId},
      );
      if (response is AppFailure<List<HmsRecord>>) {
        return AppFailure(response.message);
      }
      final page = (response as AppSuccess<List<HmsRecord>>).data;
      notes.addAll(
        page.where(
          (n) =>
              n.text('signed_at').isNotEmpty &&
              [
                'consultation',
                'progress',
                'discharge_summary',
              ].contains(n.text('note_type')),
        ),
      );
      if (page.length < 50) break;
    }
    if (notes.isEmpty) {
      return const AppFailure(
        'Sign a consultation or summary note before printing.',
      );
    }
    notes.sort((a, b) => a.text('signed_at').compareTo(b.text('signed_at')));
  }
  return AppSuccess(VisitPrintData(visit, names[0], names[1], notes));
}

String karachiPrintTime(String value) {
  final date = DateTime.tryParse(value)?.toUtc().add(const Duration(hours: 5));
  if (date == null) return value;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}';
}

Future<Uint8List> buildVisitPdf(
  VisitPrintData data, {
  required bool consultation,
}) async {
  final theme = await printTheme();
  final pdf = pw.Document();
  final visit = data.visit;
  final title = consultation ? 'Consultation summary' : 'Queue token';
  final blue = PdfColor.fromHex('#2563EB');
  pdf.addPage(
    pw.MultiPage(
      theme: theme,
      maxPages: 200,
      pageFormat: consultation ? PdfPageFormat.a4 : PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(28),
      header: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'AL-HAQ HMS',
            style: pw.TextStyle(
              color: blue,
              fontSize: 20,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.Text(title, style: const pw.TextStyle(fontSize: 15)),
          pw.Text(
            visit.text('mr_number'),
            style: const pw.TextStyle(fontSize: 9),
          ),
          pw.Divider(color: blue),
        ],
      ),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Times in Asia/Karachi',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
      build: (_) => [
        if (!consultation)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 14),
            child: pw.Text(
              visit.text('token_number').isEmpty
                  ? 'EMERGENCY'
                  : 'TOKEN ${visit.text('token_number')}',
              style: pw.TextStyle(
                fontSize: 32,
                fontWeight: pw.FontWeight.bold,
                color: blue,
              ),
            ),
          ),
        for (final entry in <String, String>{
          'Patient': visit.text('full_name'),
          'MR number': visit.text('mr_number'),
          'Doctor': data.doctor,
          'Department': data.department,
          'Visit': visit.text('type').toUpperCase(),
          'Priority': staffValue('priority', visit.text('priority')),
          'Started': karachiPrintTime(visit.text('started_at')),
          if (consultation)
            'Allergy status': staffValue(
              'allergy_status',
              visit.text('allergy_status'),
            ),
        }.entries)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6),
            child: printField(theme, entry.key, entry.value),
          ),
        if (!consultation)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 20),
            child: pw.Text(
              'Keep this slip for your visit. Emergency priority may change the calling order. This is not a payment receipt.',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ),
        if (consultation) ...[
          pw.SizedBox(height: 18),
          for (final note in data.notes) ...[
            pw.Header(
              level: 2,
              text:
                  '${staffValue('note_type', note.text('note_type'))} / ${karachiPrintTime(note.text('signed_at'))}',
            ),
            if (note.text('previous_note_id').isNotEmpty)
              pw.Text(
                'Amendment to an earlier signed note',
                style: pw.TextStyle(
                  fontStyle: pw.FontStyle.italic,
                  fontSize: 9,
                ),
              ),
            if (note.values['diagnosis_data'] is List)
              for (final dx
                  in (note.values['diagnosis_data'] as List).whereType<Map>())
                printText(theme, "${dx['kind']} / ${dx['text']}"),
            // A spanning text widget keeps lengthy signed notes readable across pages.
            for (final paragraph in note.text('content').split('\n'))
              printText(theme, paragraph.isEmpty ? ' ' : paragraph, span: true),
          ],
        ],
      ],
    ),
  );
  return pdf.save();
}
