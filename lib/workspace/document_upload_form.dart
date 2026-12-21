import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_result.dart';
import '../core/repositories/schema_repository.dart';
import '../core/repositories/document_repository.dart';

class DocumentUploadForm extends StatefulWidget {
  const DocumentUploadForm({
    super.key,
    required this.gateway,
    required this.owner,
    required this.encounter,
    this.report,
  });
  final String owner;
  final DataGateway gateway;
  final HmsRecord encounter;
  final HmsRecord? report;
  @override
  State<DocumentUploadForm> createState() => _DocumentUploadFormState();
}

class _DocumentUploadFormState extends State<DocumentUploadForm> {
  late final repository = DocumentRepository(
    widget.gateway,
    owner: widget.owner,
  );
  bool restoring = true;
  bool get locked => restoring || saving || repository.awaitingConfirmation;
  String type = 'other';
  String? error, filename, orderItemId, orderLabel;
  bool saving = false;
  Uint8List? bytes;
  @override
  void initState() {
    super.initState();
    final report = widget.report;
    if (report != null) {
      type = 'lab_report';
      orderItemId = report.text('order_item_id');
      orderLabel =
          "${report.text('test_name')} / v${report.text('version_number')}";
    }
    _restore();
  }

  Future<void> _restore() async {
    await repository.restoreAttachment(
      widget.encounter.id,
      report: widget.report?.id,
      order: orderItemId,
    );
    if (!mounted) return;
    setState(() {
      restoring = false;
      if (repository.awaitingConfirmation) {
        type = repository.pendingType!;
        orderItemId = repository.pendingOrder;
        orderLabel ??= 'Previously selected order';
        error = 'A previous upload needs confirmation. Retry to attach it without uploading again.';
      }
    });
  }

  Future<void> _pick() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (file == null) return;
      final length = await file.length();
      if (length == null || length > 10 * 1024 * 1024) {
        if (mounted) setState(() => error = 'Choose a file up to 10 MB.');
        return;
      }
      final data = await file.readAsBytes();
      if (mounted) {
        setState(() {
          filename = file.name;
          bytes = data;
          error = null;
        });
      }
    } on Exception {
      if (mounted) {
        setState(() => error = 'Unable to read this file. Choose it again.');
      }
    }
  }

  Future<void> _pickOrder() async {
    final orders = <HmsRecord>[];
    for (var offset = 0; ; offset += 50) {
      final result = await widget.gateway.list(
        'laboratory',
        'document_orders',
        offset: offset,
        filters: {'encounter_id': widget.encounter.id},
      );
      if (!mounted) return;
      if (result is AppFailure<List<HmsRecord>>) {
        setState(() => error = result.message);
        return;
      }
      final page = (result as AppSuccess<List<HmsRecord>>).data;
      orders.addAll(page);
      if (page.length < 50) break;
    }
    if (!mounted) return;
    final choice = await showDialog<HmsRecord>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Laboratory order'),
        children: [
          if (orders.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No laboratory orders for this visit.'),
            ),
          for (final order in orders)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, order),
              child: Text(order.label),
            ),
        ],
      ),
    );
    if (choice != null && mounted) {
      setState(() {
        orderItemId = choice.id;
        orderLabel = choice.label;
      });
    }
  }

  Future<void> _upload() async {
    setState(() => saving = true);
    final result = repository.awaitingConfirmation
        ? await repository.retryAttachment()
        : await repository.upload(
            widget.encounter.id,
            type,
            filename!,
            bytes!,
            labResultId: widget.report?.id,
            orderItemId: type == 'lab_report' ? orderItemId : null,
          );
    if (!mounted) return;
    switch (result) {
      case AppSuccess<void>():
        Navigator.pop(context, true);
      case AppFailure<void>(:final message):
        setState(() {
          saving = false;
          error = message;
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: const Text('Attach patient document'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  widget.encounter.label,
                  widget.encounter.text('mr_number'),
                ].where((v) => v.isNotEmpty).join(' / '),
              ),
              const SizedBox(height: 16),
              if (restoring) const LinearProgressIndicator(),
              DropdownButtonFormField<String>(
                key: ValueKey(restoring),
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Document type'),
                items: [
                  for (final t in [
                    'consent',
                    'referral',
                    'discharge_summary',
                    'lab_report',
                    'other',
                  ])
                    DropdownMenuItem(
                      value: t,
                      child: Text(t.replaceAll('_', ' ')),
                    ),
                ],
                onChanged: locked || widget.report != null
                    ? null
                    : (v) => setState(() => type = v!),
              ),
              const SizedBox(height: 16),
              if (type == 'lab_report')
                TextButton(
                  onPressed: locked || widget.report != null
                      ? null
                      : _pickOrder,
                  child: Text(orderLabel ?? 'Choose laboratory order'),
                ),
              OutlinedButton.icon(
                onPressed: locked ? null : _pick,
                icon: const Icon(Icons.attach_file),
                label: Text(filename ?? 'Choose PDF or image (up to 10 MB)'),
              ),
              if (repository.awaitingConfirmation && !repository.canRecover)
                const Text(
                  'Local recovery unavailable. Keep this window open until confirmation succeeds.',
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              saving ||
                  restoring ||
                  (bytes == null && !repository.awaitingConfirmation) ||
                  (type == 'lab_report' && orderItemId == null)
              ? null
              : _upload,
          child: Text(
            saving
                ? 'Saving...'
                : repository.awaitingConfirmation
                ? 'Retry confirmation'
                : 'Upload',
          ),
        ),
      ],
    ),
  );
}

Future<AppResult<void>> openPatientDocument(
  DataGateway gateway,
  HmsRecord record,
) async {
  final result = await DocumentRepository(gateway).signedUrl(record);
  if (result is AppFailure<String>) return AppFailure(result.message);
  try {
    if (!await launchUrl(
      Uri.parse((result as AppSuccess<String>).data),
      mode: LaunchMode.externalApplication,
    )) {
      return const AppFailure('The document could not be opened.');
    }
    return const AppSuccess(null);
  } on Exception catch (error) {
    return AppFailure('The document could not be opened.', cause: error);
  }
}
