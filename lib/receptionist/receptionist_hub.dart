// Receptionist navigation to live patient, encounter, room, billing, and claims.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'cnic_lookup_view.dart';
import 'billing_view.dart';
import 'live_records_view.dart';
import 'register_patient_view.dart';
import 'token_queue_view.dart';

class ReceptionistHub extends StatefulWidget {
  const ReceptionistHub({super.key, this.onLogout});

  final VoidCallback? onLogout;

  @override
  State<ReceptionistHub> createState() => _ReceptionistHubState();
}

class _ReceptionistHubState extends State<ReceptionistHub> {
  static const _pages = <_ReceptionPage>[
    _ReceptionPage(
      'Token Queue',
      Icons.format_list_numbered,
      'encounters',
      {
        'token_number': 'Token',
        'patient_id': 'Patient',
        'doctor_id': 'Doctor',
        'status': 'Status',
        'started_at': 'Started',
      },
      'started_at',
      editable: true,
      fields: [
        AdminRecordField(name: 'patient_id', label: 'Patient UUID'),
        AdminRecordField(
          name: 'encounter_type',
          label: 'Encounter type',
          initialValue: 'opd',
          options: ['opd', 'emergency', 'inpatient'],
        ),
        AdminRecordField(name: 'chief_complaint', label: 'Chief complaint'),
        AdminRecordField(
          name: 'doctor_id',
          label: 'Doctor UUID (optional)',
          required: false,
        ),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'waiting',
          options: [
            'waiting',
            'in_consultation',
            'admitted',
            'completed',
            'discharged',
            'cancelled',
          ],
        ),
      ],
    ),
    _ReceptionPage(
      'Identity Lookup',
      Icons.badge,
      'patients',
      {
        'medical_record_number': 'MR Number',
        'full_name': 'Patient',
        'national_id': 'National ID',
        'phone': 'Phone',
        'gender': 'Gender',
        'city': 'City',
      },
      'created_at',
      ascending: false,
    ),
    _ReceptionPage(
      'Register Patient',
      Icons.person_add_alt_1,
      'patients',
      {
        'medical_record_number': 'MR Number',
        'full_name': 'Patient',
        'national_id': 'National ID',
        'phone': 'Phone',
        'created_at': 'Registered',
      },
      'created_at',
      ascending: false,
    ),
    _ReceptionPage(
      'Bed Allocation',
      Icons.bed,
      'beds',
      {'bed_number': 'Bed', 'room_id': 'Room', 'status': 'Status'},
      'bed_number',
      ascending: true,
    ),
    _ReceptionPage(
      'Billing & Invoice',
      Icons.account_balance_wallet,
      'invoices',
      {
        'invoice_number': 'Invoice',
        'patient_id': 'Patient',
        'total': 'Total',
        'invoice_items': 'Charges',
        'status': 'Status',
        'issued_at': 'Issued',
      },
      'issued_at',
    ),
    _ReceptionPage(
      'Discharge Desk',
      Icons.gavel,
      'admissions',
      {
        'patient_id': 'Patient',
        'bed_id': 'Bed',
        'admission_reason': 'Reason',
        'status': 'Status',
        'admitted_at': 'Admitted',
      },
      'admitted_at',
      fields: [
        AdminRecordField(name: 'encounter_id', label: 'Encounter UUID'),
        AdminRecordField(name: 'patient_id', label: 'Patient UUID'),
        AdminRecordField(name: 'bed_id', label: 'Bed UUID'),
        AdminRecordField(name: 'admission_reason', label: 'Admission reason'),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          options: ['admitted', 'discharged', 'cancelled'],
        ),
        AdminRecordField(
          name: 'discharged_at',
          label: 'Discharged at (ISO date/time)',
          required: false,
        ),
      ],
    ),
    _ReceptionPage(
      'Reprint Center',
      Icons.print,
      'generated_documents',
      {
        'document_type': 'Document Type',
        'title': 'Title',
        'patient_id': 'Patient',
        'generated_at': 'Generated',
      },
      'generated_at',
      fields: [
        AdminRecordField(name: 'patient_id', label: 'Patient UUID'),
        AdminRecordField(
          name: 'document_type',
          label: 'Document type',
          initialValue: 'patient_record',
        ),
        AdminRecordField(name: 'title', label: 'Title'),
        AdminRecordField(name: 'storage_path', label: 'Storage path'),
      ],
    ),
    _ReceptionPage('Print Log', Icons.print_outlined, 'print_logs', {
      'document_type': 'Document',
      'patient_id': 'Patient',
      'printed_at': 'Time',
    }, 'printed_at'),
  ];

  int _selected = 0;

  Widget _pageFor(int index) {
    final page = _pages[index];
    if (index == 0) return const TokenQueueView();
    if (index == 1) return const CnicLookupView();
    if (index == 2) return const RegisterPatientView();
    if (page.table == 'invoices') return const BillingView();
    return ReceptionistLiveRecordsView(
      key: ValueKey(page.table),
      definition: AdminRecordDefinition(
        title: page.title,
        description: 'Live records from ${page.table}.',
        table: page.table,
        orderBy: page.orderBy,
        columns: page.columns,
        fields: page.fields,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final mobile = constraints.maxWidth < 800;
      return Scaffold(
        appBar: mobile ? AppBar(title: Text(_pages[_selected].title)) : null,
        drawer: mobile ? Drawer(child: _navigation()) : null,
        body: Row(
          children: [
            if (!mobile) SizedBox(width: 270, child: _navigation()),
            Expanded(child: _pageFor(_selected)),
          ],
        ),
      );
    },
  );

  Widget _navigation() => SafeArea(
    child: Column(
      children: [
        const ListTile(
          leading: Icon(Icons.local_hospital),
          title: Text('AL-HAQ HMS'),
          subtitle: Text('Receptionist Desk'),
        ),
        const Divider(),
        Expanded(
          child: ListView.builder(
            itemCount: _pages.length,
            itemBuilder: (context, index) => ListTile(
              selected: index == _selected,
              leading: Icon(_pages[index].icon),
              title: Text(_pages[index].title),
              onTap: () {
                setState(() => _selected = index);
                final scaffold = Scaffold.maybeOf(context);
                if (scaffold?.isDrawerOpen == true) {
                  scaffold!.closeDrawer();
                }
              },
            ),
          ),
        ),
        if (widget.onLogout != null)
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Log out'),
            onTap: widget.onLogout,
          ),
      ],
    ),
  );
}

class _ReceptionPage {
  const _ReceptionPage(
    this.title,
    this.icon,
    this.table,
    this.columns,
    this.orderBy, {
    this.ascending = false,
    this.editable = false,
    this.fields = const [],
  });

  final String title;
  final IconData icon;
  final String table;
  final Map<String, String> columns;
  final String orderBy;
  final bool ascending;
  final bool editable;
  final List<AdminRecordField> fields;
}
