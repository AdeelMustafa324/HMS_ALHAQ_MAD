import 'dart:math';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/app_result.dart';
import '../core/repositories/schema_repository.dart';
import '../core/repositories/billing_document.dart';
import 'catalog.dart';
import 'print_layout.dart';
import 'visit_printing.dart';

class DocumentController {
  const DocumentController(this.gateway, {required this.printFile});
  final DataGateway gateway;
  final Future<bool> Function(String, Uint8List) printFile;
  Future<AppResult<void>> _print(String name, Uint8List bytes) async {
    // The server must authorize and audit the request before the OS sees the PDF.
    final accepted = await printFile(name, bytes);
    return accepted
        ? const AppSuccess(null)
        : const AppFailure('Printing was cancelled.');
  }

  Future<AppResult<void>> printVisit(
    HmsRecord record, {
    required bool consultation,
  }) async {
    if (!gateway.connected) {
      return const AppFailure('Connect the database to print records.');
    }
    try {
      final result = await loadVisitPrintData(
        gateway,
        record.id,
        consultation: consultation,
      );
      if (result is AppFailure<VisitPrintData>) {
        return AppFailure(result.message);
      }
      final bytes = await buildVisitPdf(
        (result as AppSuccess<VisitPrintData>).data,
        consultation: consultation,
      );
      final audit = await gateway.command('patient', 'print', {
        'id': record.id,
        'document_kind': consultation ? 'consultation_slip' : 'token_slip',
        'request_id': _requestId(),
      });
      if (audit is AppFailure<void>) return audit;
      return await _print(
        '${consultation ? 'Consultation' : 'Token'}.pdf',
        bytes,
      );
    } on Exception catch (error) {
      return AppFailure(
        'The visit document could not be printed. Retry after checking your connection.',
        cause: error,
      );
    }
  }

  Future<AppResult<void>> printRecord(WorkPage page, HmsRecord record) async {
    if (!gateway.connected) {
      return const AppFailure('Connect the database to print records.');
    }
    try {
      final lab = page.schema == 'laboratory';
      final receipt = page.table == 'receipt_board' || page.table == 'payments';
      final schema = lab ? 'laboratory' : 'finance';
      final List<HmsRecord> rows;
      if (lab) {
        final result = await loadResultValues(gateway, record.id);
        if (result is AppFailure<List<HmsRecord>>) {
          return AppFailure(result.message);
        }
        rows = (result as AppSuccess<List<HmsRecord>>).data;
      } else {
        final result = await readBillingDocument(
          gateway,
          record.id,
          receipt: receipt,
        );
        if (result is AppFailure<HmsRecord>) return AppFailure(result.message);
        record = (result as AppSuccess<HmsRecord>).data;
        rows = billingLines(record, receipt: receipt);
      }
      final theme = await printTheme();
      final pdf = pw.Document();
      String formatValue(HmsRecord row, String key) {
        final text = row.text(key);
        if (key.endsWith('_at')) return karachiPrintTime(text);
        if (key == 'reference_range' && text.isEmpty) {
          return 'No approved range';
        }
        if (const [
          'amount',
          'allocated',
          'advance',
          'credited',
          'refunded',
          'reversed',
          'net_received',
          'gross_applied',
          'line_total',
          'unit_price',
          'discount',
          'tax',
          'total',
          'paid',
          'due',
        ].contains(key)) {
          return num.tryParse(text)?.toStringAsFixed(2) ?? text;
        }
        return staffValue(key, text);
      }

      final columns = lab
          ? ['component_name', 'value', 'unit', 'reference_range', 'flag']
          : receipt
          ? [
              'invoice_number',
              'gross_applied',
              'credited',
              'refunded',
              'reversed',
              'amount',
            ]
          : [
              'description',
              'quantity',
              'unit_price',
              'discount',
              'tax',
              'line_total',
            ];
      final title = lab
          ? 'Laboratory report'
          : receipt
          ? 'Cash receipt'
          : 'Invoice';
      pdf.addPage(
        pw.MultiPage(
          maxPages: 200,
          theme: theme,
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(36),
          build: (context) => [
            pw.Text(
              'AL-HAQ HMS',
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 8),
            pw.Text(title, style: const pw.TextStyle(fontSize: 18)),
            pw.Text(
              lab
                  ? 'Times in Asia/Karachi'
                  : 'Amounts in PKR / Times in Asia/Karachi',
              style: const pw.TextStyle(fontSize: 9),
            ),
            pw.SizedBox(height: 20),
            for (final key
                in lab
                    ? [
                        'full_name',
                        'mr_number',
                        'test_name',
                        'version_number',
                        'released_at',
                      ]
                    : receipt
                    ? [
                        'receipt_number',
                        'full_name',
                        'mr_number',
                        'amount',
                        'reversed',
                        'refunded',
                        'net_received',
                        'allocated',
                        'advance',
                        'method',
                        'paid_at',
                      ]
                    : [
                        'invoice_number',
                        'full_name',
                        'mr_number',
                        'total',
                        'paid',
                        'due',
                        'issued_at',
                        'status',
                      ])
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 6),
                child: printField(
                  theme,
                  humanLabel(key),
                  formatValue(record, key),
                ),
              ),
            pw.SizedBox(height: 16),
            if (rows.isNotEmpty)
              pw.TableHelper.fromTextArray(
                headers: columns
                    .map(
                      (field) => receipt && field == 'amount'
                          ? 'Applied now'
                          : humanLabel(field),
                    )
                    .toList(),
                cellBuilder: (column, value, row) =>
                    printText(theme, value.toString(), size: 9),
                data: rows
                    .map(
                      (row) =>
                          columns.map((key) => formatValue(row, key)).toList(),
                    )
                    .toList(),
                cellStyle: const pw.TextStyle(fontSize: 9),
                headerStyle: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            if (receipt)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 16),
                child: pw.Text(
                  'Unallocated money remains an advance for this patient.',
                ),
              ),
          ],
          footer: (context) => pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              "Page ${context.pageNumber} of ${context.pagesCount}",
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
        ),
      );
      final bytes = await pdf.save();
      final audit = await gateway.command(schema, 'print', {
        'id': record.id,
        'document_kind': receipt
            ? 'receipt'
            : lab
            ? 'lab_report'
            : 'invoice',
        'request_id': _requestId(),
      });
      if (audit is AppFailure<void>) return audit;
      final name = lab
          ? 'Laboratory-report'
          : record.text(receipt ? 'receipt_number' : 'invoice_number');
      return await _print('$name.pdf', bytes);
    } on Exception catch (error) {
      return AppFailure(
        'The document could not be printed. Check your printer and retry.',
        cause: error,
      );
    }
  }
}

String _requestId() {
  final r = Random.secure();
  return List.generate(
    16,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
