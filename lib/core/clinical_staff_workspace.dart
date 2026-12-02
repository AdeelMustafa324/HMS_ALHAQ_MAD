import 'package:flutter/material.dart';

import 'app_result.dart';
import 'clinical_encounter_page.dart';
import 'auth/staff_profile.dart';
import 'repositories/clinical_workflow_repository.dart';
import 'supabase_client.dart';

class ClinicalStaffWorkspace extends StatefulWidget {
  const ClinicalStaffWorkspace({
    super.key,
    required this.profile,
    required this.workspaceRole,
    required this.onLogout,
    this.workflowGateway,
  });

  final StaffProfile profile;
  final UserRole workspaceRole;
  final VoidCallback onLogout;
  final ClinicalWorkflowGateway? workflowGateway;

  @override
  State<ClinicalStaffWorkspace> createState() => _ClinicalStaffWorkspaceState();
}

class _ClinicalStaffWorkspaceState extends State<ClinicalStaffWorkspace> {
  late final ClinicalWorkflowGateway _workflowGateway =
      widget.workflowGateway ?? const ClinicalWorkflowRepository();
  late Future<_WorkspaceData> _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<_WorkspaceData> _load() async {
    final assignments = await supabaseClient
        .from('clinical_staff_assignments')
        .select(
          'id, assignment_role, department_id, ward_id, wing, room_id, bed_id, '
          'bed_range_start_id, bed_range_end_id, '
          'reporting_head_nurse_id, doctor_id, shift_name, shift_start, '
          'shift_end, wards(name), rooms(room_number), beds(bed_number), '
          'bed_range_start:beds!clinical_staff_assignments_bed_range_start_id_fkey(bed_number), '
          'bed_range_end:beds!clinical_staff_assignments_bed_range_end_id_fkey(bed_number), '
          'departments(name), doctors(full_name, category, specialization), '
          'clinical_staff_shifts(weekday, shift_name, starts_at, ends_at, is_active)',
        )
        .eq('staff_profile_id', widget.profile.id)
        .eq('is_active', true);
    final supervised = widget.workspaceRole == UserRole.headNurse
        ? await _loadSupervisedNurses()
        : <Map<String, dynamic>>[];
    return _WorkspaceData(
      assignments: List<Map<String, dynamic>>.from(assignments),
      supervisedNurses: supervised,
    );
  }

  Future<List<Map<String, dynamic>>> _loadSupervisedNurses() async {
    final assignments = await supabaseClient
        .from('clinical_staff_assignments')
        .select(
          'staff_profile_id, ward_id, wing, room_id, bed_id, '
          'bed_range_start_id, bed_range_end_id, '
          'bed_range_start:beds!clinical_staff_assignments_bed_range_start_id_fkey(bed_number), '
          'bed_range_end:beds!clinical_staff_assignments_bed_range_end_id_fkey(bed_number), '
          'shift_name, '
          'clinical_staff_shifts(weekday, shift_name, starts_at, ends_at, is_active)',
        )
        .eq('reporting_head_nurse_id', widget.profile.id)
        .eq('assignment_role', 'nurse')
        .eq('is_active', true);
    final rows = List<Map<String, dynamic>>.from(assignments);
    if (rows.isEmpty) return const [];
    final ids = rows
        .map((row) => row['staff_profile_id'] as String)
        .toSet()
        .toList();
    final profiles = await supabaseClient
        .from('staff_profiles')
        .select('id, full_name, username, status')
        .inFilter('id', ids);
    final byId = {
      for (final profile in profiles)
        profile['id'] as String: Map<String, dynamic>.from(profile),
    };
    return rows
        .map((row) => {...row, 'staff': byId[row['staff_profile_id']]})
        .toList();
  }

  String _title() => switch (widget.workspaceRole) {
    UserRole.nurse => 'Nurse Workspace',
    UserRole.headNurse => 'Head Nurse Workspace',
    UserRole.medicalOfficer => 'Medical Officer Workspace',
    _ => 'Clinical Staff Workspace',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_title()),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(() => _data = _load()),
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: 'Sign out',
          onPressed: widget.onLogout,
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    body: FutureBuilder<_WorkspaceData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load your clinical staff assignments.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(snapshot.error.toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => setState(() => _data = _load()),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }
        final data = snapshot.data!;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Welcome, ${widget.profile.fullName}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text('Username: ${widget.profile.username}'),
            const SizedBox(height: 20),
            Text(
              widget.workspaceRole == UserRole.headNurse
                  ? 'Supervisory assignments'
                  : 'My assignments',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (data.assignments.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No active clinical assignment is configured. Contact an administrator.',
                  ),
                ),
              )
            else
              for (final assignment in data.assignments)
                _assignmentCard(context, assignment),
            if (widget.workspaceRole == UserRole.headNurse) ...[
              const SizedBox(height: 16),
              Text(
                'Supervised nurses',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (data.supervisedNurses.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No active nurses are assigned to your scope.'),
                  ),
                )
              else
                for (final nurse in data.supervisedNurses)
                  _nurseCard(context, nurse),
            ],
            const SizedBox(height: 20),
            _ClinicalEncounterList(
              workspaceRole: widget.workspaceRole,
              gateway: _workflowGateway,
            ),
          ],
        );
      },
    ),
  );

  Widget _assignmentCard(
    BuildContext context,
    Map<String, dynamic> assignment,
  ) {
    final department = _nestedName(assignment['departments']);
    final ward = _nestedName(assignment['wards']);
    final room = _nestedName(assignment['rooms'], 'room_number');
    final bed = _nestedName(assignment['beds'], 'bed_number');
    final bedRangeStart = _nestedName(
      assignment['bed_range_start'],
      'bed_number',
    );
    final bedRangeEnd = _nestedName(assignment['bed_range_end'], 'bed_number');
    final doctor = _nestedName(assignment['doctors']);
    const weekdays = {
      1: 'Mon',
      2: 'Tue',
      3: 'Wed',
      4: 'Thu',
      5: 'Fri',
      6: 'Sat',
      7: 'Sun',
    };
    final shifts =
        (assignment['clinical_staff_shifts'] as List? ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .where((shift) => shift['is_active'] != false)
            .toList()
          ..sort(
            (left, right) =>
                (left['weekday'] as int).compareTo(right['weekday'] as int),
          );
    final location = [
      if (ward.isNotEmpty) ward,
      if ((assignment['wing'] as String? ?? '').isNotEmpty)
        'Wing ${assignment['wing']}',
      if (room.isNotEmpty) 'Room $room',
      if (bedRangeStart.isNotEmpty && bedRangeEnd.isNotEmpty)
        'Beds $bedRangeStart - $bedRangeEnd',
      if (bed.isNotEmpty) 'Bed $bed',
      if (department.isNotEmpty) department,
    ];
    return Card(
      child: ListTile(
        leading: const Icon(Icons.local_hospital_outlined),
        title: Text(
          location.isEmpty ? 'Clinical assignment' : location.join(' / '),
        ),
        subtitle: Text(
          [
            for (final shift in shifts)
              '${weekdays[shift['weekday']]}: ${shift['shift_name']} '
                  '(${shift['starts_at']}-${shift['ends_at']})',
            if ((assignment['shift_name'] as String? ?? '').isNotEmpty)
              'Shift: ${assignment['shift_name']} '
                  '(${assignment['shift_start'] ?? ''}-${assignment['shift_end'] ?? ''})',
            if (doctor.isNotEmpty) 'Linked doctor profile: $doctor',
          ].join('\n'),
        ),
      ),
    );
  }

  Widget _nurseCard(BuildContext context, Map<String, dynamic> nurse) {
    final staff = nurse['staff'] as Map<String, dynamic>?;
    final location = [
      if ((nurse['wing'] as String? ?? '').isNotEmpty) 'Wing ${nurse['wing']}',
      if (nurse['bed_range_start'] != null && nurse['bed_range_end'] != null)
        'Beds ${_nestedName(nurse['bed_range_start'], 'bed_number')} - '
            '${_nestedName(nurse['bed_range_end'], 'bed_number')}',
      if (nurse['room_id'] != null) 'Room assigned',
      if (nurse['bed_id'] != null) 'Bed assigned',
    ];
    return Card(
      child: ListTile(
        leading: const Icon(Icons.person_outline),
        title: Text(staff?['full_name'] as String? ?? 'Nurse'),
        subtitle: Text(
          '@${staff?['username'] ?? ''} · ${staff?['status'] ?? ''}'
          '${location.isEmpty ? '' : '\n${location.join(' / ')}'}'
          '${_formatShifts(nurse['clinical_staff_shifts'])}',
        ),
      ),
    );
  }

  String _formatShifts(Object? value) {
    const weekdays = {
      1: 'Mon',
      2: 'Tue',
      3: 'Wed',
      4: 'Thu',
      5: 'Fri',
      6: 'Sat',
      7: 'Sun',
    };
    if (value is! List) return '';
    final shifts =
        value
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .where((shift) => shift['is_active'] != false)
            .toList()
          ..sort(
            (left, right) =>
                (left['weekday'] as int).compareTo(right['weekday'] as int),
          );
    if (shifts.isEmpty) return '';
    return '\n${shifts.map((shift) => '${weekdays[shift['weekday']]} ${shift['starts_at']}-${shift['ends_at']}').join(', ')}';
  }

  String _nestedName(Object? value, [String key = 'name']) {
    if (value is Map) return value[key]?.toString() ?? '';
    if (value is List && value.isNotEmpty && value.first is Map) {
      return (value.first as Map)[key]?.toString() ?? '';
    }
    return '';
  }
}

class _ClinicalEncounterList extends StatefulWidget {
  const _ClinicalEncounterList({
    required this.workspaceRole,
    required this.gateway,
  });

  final UserRole workspaceRole;
  final ClinicalWorkflowGateway gateway;

  @override
  State<_ClinicalEncounterList> createState() => _ClinicalEncounterListState();
}

class _ClinicalEncounterListState extends State<_ClinicalEncounterList> {
  late Future<AppResult<List<Map<String, dynamic>>>> _encounters;

  @override
  void initState() {
    super.initState();
    _encounters = widget.gateway.listEncounters();
  }

  void _reload() => setState(() {
    _encounters = widget.gateway.listEncounters();
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Assigned inpatient encounters',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      FutureBuilder<AppResult<List<Map<String, dynamic>>>>(
        future: _encounters,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final result = snapshot.data;
          if (result == null) {
            return _errorCard(context, 'Unable to load assigned patients.');
          }
          return switch (result) {
            AppFailure<List<Map<String, dynamic>>>(:final message) =>
              _errorCard(context, message),
            AppSuccess<List<Map<String, dynamic>>>(:final data) =>
              _encounterCards(context, data),
          };
        },
      ),
    ],
  );

  Widget _errorCard(BuildContext context, String message) => Card(
    child: ListTile(
      title: Text(message),
      trailing: TextButton(onPressed: _reload, child: const Text('Retry')),
    ),
  );

  Widget _encounterCards(
    BuildContext context,
    List<Map<String, dynamic>> encounters,
  ) {
    if (encounters.isEmpty) {
      return const Card(
        child: ListTile(
          title: Text('No admitted patients are in your active assignment.'),
        ),
      );
    }
    return Column(
      children: [
        for (final encounter in encounters)
          Card(
            child: ListTile(
              leading: const Icon(Icons.personal_injury_outlined),
              title: Text(encounter['patient_name'] as String? ?? 'Inpatient'),
              subtitle: Text(
                [
                  'MR ${encounter['medical_record_number'] ?? ''}',
                  '${encounter['ward_name'] ?? ''} · '
                      '${encounter['room_number'] ?? ''} / ${encounter['bed_number'] ?? ''}',
                  encounter['chief_complaint'] as String? ?? '',
                ].where((value) => value.trim().isNotEmpty).join('\n'),
              ),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ClinicalEncounterPage(
                    encounter: encounter,
                    workspaceRole: widget.workspaceRole,
                    gateway: widget.gateway,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _WorkspaceData {
  const _WorkspaceData({
    required this.assignments,
    required this.supervisedNurses,
  });

  final List<Map<String, dynamic>> assignments;
  final List<Map<String, dynamic>> supervisedNurses;
}
