import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/repositories/schema_repository.dart';
import 'care_widgets.dart';
import 'catalog.dart';
import 'document_upload_form.dart';
import 'record_widgets.dart';

List<HmsRecord> reportRows(HmsRecord report, String key) {
  final source = report.values[key];
  if (source is! List) return const [];
  return [
    for (final row in source)
      if (row is Map) HmsRecord(Map<String, dynamic>.from(row)),
  ];
}

/// A single request binds all displayed components to the same snapshot.
/// Never supplement a missing revision with one from the queue or a second read.
Future<AppResult<HmsRecord>> readLabReport(
  DataGateway gateway,
  String id, {
  String? encounterId,
  bool released = false,
}) async {
  final result = await gateway.list(
    released ? 'common' : 'laboratory',
    released ? 'report_details' : 'review_snapshot',
    filters: {
      'id': id,
      if (encounterId != null && encounterId.isNotEmpty)
        'encounter_id': encounterId,
    },
  );
  if (result is AppFailure<List<HmsRecord>>) return AppFailure(result.message);
  final rows = (result as AppSuccess<List<HmsRecord>>).data;
  if (rows.length != 1 ||
      rows.single.id != id ||
      (encounterId != null &&
          encounterId.isNotEmpty &&
          rows.single.text('encounter_id') != encounterId)) {
    return const AppFailure(
      'This report is no longer available to your account. Refresh the list.',
    );
  }
  final row = rows.single;
  final revision = int.tryParse(row.text('review_revision'));
  final parts = reportRows(row, 'components');
  final definition = row.values['test_definition'];
  final required = definition is Map ? definition['components'] : null;
  final codes = parts.map((p) => p.text('component_code')).toSet();
  if (revision == null ||
      revision < 1 ||
      row.values['complete'] != true ||
      required is! List ||
      required.isEmpty ||
      required.length != parts.length ||
      codes.length != required.length ||
      required.any((p) => p is! Map || !codes.contains(p['code'])) ||
      parts.any(
        (p) =>
            p.text('result_id') != id ||
            p.text('value').isEmpty ||
            p.text('component_name').isEmpty ||
            p.text('component_code').isEmpty,
      )) {
    return const AppFailure(
      'The report is incomplete. Check the definition and every component, then reload.',
    );
  }
  return AppSuccess(row);
}

class LabValues extends StatelessWidget {
  const LabValues(this.report, {super.key});
  final HmsRecord report;
  @override
  Widget build(BuildContext context) {
    final definition = report.values['test_definition'] as Map;
    final limits = {
      for (final d in definition['components'] as List) d['code']: d,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          "${report.text('test_name')} · Version ${report.text('version_number')}",
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        Text(
          [
            if (report.text('barcode').isNotEmpty)
              "Sample ${report.text('barcode')}",
            if (report.text('entered_name').isNotEmpty)
              "Entered by ${report.text('entered_name')}",
            if (report.text('verified_name').isNotEmpty)
              "Verified by ${report.text('verified_name')}",
          ].join('  ·  '),
        ),
        if (report.text('released_at').isNotEmpty)
          Text("Released ${localTime(report.text('released_at'))} Karachi"),
        if (report.text('amendment_reason').isNotEmpty)
          Text("Amendment  ${report.text('amendment_reason')}"),
        if (report.text('definition_change_reason').isNotEmpty)
          Text(
            "Definition changed  ${report.text('definition_change_reason')}",
          ),
        const SizedBox(height: 8),
        for (final component in reportRows(report, 'components'))
          _Component(
            component,
            limits[component.text('component_code')] as Map,
          ),
      ],
    );
  }
}

class _Component extends StatelessWidget {
  const _Component(this.part, this.definition);
  final HmsRecord part;
  final Map definition;
  @override
  Widget build(BuildContext context) {
    final flag = part.text('flag');
    final critical = flag.startsWith('critical');
    final limits = [
      for (final key in ['critical_low', 'low', 'high', 'critical_high'])
        if (definition[key] != null) '${humanLabel(key)} ${definition[key]}',
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: critical ? const Color(0xfffff1f2) : const Color(0xfff6f9fc),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: critical ? const Color(0xfff4acb4) : const Color(0xffd9e2ed),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "${part.text('component_name')} · ${part.text('component_code')}",
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 10,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                "${part.text('value')} ${part.text('unit')}".trim(),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 19,
                ),
              ),
              if (flag.isNotEmpty) StatusChip(flag),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            part.text('reference_range').isEmpty
                ? 'No approved range'
                : "Reference  ${part.text('reference_range')}",
          ),
          if (limits.isNotEmpty)
            Text(
              limits.join('  ·  '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (part.text('override_reason').isNotEmpty) ...[
            const Divider(),
            Text(
              "Flag override  ${part.text('override_reason')}",
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              [
                if (part.text('automatic_flag').isNotEmpty)
                  "Automatic flag  ${humanLabel(part.text('automatic_flag'))}",
                if (part.text('override_by_name').isNotEmpty)
                  part.text('override_by_name'),
                if (part.text('overridden_at').isNotEmpty)
                  "${localTime(part.text('overridden_at'))} Karachi",
              ].join('  ·  '),
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> showLabReport(
  BuildContext context,
  DataGateway gateway,
  String id, {
  String? encounterId,
}) => showDialog<void>(
  context: context,
  builder: (_) => _ReportDialog(gateway, id, encounterId),
);

class _ReportDialog extends StatefulWidget {
  const _ReportDialog(this.gateway, this.id, this.encounterId);
  final DataGateway gateway;
  final String id;
  final String? encounterId;
  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  late String id = widget.id;
  late Future<AppResult<HmsRecord>> report = _load();
  String? documentError;
  bool opening = false;

  Future<AppResult<HmsRecord>> _load() => readLabReport(
    widget.gateway,
    id,
    encounterId: widget.encounterId,
    released: true,
  );

  void _select(String version) {
    setState(() {
      documentError = null;
      id = version;
      report = _load();
    });
  }

  Future<void> _openDocument(HmsRecord file) async {
    setState(() {
      opening = true;
      documentError = null;
    });
    final result = await widget.gateway.list(
      'common',
      'document_board',
      filters: {'id': file.id, 'lab_result_id': id},
    );
    if (!mounted) return;
    String? failure;
    if (result is AppSuccess<List<HmsRecord>> &&
        result.data.length == 1 &&
        result.data.single.text('lab_result_id') == id &&
        result.data.single.id == file.id) {
      final opened = await openPatientDocument(
        widget.gateway,
        result.data.single,
      );
      if (opened is AppFailure<void>) failure = opened.message;
    } else {
      failure = 'The attachment is no longer available. Refresh the report.';
    }
    if (mounted) {
      setState(() {
        opening = false;
        documentError = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    title: const Text('Laboratory report'),
    content: SizedBox(
      width: 560,
      child: FutureBuilder<AppResult<HmsRecord>>(
        future: report,
        builder: (context, state) {
          if (state.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final data = state.data;
          if (data is! AppSuccess<HmsRecord>) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  data is AppFailure<HmsRecord>
                      ? data.message
                      : 'Report unavailable.',
                ),
                TextButton(
                  onPressed: () => _select(id),
                  child: const Text('Retry'),
                ),
              ],
            );
          }
          final row = data.data;
          final versions = reportRows(row, 'versions');
          final reviews = reportRows(row, 'reviews');
          return SingleChildScrollView(
            key: ValueKey(id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PatientBanner(row, compact: true),
                if (versions.length > 1) ...[
                  Text(
                    versions.first.id == id
                        ? 'Latest version'
                        : 'Earlier version · an amendment is available',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xff85450d),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final version in versions)
                        ChoiceChip(
                          label: Text(
                            "Version ${version.text('version_number')}",
                          ),
                          selected: version.id == id,
                          onSelected: opening
                              ? null
                              : (_) => _select(version.id),
                        ),
                    ],
                  ),
                ],
                LabValues(row),
                if (reviews.isNotEmpty) ...[
                  const Divider(),
                  Text(
                    'Clinical review',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final review in reviews)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "${humanLabel(review.text('action'))} · ${review.text('reviewer_name').isEmpty ? 'Previous doctor' : review.text('reviewer_name')}",
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            "${localTime(review.text('reviewed_at'))} Karachi",
                          ),
                          if (review.text('status').isNotEmpty)
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                StatusChip(review.text('status')),
                                if (review.text('owner_name').isNotEmpty)
                                  Text(review.text('owner_name')),
                              ],
                            ),
                          if (review.text('due_at').isNotEmpty)
                            Text(
                              "Due  ${localTime(review.text('due_at'))} Karachi",
                            ),
                          if (review.text('finished_at').isNotEmpty)
                            Text(
                              "Resolved  ${localTime(review.text('finished_at'))} Karachi",
                            ),
                          if (review.text('decision_reason').isNotEmpty)
                            Text(review.text('decision_reason')),
                        ],
                      ),
                    ),
                ],
                for (final file in reportRows(row, 'documents'))
                  OutlinedButton.icon(
                    onPressed: opening ? null : () => _openDocument(file),
                    icon: const Icon(Icons.attach_file),
                    label: Text(
                      "Open attachment · ${localTime(file.text('uploaded_at'))}",
                    ),
                  ),
                if (documentError != null)
                  Text(
                    documentError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          );
        },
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
