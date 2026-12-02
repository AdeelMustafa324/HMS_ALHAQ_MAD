// Receptionist navigation to live patient, encounter, room, billing, and claims.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'cnic_lookup_view.dart';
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
        AdminRecordField(
          name: 'chief_complaint',
          label: 'Chief complaint',
        ),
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
      {
        'bed_number': 'Bed',
        'room_id': 'Room',
        'status': 'Status',
      },
      'bed_number',
      ascending: true,
      fields: [
        AdminRecordField(name: 'room_id', label: 'Room UUID'),
        AdminRecordField(name: 'bed_number', label: 'Bed number'),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'available',
          options: ['available', 'occupied', 'maintenance', 'inactive'],
        ),
      ],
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
      fields: [
        AdminRecordField(name: 'invoice_number', label: 'Invoice number'),
        AdminRecordField(name: 'patient_id', label: 'Patient UUID'),
        AdminRecordField(
          name: 'subtotal',
          label: 'Subtotal',
          numeric: true,
          initialValue: '0',
        ),
        AdminRecordField(
          name: 'discount',
          label: 'Discount',
          numeric: true,
          initialValue: '0',
        ),
        AdminRecordField(name: 'total', label: 'Total', numeric: true),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'unpaid',
          options: ['unpaid', 'partially_paid', 'paid', 'void'],
        ),
      ],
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
    _ReceptionPage(
      'Print Log',
      Icons.print_outlined,
      'print_logs',
      {
        'document_type': 'Document',
        'patient_id': 'Patient',
        'printed_at': 'Time',
      },
      'printed_at',
    ),
    _ReceptionPage(
      'Insurance Claims',
      Icons.health_and_safety,
      'insurance_claims',
      {
        'claim_number': 'Claim',
        'patient_id': 'Patient',
        'requested_amount': 'Amount',
        'status': 'Status',
        'created_at': 'Created',
      },
      'created_at',
      fields: [
        AdminRecordField(name: 'patient_id', label: 'Patient UUID'),
        AdminRecordField(name: 'encounter_id', label: 'Encounter UUID'),
        AdminRecordField(name: 'plan_id', label: 'Insurance plan UUID'),
        AdminRecordField(name: 'claim_number', label: 'Claim number'),
        AdminRecordField(
          name: 'requested_amount',
          label: 'Requested amount',
          numeric: true,
        ),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'draft',
          options: [
            'draft',
            'submitted',
            'under_review',
            'verified',
            'approved',
            'rejected',
            'paid',
          ],
        ),
      ],
    ),
    _ReceptionPage(
      'Insurance Verification',
      Icons.fact_check,
      'claim_documents',
      {
        'claim_id': 'Claim UUID',
        'document_name': 'Document',
        'storage_path': 'Storage Path',
        'verification_status': 'Status',
        'verified_at': 'Verified At',
      },
      'created_at',
      fields: [
        AdminRecordField(name: 'claim_id', label: 'Claim UUID'),
        AdminRecordField(name: 'document_name', label: 'Document name'),
        AdminRecordField(name: 'storage_path', label: 'Storage path'),
        AdminRecordField(
          name: 'verification_status',
          label: 'Verification status',
          initialValue: 'pending',
          options: ['pending', 'verified', 'rejected'],
        ),
      ],
    ),
  ];

  int _selected = 0;

  Widget _pageFor(int index) {
    final page = _pages[index];
    if (index == 0) return const TokenQueueView();
    if (index == 1) return const CnicLookupView();
    if (index == 2) return const RegisterPatientView();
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
        appBar: mobile
            ? AppBar(title: Text(_pages[_selected].title))
            : null,
        drawer: mobile
            ? Drawer(child: _navigation())
            : null,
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
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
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
