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
    this.openPage,
    this.onRefresh,
  });
  final DataGateway gateway;
  final List<HmsRecord> metrics;
  final bool preview;
  final ValueChanged<String>? openPage;
  final Future<void> Function()? onRefresh;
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
      wards = [];
      audit = [];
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

  String _value(HmsRecord metric) {
    final raw = metric.text('value');
    if (raw.isEmpty) return '—';
    final parts = raw.split('.');
    parts[0] = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return parts.join('.');
  }

  Widget _heading(String title, {String? link, String? table}) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (link != null && table != null && widget.openPage != null)
            TextButton(
              onPressed: () => widget.openPage!(table),
              child: Text(link),
            ),
        ],
      ),
    );
  }

  Widget _overview(List<HmsRecord> metrics) => Container(
    decoration: BoxDecoration(
      color: const Color(0xff0e3949),
      borderRadius: BorderRadius.circular(18),
    ),
    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final tiny =
            constraints.maxWidth <
            17 * MediaQuery.textScalerOf(context).scale(14);
        return Wrap(
          spacing: 6,
          runSpacing: 12,
          children: [
            for (final row in metrics)
              SizedBox(
                width: tiny
                    ? constraints.maxWidth
                    : (constraints.maxWidth - 6 * (metrics.length - 1)) /
                          metrics.length,
                child: tiny
                    ? Row(
                        children: [
                          Expanded(child: _metricLabel(row)),
                          _metricCount(row),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _metricCount(row),
                          const SizedBox(height: 2),
                          _metricLabel(row),
                        ],
                      ),
              ),
          ],
        );
      },
    ),
  );

  Widget _metricLabel(HmsRecord row) => Text(
    row.text('metric'),
    style: const TextStyle(color: Color(0xffd0e9ed), fontSize: 13),
  );
  Widget _metricCount(HmsRecord row) => Text(
    _value(row),
    style: const TextStyle(
      color: Colors.white,
      fontSize: 26,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _setup() {
    const links = [
      ('wards', 'Wards', Icons.domain_outlined),
      ('rooms', 'Rooms', Icons.meeting_room_outlined),
      ('beds', 'Beds', Icons.bed_outlined),
      ('profiles', 'Staff', Icons.badge_outlined),
      ('departments', 'Departments', Icons.account_tree_outlined),
      ('services', 'Prices', Icons.sell_outlined),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final min = MediaQuery.textScalerOf(context).scale(146);
        final count = width >= min * 6
            ? 6
            : width >= min * 3
            ? 3
            : width >= min * 2
            ? 2
            : 1;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (table, label, icon) in links)
              SizedBox(
                width: (width - (count - 1) * 8) / count,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                  ),
                  onPressed: () => widget.openPage!(table),
                  label: Text(label),
                  icon: Icon(icon, size: 20),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _metricLine(HmsRecord metric) {
    final money = metric.id == 'cash';
    final title = money ? 'Cash received today' : metric.text('metric');
    final value = '${money ? "PKR " : ""}${_value(metric)}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(226) ||
              value.length > 14;
          final amount = Text(
            value,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          );
          return stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text(title), amount],
                )
              : Row(
                  children: [
                    Expanded(child: Text(title)),
                    const SizedBox(width: 8),
                    amount,
                  ],
                );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final metrics = {for (final metric in widget.metrics) metric.id: metric};
    List<HmsRecord> takeMetrics(List<String> keys) => [
      for (final key in keys)
        if (metrics.remove(key) case final HmsRecord row) row,
    ];
    final overview = takeMetrics(['visits', 'waiting', 'admitted']);
    final beds = takeMetrics(['available', 'occupied']);
    final operations = [
      ...takeMetrics(['lab', 'unbilled', 'cash']),
      ...metrics.values,
    ];
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final content = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(mobile ? 14 : 24, 14, mobile ? 14 : 24, 32),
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
        if (overview.isNotEmpty) _overview(overview),
        if (beds.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.openPage == null
                  ? null
                  : () => widget.openPage!('ward_summary'),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 14,
                ),
                child: Row(
                  children: [
                    for (final row in beds)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row.text('metric'),
                              style: const TextStyle(color: Color(0xff456171)),
                            ),
                            Text(
                              _value(row),
                              style: const TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w700,
                                color: Color(0xff006d69),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (widget.openPage != null)
                      const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
          ),
        if (widget.openPage != null) ...[_heading('Hospital setup'), _setup()],
        if (operations.isNotEmpty) ...[
          _heading('Laboratory and billing'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, metric) in operations.indexed) ...[
                  if (index > 0) const Divider(height: 1),
                  _metricLine(metric),
                ],
              ],
            ),
          ),
        ],
        _heading('Ward occupancy', link: 'All wards', table: 'ward_summary'),
        if (wards.isEmpty && error == null && !loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Ward summaries appear after setup.'),
          ),
        for (final ward in wards) WardSummaryCard(ward),
        _heading('Recent activity', link: 'Audit log', table: 'audit_logs'),
        for (final event in audit.take(8))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.history),
            title: Text(
              '${humanLabel(event.text('action'))} · ${humanLabel(event.text('table_name').split('.').last)}',
            ),
            subtitle: Text(displayValue(event.text('created_at'))),
          ),
      ],
    );
    return widget.onRefresh == null
        ? content
        : RefreshIndicator(onRefresh: widget.onRefresh!, child: content);
  }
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
