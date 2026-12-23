import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/repositories/schema_repository.dart';
import 'catalog.dart';
import 'lab_report.dart';
import 'record_widgets.dart';
import 'workspace_shell.dart' show displayValue;

class EncounterTimeline extends StatefulWidget {
  const EncounterTimeline({
    super.key,
    required this.gateway,
    required this.patient,
  });
  final DataGateway gateway;
  final HmsRecord patient;
  @override
  State<EncounterTimeline> createState() => _EncounterTimelineState();
}

class _EncounterTimelineState extends State<EncounterTimeline> {
  final rows = <HmsRecord>[];
  bool loading = false, more = false, allVisits = false;
  String? error;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  Future<void> load({bool reset = false}) async {
    final request = ++generation;
    setState(() {
      loading = true;
      error = null;
      if (reset) rows.clear();
    });
    final response = await widget.gateway.list(
      'clinical',
      'encounter_timeline',
      offset: rows.length,
      filters: {
        if (allVisits)
          'patient_id': widget.patient.text('patient_id')
        else
          'encounter_id': widget.patient.id,
      },
    );
    if (!mounted || request != generation) return;
    setState(() {
      loading = false;
      switch (response) {
        case AppSuccess<List<HmsRecord>>(:final data):
          rows.addAll(data);
          more = data.length == 50;
        case AppFailure<List<HmsRecord>>(:final message):
          error = message;
      }
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Patient history'),
    content: SizedBox(
      width: 680,
      height: MediaQuery.sizeOf(context).height * .65,
      child: Column(
        children: [
          PatientBanner(widget.patient),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Include other accessible visits'),
            value: allVisits,
            onChanged: (value) {
              setState(() => allVisits = value);
              load(reset: true);
            },
          ),
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Row(
              children: [
                Expanded(child: Text(error!)),
                TextButton(onPressed: () => load(), child: const Text('Retry')),
              ],
            ),
          Expanded(
            child: ListView(
              children: [
                if (!loading && rows.isEmpty && error == null)
                  const ListTile(title: Text('No history yet')),
                for (final row in rows)
                  ListTile(
                    leading: Icon(switch (row.text('event_type')) {
                      'result' => Icons.science_outlined,
                      'medication' => Icons.medication_outlined,
                      'bed' => Icons.bed_outlined,
                      _ => Icons.radio_button_checked,
                    }, color: const Color(0xFF2563EB)),
                    title: Text(row.text('title')),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayValue(row.text('occurred_at')),
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(row.text('details')),
                          if (row.text('event_type') == 'result' &&
                              row.id.startsWith('lab:'))
                            TextButton.icon(
                              icon: const Icon(Icons.science_outlined),
                              label: const Text('Open report'),
                              onPressed: () => showLabReport(
                                context,
                                widget.gateway,
                                row.id.substring(4),
                                encounterId: row.text('encounter_id'),
                              ),
                            ),
                        ],
                      ),
                    ),
                    isThreeLine: true,
                  ),
                if (more)
                  TextButton(
                    onPressed: loading ? null : () => load(),
                    child: const Text('Load earlier events'),
                  ),
              ],
            ),
          ),
        ],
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

class DashboardPanel extends StatefulWidget {
  const DashboardPanel({
    super.key,
    required this.gateway,
    required this.metrics,
    required this.preview,
  });
  final DataGateway gateway;
  final List<HmsRecord> metrics;
  final bool preview;
  @override
  State<DashboardPanel> createState() => _DashboardPanelState();
}

class _DashboardPanelState extends State<DashboardPanel> {
  List<HmsRecord> wards = [], audit = [];
  String? error;
  bool loading = false;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(DashboardPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.metrics, widget.metrics)) load();
  }

  Future<void> load() async {
    if (widget.preview) return;
    final request = ++generation;
    setState(() => loading = true);
    final values = await Future.wait([
      widget.gateway.list('hospital', 'ward_summary'),
      widget.gateway.list('security', 'audit_logs'),
    ]);
    if (!mounted || request != generation) return;
    setState(() {
      loading = false;
      error = null;
      if (values[0] case AppSuccess<List<HmsRecord>>(:final data)) {
        wards = data;
      }
      if (values[1] case AppSuccess<List<HmsRecord>>(:final data)) {
        audit = data;
      }
      for (final result in values) {
        if (result case AppFailure<List<HmsRecord>>(:final message)) {
          error = message;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      if (loading) const LinearProgressIndicator(),
      if (error != null)
        ListTile(
          title: Text(error!),
          trailing: TextButton(onPressed: load, child: const Text('Retry')),
        ),
      if (widget.metrics.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text('No records yet', textAlign: TextAlign.center),
        ),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final metric in widget.metrics)
            SizedBox(
              width: 220,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        metric.text('metric'),
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        metric.text('value'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 30,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 24),
      Text('Ward occupancy', style: Theme.of(context).textTheme.titleLarge),
      if (wards.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('Ward summaries appear after setup.'),
        ),
      for (final ward in wards) WardSummaryCard(ward),
      const SizedBox(height: 24),
      Text('Recent activity', style: Theme.of(context).textTheme.titleLarge),
      for (final event in audit.take(8))
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.history),
          title: Text(
            '${humanLabel(event.text('action'))} / ${event.text('table_name')}',
          ),
          subtitle: Text(displayValue(event.text('created_at'))),
        ),
    ],
  );
}

class WardSummaryCard extends StatelessWidget {
  const WardSummaryCard(this.row, {super.key});
  final HmsRecord row;
  @override
  Widget build(BuildContext context) {
    final total = int.tryParse(row.text('beds')) ?? 0;
    final used =
        (int.tryParse(row.text('occupied')) ?? 0) +
        (int.tryParse(row.text('reserved')) ?? 0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row.text('name'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: total == 0 ? 0 : used / total,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                for (final key in [
                  'beds',
                  'occupied',
                  'reserved',
                  'available',
                  'maintenance',
                  'unassigned',
                ])
                  Text('${humanLabel(key)}: ${row.text(key)}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
