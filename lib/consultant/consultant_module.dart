import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/clinical_encounter_page.dart';
import '../core/repositories/consultant_repository.dart';
import '../core/repositories/clinical_workflow_repository.dart';

const navy = Color(0xFF123D72);
const blue = Color(0xFF2563EB);
const pale = Color(0xFFF3F7FC);
const border = Color(0xFFE1E8F0);
const ink = Color(0xFF1E293B);
const muted = Color(0xFF64748B);

class ConsultantHmsApp extends StatelessWidget {
  const ConsultantHmsApp({super.key, this.onLogout});

  final VoidCallback? onLogout;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AL-HAQ HMS Consultant',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: pale,
      colorScheme: ColorScheme.fromSeed(seedColor: blue),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
      ),
    ),
    home: ConsultantShell(onLogout: onLogout),
  );
}

class ConsultantShell extends StatefulWidget {
  const ConsultantShell({super.key, this.onLogout});

  final VoidCallback? onLogout;

  @override
  State<ConsultantShell> createState() => _ConsultantShellState();
}

class _ConsultantShellState extends State<ConsultantShell> {
  static const _pages = [
    'My Queue',
    'Consultation',
    'Patient History',
    'Prescription',
    'Lab Orders',
    'Lab Results',
    'Fee & Room',
    'Referral Letter',
    'Discharge Summary',
    'Clinical Requests',
  ];
  static const _titles = [
    'Consultant Patient Queue',
    'Consultation & Clinical Notes',
    'Patient Visit History',
    'Digital Prescription',
    'Laboratory Test Orders',
    'Lab Results Review',
    'Fee & Room Finalization',
    'Referral Letter',
    'Discharge Summary',
    'Review Nursing Requests',
  ];
  static const _icons = [
    Icons.dashboard_outlined,
    Icons.medical_services_outlined,
    Icons.history,
    Icons.medication_outlined,
    Icons.biotech_outlined,
    Icons.assignment_outlined,
    Icons.payments_outlined,
    Icons.description_outlined,
    Icons.article_outlined,
    Icons.rule_folder_outlined,
  ];

  final _repository = const ConsultantRepository();
  final _consultationFormKey = GlobalKey<FormState>();
  final _prescriptionFormKey = GlobalKey<FormState>();
  final _decisionFormKey = GlobalKey<FormState>();
  final _documentFormKey = GlobalKey<FormState>();

  final _bloodPressure = TextEditingController();
  final _pulseRate = TextEditingController();
  final _temperature = TextEditingController();
  final _weight = TextEditingController();
  final _medicalHistory = TextEditingController();
  final _clinicalExamination = TextEditingController();
  final _diagnosis = TextEditingController();
  final _treatmentPlan = TextEditingController();
  final _followUp = TextEditingController();
  final _medicine = TextEditingController();
  final _strengthDose = TextEditingController();
  final _duration = TextEditingController();
  final _decisionReason = TextEditingController();
  final _documentContent = TextEditingController();

  int _selectedPage = 0;
  bool _identityLoading = true;
  bool _pageLoading = false;
  bool _saving = false;
  bool _feeWaived = false;
  String? _identityError;
  String? _pageError;
  String? _frequency;
  String? _route;
  String? _feeScheduleId;
  String? _roomId;
  String? _routingDecision;
  Map<String, dynamic>? _doctor;
  Map<String, dynamic>? _selectedEncounter;
  Stream<List<Map<String, dynamic>>>? _queueStream;
  List<Map<String, dynamic>> _history = const [];
  List<Map<String, dynamic>> _prescriptions = const [];
  List<Map<String, dynamic>> _labTests = const [];
  List<Map<String, dynamic>> _labResults = const [];
  List<Map<String, dynamic>> _feeSchedules = const [];
  List<Map<String, dynamic>> _rooms = const [];
  final Set<String> _selectedTestIds = {};
  final List<Map<String, String>> _prescriptionItems = [];

  @override
  void initState() {
    super.initState();
    _loadDoctor();
  }

  @override
  void dispose() {
    _bloodPressure.dispose();
    _pulseRate.dispose();
    _temperature.dispose();
    _weight.dispose();
    _medicalHistory.dispose();
    _clinicalExamination.dispose();
    _diagnosis.dispose();
    _treatmentPlan.dispose();
    _followUp.dispose();
    _medicine.dispose();
    _strengthDose.dispose();
    _duration.dispose();
    _decisionReason.dispose();
    _documentContent.dispose();
    super.dispose();
  }

  Future<void> _loadDoctor() async {
    setState(() {
      _identityLoading = true;
      _identityError = null;
      _doctor = null;
      _queueStream = null;
    });
    final result = await _repository.resolveDoctor();
    if (!mounted) return;
    switch (result) {
      case AppSuccess<Map<String, dynamic>?>(:final data):
        setState(() {
          _doctor = data;
          _identityLoading = false;
          if (data != null) {
            _queueStream = _repository.watchQueue(data['id'] as String);
          }
        });
      case AppFailure<Map<String, dynamic>?>(:final message):
        setState(() {
          _identityError = message;
          _identityLoading = false;
        });
    }
  }

  void _selectPage(int page) {
    setState(() => _selectedPage = page);
    if (page > 0 && _selectedEncounter != null) _loadPage();
  }

  Future<void> _selectEncounter(Map<String, dynamic> encounter) async {
    setState(() {
      _selectedEncounter = encounter;
      _selectedPage = 1;
      _prescriptionItems.clear();
      _selectedTestIds.clear();
    });
    await _loadPage();
  }

  Future<void> _loadPage() async {
    final encounter = _selectedEncounter;
    if (encounter == null || _doctor == null) return;
    setState(() {
      _pageLoading = true;
      _pageError = null;
    });

    String? error;
    switch (_selectedPage) {
      case 1:
        final result = await _repository.loadConsultation(
          encounter['id'] as String,
        );
        switch (result) {
          case AppSuccess<Map<String, dynamic>>(:final data):
            _hydrateConsultation(data);
          case AppFailure<Map<String, dynamic>>(:final message):
            error = message;
        }
      case 2:
        final result = await _repository.loadHistory(
          doctorId: _doctor!['id'] as String,
          patientId: encounter['patient_id'] as String,
        );
        switch (result) {
          case AppSuccess<List<Map<String, dynamic>>>(:final data):
            _history = data;
          case AppFailure<List<Map<String, dynamic>>>(:final message):
            error = message;
        }
      case 3:
        final result = await _repository.loadPrescriptions(
          encounter['id'] as String,
        );
        switch (result) {
          case AppSuccess<List<Map<String, dynamic>>>(:final data):
            _prescriptions = data;
          case AppFailure<List<Map<String, dynamic>>>(:final message):
            error = message;
        }
      case 4:
        final result = await _repository.loadLabTests();
        switch (result) {
          case AppSuccess<List<Map<String, dynamic>>>(:final data):
            _labTests = data;
          case AppFailure<List<Map<String, dynamic>>>(:final message):
            error = message;
        }
      case 5:
        final result = await _repository.loadLabResults(
          encounter['id'] as String,
        );
        switch (result) {
          case AppSuccess<List<Map<String, dynamic>>>(:final data):
            _labResults = data;
          case AppFailure<List<Map<String, dynamic>>>(:final message):
            error = message;
        }
      case 6:
        final result = await _repository.loadFeeAndRooms();
        switch (result) {
          case AppSuccess<Map<String, List<Map<String, dynamic>>>>(:final data):
            _feeSchedules = data['fees']!;
            _rooms = data['rooms']!;
            final decisionResult = await _repository.loadDecision(
              encounter['id'] as String,
            );
            switch (decisionResult) {
              case AppSuccess<Map<String, dynamic>?>(:final data):
                _hydrateDecision(data);
              case AppFailure<Map<String, dynamic>?>(:final message):
                error = message;
            }
          case AppFailure<Map<String, List<Map<String, dynamic>>>>(
            :final message,
          ):
            error = message;
        }
      case 7:
      case 8:
        final result = await _repository.loadDocument(
          encounterId: encounter['id'] as String,
          documentType: _selectedPage == 7 ? 'referral' : 'discharge',
        );
        switch (result) {
          case AppSuccess<Map<String, dynamic>?>(:final data):
            _documentContent.text = data?['content'] as String? ?? '';
          case AppFailure<Map<String, dynamic>?>(:final message):
            error = message;
        }
    }
    if (!mounted) return;
    setState(() {
      _pageLoading = false;
      _pageError = error;
    });
  }

  void _hydrateConsultation(Map<String, dynamic> record) {
    final vitals = _firstRelated(record['triage_vitals']);
    final note = _firstRelated(record['consultation_notes']);
    _bloodPressure.text = vitals?['blood_pressure']?.toString() ?? '';
    _pulseRate.text = vitals?['pulse_rate']?.toString() ?? '';
    _temperature.text = vitals?['temperature']?.toString() ?? '';
    _weight.text = vitals?['weight_kg']?.toString() ?? '';
    _medicalHistory.text = note?['medical_history']?.toString() ?? '';
    _clinicalExamination.text = note?['clinical_examination']?.toString() ?? '';
    _diagnosis.text = note?['provisional_diagnosis']?.toString() ?? '';
    _treatmentPlan.text = note?['treatment_plan']?.toString() ?? '';
    _followUp.text = note?['follow_up_remarks']?.toString() ?? '';
  }

  void _hydrateDecision(Map<String, dynamic>? decision) {
    _feeScheduleId = decision?['fee_schedule_id'] as String?;
    _roomId = decision?['room_id'] as String?;
    _feeWaived = decision?['fee_waived'] as bool? ?? false;
    _routingDecision = decision?['routing_decision'] as String?;
    _decisionReason.text = decision?['reason'] as String? ?? '';
  }

  Map<String, dynamic>? _firstRelated(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first as Map);
    }
    return null;
  }

  Widget _card({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(18),
  }) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    child: Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (_identityLoading) {
      return _shell(
        body: const Center(child: CircularProgressIndicator()),
        wide: wide,
      );
    }
    if (_identityError != null) {
      return _shell(
        body: _errorState(_identityError!, _loadDoctor),
        wide: wide,
      );
    }
    if (_doctor == null) {
      return _shell(
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Your account has no doctor profile. Ask the administrator to link one in Doctors Registry.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        wide: wide,
      );
    }
    return _shell(body: _pageContent(), wide: wide);
  }

  Widget _shell({required Widget body, required bool wide}) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      title: Row(
        children: [
          const Icon(Icons.local_hospital_rounded, color: blue, size: 28),
          const SizedBox(width: 10),
          const Text(
            'AL-HAQ HMS',
            style: TextStyle(color: navy, fontWeight: FontWeight.w800),
          ),
          const Spacer(),
          if (wide)
            Text(
              _doctor?['full_name'] as String? ?? 'Consultant Portal',
              style: const TextStyle(color: muted, fontSize: 14),
            ),
          if (widget.onLogout != null)
            IconButton(
              tooltip: 'Log out',
              onPressed: widget.onLogout,
              icon: const Icon(Icons.logout, color: muted),
            ),
        ],
      ),
    ),
    drawer: wide ? null : Drawer(child: _navigation()),
    body: Row(
      children: [
        if (wide) SizedBox(width: 245, child: _navigation()),
        Expanded(child: body),
      ],
    ),
  );

  Widget _navigation() => Material(
    color: Colors.white,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _doctor?['full_name'] as String? ?? 'Consultant',
                style: const TextStyle(fontWeight: FontWeight.bold, color: ink),
              ),
              const SizedBox(height: 4),
              Text(
                _doctor?['specialization'] as String? ?? '',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: border),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(10),
            itemCount: _pages.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Material(
                color: Colors.white,
                child: ListTile(
                  selected: _selectedPage == index,
                  selectedTileColor: const Color(0xFFEAF1FF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  leading: Icon(
                    _icons[index],
                    color: _selectedPage == index ? blue : muted,
                  ),
                  title: Text(
                    _pages[index],
                    style: TextStyle(
                      color: _selectedPage == index ? blue : ink,
                      fontWeight: _selectedPage == index
                          ? FontWeight.w700
                          : FontWeight.w500,
                      fontSize: 13,
                    ),
                  ),
                  onTap: () {
                    _selectPage(index);
                    if (Scaffold.of(context).isDrawerOpen) {
                      Navigator.of(context).pop();
                    }
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _pageContent() => SingleChildScrollView(
    padding: const EdgeInsets.all(22),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1250),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _titles[_selectedPage],
              style: const TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _selectedEncounter == null
                  ? 'Choose an encounter assigned to your doctor profile.'
                  : 'Patient: ${_patient(_selectedEncounter!)['full_name'] ?? 'Unknown'}',
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 22),
            if (_selectedPage == 0)
              _queue()
            else if (_selectedEncounter == null)
              _selectEncounterPrompt()
            else if (_pageLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_pageError != null)
              _errorState(_pageError!, _loadPage)
            else
              _selectedPageContent(),
          ],
        ),
      ),
    ),
  );

  Widget _queue() => StreamBuilder<List<Map<String, dynamic>>>(
    stream: _queueStream,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _errorState(
          'Unable to load your queue. Please try again.',
          () async {
            setState(() {
              _queueStream = _repository.watchQueue(_doctor!['id'] as String);
            });
          },
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final encounters = snapshot.data ?? const <Map<String, dynamic>>[];
      if (encounters.isEmpty) return _emptyState();
      final waiting = encounters
          .where((row) => row['status'] == 'waiting')
          .length;
      final consulting = encounters
          .where((row) => row['status'] == 'in_consultation')
          .length;
      final completed = encounters
          .where((row) => row['status'] == 'completed')
          .length;
      return Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _stat(
                  'Waiting',
                  waiting,
                  Icons.hourglass_top,
                  const Color(0xFFF59E0B),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _stat(
                  'In Progress',
                  consulting,
                  Icons.medical_services,
                  blue,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _stat(
                  'Completed',
                  completed,
                  Icons.check_circle,
                  const Color(0xFF15803D),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Assigned encounters',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
                const SizedBox(height: 12),
                for (final encounter in encounters) _queueRow(encounter),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _stat(String title, int value, IconData icon, Color color) => _card(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(height: 12),
        Text(
          '$value',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        Text(title, style: const TextStyle(color: muted, fontSize: 12)),
      ],
    ),
  );

  Widget _queueRow(Map<String, dynamic> encounter) {
    final patient = _patient(encounter);
    final token = encounter['token_number']?.toString() ?? '—';
    final name = patient['full_name']?.toString() ?? 'Unknown patient';
    final mrn = patient['medical_record_number']?.toString() ?? '—';
    final status = encounter['status']?.toString() ?? 'unknown';
    return Material(
      color: Colors.white,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFEAF1FF),
          child: Text(
            token.length > 2 ? token.substring(token.length - 2) : token,
          ),
        ),
        title: Text(name),
        subtitle: Text(
          '$mrn · ${patient['gender'] ?? '—'} · ${encounter['chief_complaint'] ?? ''}',
        ),
        trailing: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            _statusBadge(status),
            FilledButton(
              onPressed: () => _selectEncounter(encounter),
              child: const Text('Open'),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _patient(Map<String, dynamic> encounter) =>
      _firstRelated(encounter['patients']) ?? const <String, dynamic>{};

  Widget _statusBadge(String status) {
    final normalized = status.replaceAll('_', ' ');
    final color = status == 'waiting'
        ? const Color(0xFFF59E0B)
        : status == 'completed' || status == 'discharged'
        ? const Color(0xFF15803D)
        : blue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        normalized,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _selectEncounterPrompt() => _card(
    child: Column(
      children: [
        const Text('Select a patient from My Queue to continue.'),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => _selectPage(0),
          child: const Text('Open My Queue'),
        ),
      ],
    ),
  );

  Widget _selectedPageContent() => switch (_selectedPage) {
    1 => _consultationPage(),
    2 => _historyPage(),
    3 => _prescriptionPage(),
    4 => _labOrdersPage(),
    5 => _labResultsPage(),
    6 => _decisionPage(),
    7 => _documentPage('referral', 'Referral letter'),
    8 => _documentPage('discharge', 'Discharge summary'),
    _ =>
      _selectedEncounter!['encounter_type'] != 'inpatient' ||
              _selectedEncounter!['status'] != 'admitted'
          ? _card(
              child: const Text(
                'Clinical order requests are available for active inpatient encounters.',
              ),
            )
          : ClinicalRequestReviewPanel(
              encounterId: _selectedEncounter!['id'] as String,
              gateway: const ClinicalWorkflowRepository(),
            ),
  };

  Widget _patientBanner() {
    final encounter = _selectedEncounter!;
    final patient = _patient(encounter);
    return _card(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 24,
        runSpacing: 12,
        children: [
          _info('Patient name', patient['full_name']),
          _info('Medical record number', patient['medical_record_number']),
          _info('Token', encounter['token_number']),
          _info('Gender', patient['gender']),
          _info('Contact', patient['phone']),
          _info('Chief complaint', encounter['chief_complaint']),
        ],
      ),
    );
  }

  Widget _info(String label, dynamic value) => SizedBox(
    width: 215,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            color: muted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(value?.toString().isNotEmpty == true ? value.toString() : '—'),
      ],
    ),
  );

  Widget _consultationPage() => Form(
    key: _consultationFormKey,
    child: Column(
      children: [
        _patientBanner(),
        const SizedBox(height: 16),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Vitals and consultation notes',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
              const SizedBox(height: 14),
              _gridFields([
                _textField(
                  'Blood pressure',
                  _bloodPressure,
                  requiredField: true,
                ),
                _textField(
                  'Pulse rate',
                  _pulseRate,
                  requiredField: true,
                  numeric: true,
                ),
                _textField(
                  'Temperature',
                  _temperature,
                  requiredField: true,
                  numeric: true,
                ),
                _textField(
                  'Weight (kg)',
                  _weight,
                  requiredField: true,
                  numeric: true,
                ),
                _textField('Medical history', _medicalHistory, lines: 3),
                _textField(
                  'Clinical examination',
                  _clinicalExamination,
                  lines: 3,
                  requiredField: true,
                ),
                _textField(
                  'Provisional diagnosis',
                  _diagnosis,
                  requiredField: true,
                ),
                _textField(
                  'Treatment plan',
                  _treatmentPlan,
                  lines: 3,
                  requiredField: true,
                ),
                _textField('Follow-up remarks', _followUp, lines: 2),
              ]),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _saveConsultation,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save consultation'),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _saveConsultation() async {
    if (!(_consultationFormKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final result = await _repository.saveConsultation(
      encounterId: _selectedEncounter!['id'] as String,
      vitals: {
        'blood_pressure': _bloodPressure.text.trim(),
        'pulse_rate': _pulseRate.text.trim(),
        'temperature': _temperature.text.trim(),
        'weight_kg': _weight.text.trim(),
      },
      note: {
        'medical_history': _medicalHistory.text.trim(),
        'clinical_examination': _clinicalExamination.text.trim(),
        'provisional_diagnosis': _diagnosis.text.trim(),
        'treatment_plan': _treatmentPlan.text.trim(),
        'follow_up_remarks': _followUp.text.trim(),
      },
    );
    if (!mounted) return;
    setState(() => _saving = false);
    _showResult(result, 'Consultation saved.', retry: _saveConsultation);
  }

  Widget _historyPage() => Column(
    children: [
      _patientBanner(),
      const SizedBox(height: 16),
      if (_history.isEmpty)
        _emptyState()
      else
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Patient visit history',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
              const SizedBox(height: 10),
              for (final visit in _history)
                Builder(
                  builder: (context) {
                    final note = _firstRelated(visit['consultation_notes']);
                    return Material(
                      color: Colors.white,
                      child: ListTile(
                        leading: const Icon(Icons.history, color: blue),
                        title: Text(
                          '${visit['started_at'] ?? ''} · ${visit['token_number'] ?? 'No token'}',
                        ),
                        subtitle: Text(
                          '${visit['chief_complaint'] ?? 'No complaint recorded'}'
                          '${note?['provisional_diagnosis'] == null ? '' : ' · ${note!['provisional_diagnosis']}'}',
                        ),
                        trailing: _statusBadge(
                          visit['status']?.toString() ?? 'unknown',
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
    ],
  );

  Widget _prescriptionPage() => Column(
    children: [
      _patientBanner(),
      const SizedBox(height: 16),
      _card(
        child: Form(
          key: _prescriptionFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Prescription items',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              _gridFields([
                _textField('Medicine name', _medicine, requiredField: true),
                _textField(
                  'Strength / dose',
                  _strengthDose,
                  requiredField: true,
                ),
                DropdownButtonFormField<String>(
                  initialValue: _frequency,
                  decoration: const InputDecoration(labelText: 'Frequency'),
                  validator: (value) =>
                      value == null ? 'Select frequency' : null,
                  items:
                      const [
                            'Once daily',
                            'Twice daily',
                            'Three times daily',
                            'Four times daily',
                            'As needed',
                          ]
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => setState(() => _frequency = value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _route,
                  decoration: const InputDecoration(labelText: 'Route'),
                  validator: (value) => value == null ? 'Select route' : null,
                  items:
                      const [
                            'Oral',
                            'Eye drops',
                            'Topical',
                            'Injection',
                            'Inhalation',
                          ]
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => setState(() => _route = value),
                ),
                _textField('Duration', _duration, requiredField: true),
              ]),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _addPrescriptionItem,
                icon: const Icon(Icons.add),
                label: const Text('Add item'),
              ),
              if (_prescriptionItems.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (var index = 0; index < _prescriptionItems.length; index++)
                  ListTile(
                    title: Text(_prescriptionItems[index]['medicine_name']!),
                    subtitle: Text(
                      '${_prescriptionItems[index]['strength_dose']} · '
                      '${_prescriptionItems[index]['frequency']} · '
                      '${_prescriptionItems[index]['route']} · '
                      '${_prescriptionItems[index]['duration']}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove item',
                      onPressed: () =>
                          setState(() => _prescriptionItems.removeAt(index)),
                      icon: const Icon(Icons.close),
                    ),
                  ),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _savePrescription,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save prescription'),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      _recordsCard(
        title: 'Saved prescriptions',
        records: _prescriptions,
        builder: (record) {
          final items = record['prescription_items'] as List? ?? const [];
          return ListTile(
            leading: const Icon(Icons.medication_outlined, color: blue),
            title: Text('${items.length} item(s)'),
            subtitle: Text('Issued ${record['issued_at'] ?? ''}'),
          );
        },
      ),
    ],
  );

  void _addPrescriptionItem() {
    if (!(_prescriptionFormKey.currentState?.validate() ?? false)) return;
    setState(() {
      _prescriptionItems.add({
        'medicine_name': _medicine.text.trim(),
        'strength_dose': _strengthDose.text.trim(),
        'frequency': _frequency!,
        'route': _route!,
        'duration': _duration.text.trim(),
      });
      _medicine.clear();
      _strengthDose.clear();
      _duration.clear();
      _frequency = null;
      _route = null;
    });
  }

  Future<void> _savePrescription() async {
    if (_prescriptionItems.isEmpty) {
      _message('Add at least one medicine before saving.');
      return;
    }
    setState(() => _saving = true);
    final result = await _repository.savePrescription(
      encounterId: _selectedEncounter!['id'] as String,
      items: List<Map<String, String>>.from(_prescriptionItems),
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (result is AppSuccess<void>) _prescriptionItems.clear();
    });
    _showResult(result, 'Prescription saved.', retry: _savePrescription);
    if (result is AppSuccess<void>) await _loadPage();
  }

  Widget _labOrdersPage() => Column(
    children: [
      _patientBanner(),
      const SizedBox(height: 16),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Available investigations',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            if (_labTests.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text('No records yet'),
              )
            else
              for (final test in _labTests)
                CheckboxListTile(
                  value: _selectedTestIds.contains(test['id'] as String),
                  title: Text(test['name'] as String? ?? ''),
                  subtitle: (test['specimen'] as String?)?.isNotEmpty == true
                      ? Text(test['specimen'] as String)
                      : null,
                  activeColor: blue,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (selected) => setState(() {
                    final id = test['id'] as String;
                    if (selected == true) {
                      _selectedTestIds.add(id);
                    } else {
                      _selectedTestIds.remove(id);
                    }
                  }),
                ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _saving ? null : _saveLabOrders,
                child: Text(_saving ? 'Saving…' : 'Submit selected tests'),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Future<void> _saveLabOrders() async {
    if (_selectedTestIds.isEmpty) {
      _message('Select at least one investigation.');
      return;
    }
    setState(() => _saving = true);
    final result = await _repository.saveLabOrders(
      encounterId: _selectedEncounter!['id'] as String,
      doctorId: _doctor!['id'] as String,
      testIds: _selectedTestIds.toList(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    _showResult(result, 'Lab orders saved.', retry: _saveLabOrders);
  }

  Widget _labResultsPage() => Column(
    children: [
      _patientBanner(),
      const SizedBox(height: 16),
      _recordsCard(
        title: 'Investigation results',
        records: _labResults,
        builder: (order) {
          final test = _firstRelated(order['lab_tests']);
          final results = order['lab_results'] as List? ?? const [];
          return ListTile(
            leading: const Icon(Icons.biotech_outlined, color: blue),
            title: Text(test?['name']?.toString() ?? 'Investigation'),
            subtitle: Text(
              results.isEmpty
                  ? 'No result entered · ${order['status'] ?? ''}'
                  : results
                        .map(
                          (row) =>
                              '${row['parameter_name']}: ${row['result_value']} (${row['flag']})',
                        )
                        .join('\n'),
            ),
            isThreeLine: results.length > 1,
            trailing: _statusBadge(order['status']?.toString() ?? 'unknown'),
          );
        },
      ),
    ],
  );

  Widget _decisionPage() => Column(
    children: [
      _patientBanner(),
      const SizedBox(height: 16),
      _card(
        child: Form(
          key: _decisionFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Fee and routing decision',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              if (_feeSchedules.isEmpty)
                const Text('No records yet')
              else
                DropdownButtonFormField<String>(
                  initialValue: _feeScheduleId,
                  decoration: const InputDecoration(
                    labelText: 'Consultation fee schedule',
                  ),
                  validator: (value) =>
                      !_feeWaived && value == null ? 'Select a fee' : null,
                  items: _feeSchedules
                      .map(
                        (fee) => DropdownMenuItem(
                          value: fee['id'] as String,
                          child: Text(
                            '${fee['service_name']} · ${fee['amount']}',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _feeScheduleId = value),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Waive consultation fee'),
                value: _feeWaived,
                onChanged: (value) => setState(() => _feeWaived = value),
              ),
              DropdownButtonFormField<String>(
                initialValue: _routingDecision,
                decoration: const InputDecoration(
                  labelText: 'Routing decision',
                ),
                validator: (value) =>
                    value == null ? 'Select a routing decision' : null,
                items:
                    const {
                          'discharge': 'Discharge',
                          'admit': 'Admit',
                          'ot': 'Send to operating theatre',
                          'referral': 'Refer to another service',
                        }.entries
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                        )
                        .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _routingDecision = value);
                },
              ),
              if (_routingDecision == 'admit' || _routingDecision == 'ot')
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: _rooms.isEmpty
                      ? const Text('No records yet')
                      : DropdownButtonFormField<String>(
                          initialValue: _roomId,
                          decoration: const InputDecoration(
                            labelText: 'Available room',
                          ),
                          validator: (value) =>
                              value == null ? 'Select an available room' : null,
                          items: _rooms.map((room) {
                            final beds = (room['beds'] as List? ?? const [])
                                .whereType<Map>()
                                .toList();
                            final availableBeds = beds
                                .where((bed) => bed['status'] == 'available')
                                .length;
                            final ward = (room['wards'] as Map?)?['name'];
                            final dailyRate = room['daily_rate'] ?? 0;
                            return DropdownMenuItem(
                              value: room['id'] as String,
                              child: Text(
                                '${room['room_number']} · '
                                '${room['room_type']}'
                                '${ward == null ? '' : ' · $ward'}'
                                ' · $availableBeds/${beds.length} beds'
                                ' · Rs. $dailyRate/bed/day',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (value) => setState(() => _roomId = value),
                        ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _decisionReason,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason / instructions',
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _saveDecision,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save decision'),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Future<void> _saveDecision() async {
    if (!(_decisionFormKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final result = await _repository.saveDecision(
      encounterId: _selectedEncounter!['id'] as String,
      doctorId: _doctor!['id'] as String,
      feeScheduleId: _feeWaived ? null : _feeScheduleId,
      feeWaived: _feeWaived,
      routingDecision: _routingDecision!,
      roomId: _routingDecision == 'admit' || _routingDecision == 'ot'
          ? _roomId
          : null,
      reason: _decisionReason.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    _showResult(result, 'Fee and room decision saved.', retry: _saveDecision);
  }

  Widget _documentPage(String type, String title) => Column(
    children: [
      _patientBanner(),
      const SizedBox(height: 16),
      _card(
        child: Form(
          key: _documentFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _documentContent,
                minLines: 8,
                maxLines: 16,
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter the document content'
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Clinical content',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _saving ? null : () => _saveDocument(type),
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save $title'),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Future<void> _saveDocument(String type) async {
    if (!(_documentFormKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final result = await _repository.saveDocument(
      encounterId: _selectedEncounter!['id'] as String,
      doctorId: _doctor!['id'] as String,
      documentType: type,
      content: _documentContent.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    _showResult(result, 'Document saved.', retry: () => _saveDocument(type));
  }

  Widget _recordsCard({
    required String title,
    required List<Map<String, dynamic>> records,
    required Widget Function(Map<String, dynamic>) builder,
  }) => _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        const SizedBox(height: 10),
        if (records.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text('No records yet'),
          )
        else
          for (final record in records) builder(record),
      ],
    ),
  );

  Widget _gridFields(List<Widget> children) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth > 720 ? 2 : 1;
      final width = (constraints.maxWidth - (columns - 1) * 14) / columns;
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: children
            .map((child) => SizedBox(width: width, child: child))
            .toList(),
      );
    },
  );

  Widget _textField(
    String label,
    TextEditingController controller, {
    bool requiredField = false,
    bool numeric = false,
    int lines = 1,
  }) => TextFormField(
    controller: controller,
    maxLines: lines,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    validator: requiredField
        ? (value) {
            if (value == null || value.trim().isEmpty) {
              return 'This field is required';
            }
            if (numeric && double.tryParse(value.trim()) == null) {
              return 'Enter a valid number';
            }
            if (numeric && double.parse(value.trim()) <= 0) {
              return 'Value must be greater than zero';
            }
            return null;
          }
        : null,
    decoration: InputDecoration(
      labelText: label,
      alignLabelWithHint: lines > 1,
    ),
  );

  Widget _emptyState() => _card(
    child: const Center(
      child: Padding(
        padding: EdgeInsets.all(14),
        child: Text('No records yet'),
      ),
    ),
  );

  Widget _errorState(String message, Future<void> Function() retry) => _card(
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      ],
    ),
  );

  void _showResult(
    AppResult<void> result,
    String successMessage, {
    required Future<void> Function() retry,
  }) {
    switch (result) {
      case AppSuccess<void>():
        _message(successMessage);
      case AppFailure<void>(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            action: SnackBarAction(label: 'Retry', onPressed: () => retry()),
          ),
        );
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
