import 'dart:typed_data';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models.dart';
import '../theme.dart';
import '../../core/repositories/laboratory_repository.dart';

Future<Uint8List> buildReportPdf(LabOrder o) async {
  final doc = pw.Document(title: 'Lab Report - ${o.patientName}');
  final blue = PdfColor.fromInt(0xFF2563EB);
  final red = PdfColor.fromInt(0xFFDC2626);
  final when = fmtDateTime(o.completedAt);

  pw.Widget cell(
    String t, {
    bool bold = false,
    PdfColor? color,
    double size = 10,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: pw.Text(
        t,
        style: pw.TextStyle(
          fontSize: size,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? PdfColors.black,
        ),
      ),
    );
  }

  pw.Widget info(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        children: [
          pw.SizedBox(
            width: 90,
            child: pw.Text(
              label,
              style: pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  final rows = <pw.TableRow>[
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
      children: [
        cell('Parameter', bold: true),
        cell('Result', bold: true),
        cell('Unit', bold: true),
        cell('Reference Range', bold: true),
        cell('Flag', bold: true),
      ],
    ),
  ];

  for (final result in o.results) {
    final flag = result.flag;
    final abnormal = flag != null && !flag.isNormal;
    rows.add(
      pw.TableRow(
        children: [
          cell(result.parameterName),
          cell(result.value, bold: true, color: abnormal ? red : null),
          cell(result.unit),
          cell(result.range ?? 'No reference range set'),
          cell(
            flag?.pdfLabel ?? '-',
            bold: abnormal,
            color: abnormal ? red : null,
          ),
        ],
      ),
    );
  }
  if (o.results.isEmpty) {
    rows.add(
      pw.TableRow(
        children: [
          cell('No results saved'),
          cell('-'),
          cell('-'),
          cell('No reference range set'),
          cell('-'),
        ],
      ),
    );
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (ctx) => [
        pw.Center(
          child: pw.Column(
            children: [
              pw.Text(
                'AL-HAQ HMS',
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                  color: blue,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Eye, Maternity & General Hospital',
                style: const pw.TextStyle(
                  fontSize: 10,
                  color: PdfColors.grey700,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Laboratory Department',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Divider(color: blue, thickness: 1.5),
        pw.SizedBox(height: 8),
        info('Patient Name', o.patientName),
        info('Patient ID', o.patientId),
        info('Test', o.testName),
        info('Ordered By', o.doctor),
        info(
          'Priority',
          o.priority == Priority.stat ? 'Stat / Emergency' : 'Routine',
        ),
        info('Report Date', when),
        pw.SizedBox(height: 12),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: const {
            0: pw.FlexColumnWidth(3.2),
            1: pw.FlexColumnWidth(1.4),
            2: pw.FlexColumnWidth(1.4),
            3: pw.FlexColumnWidth(2),
            4: pw.FlexColumnWidth(1.8),
          },
          children: rows,
        ),
        pw.SizedBox(height: 14),
        pw.Text(
          'Pathologist / Technician Observations',
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          o.observations.isEmpty ? '-' : o.observations,
          style: const pw.TextStyle(fontSize: 10),
        ),
        pw.SizedBox(height: 50),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [_sign('Lab Technician'), _sign('Verified by Pathologist')],
        ),
        pw.SizedBox(height: 16),
        pw.Center(
          child: pw.Text(
            'This is a computer generated report.',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
      ],
    ),
  );

  return doc.save();
}

pw.Widget _sign(String label) {
  return pw.Container(
    width: 170,
    padding: const pw.EdgeInsets.only(top: 4),
    decoration: const pw.BoxDecoration(
      border: pw.Border(top: pw.BorderSide(width: 0.8)),
    ),
    child: pw.Text(label, style: const pw.TextStyle(fontSize: 10)),
  );
}

class ReportPreviewScreen extends StatelessWidget {
  final LabOrder order;
  const ReportPreviewScreen({super.key, required this.order});

  Future<void> _log(BuildContext context, String kind, [String? key]) async {
    final random = Random.secure();
    final eventKey =
        key ?? base64UrlEncode(List.generate(16, (_) => random.nextInt(256)));
    try {
      await const LaboratoryRepository().logOutput(order.id, kind, eventKey);
    } on Exception {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Output completed. Saving the audit record failed.',
          ),
          action: SnackBarAction(
            label: 'Retry log',
            onPressed: () => _log(context, kind, eventKey),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Lab Report - ${order.patientName}',
          style: inter(15, w: FontWeight.w700),
        ),
      ),
      body: PdfPreview(
        build: (format) => buildReportPdf(order),
        pdfFileName: 'lab_report_${order.patientId}.pdf',
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        allowPrinting: false,
        allowSharing: false,
        actions: [
          FutureBuilder(
            future: Printing.info(),
            builder: (context, snapshot) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (snapshot.data?.canPrint == true)
                  Tooltip(
                    message: 'Print report',
                    child: PdfPrintAction(
                      jobName: 'lab_report_${order.patientId}',
                      onPrinted: () => _log(context, 'print'),
                    ),
                  ),
                if (snapshot.data?.canShare == true)
                  Tooltip(
                    message: 'Share report',
                    child: PdfShareAction(
                      filename: 'lab_report_${order.patientId}.pdf',
                      onShared: () => _log(context, 'share'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
