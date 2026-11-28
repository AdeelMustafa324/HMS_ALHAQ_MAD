// Live admission and discharge desk backed by public.admissions.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'live_records_view.dart';

class DischargeBillingView extends StatelessWidget {
  const DischargeBillingView({super.key});

  @override
  Widget build(BuildContext context) => const ReceptionistLiveRecordsView(
    definition: AdminRecordDefinition(
      title: 'Discharge Desk',
      description: 'Live admissions and discharge status.',
      table: 'admissions',
      orderBy: 'admitted_at',
      columns: {
        'patient_id': 'Patient',
        'bed_id': 'Bed',
        'admission_reason': 'Reason',
        'status': 'Status',
        'admitted_at': 'Admitted',
      },
      fields: [
        AdminRecordField(name: 'encounter_id', label: 'Encounter UUID'),
        AdminRecordField(name: 'patient_id', label: 'Patient UUID'),
        AdminRecordField(name: 'bed_id', label: 'Bed UUID'),
        AdminRecordField(name: 'admission_reason', label: 'Admission reason'),
        AdminRecordField(
          name: 'status',
          label: 'Status',
          initialValue: 'admitted',
          options: ['admitted', 'discharged', 'cancelled'],
        ),
        AdminRecordField(
          name: 'discharged_at',
          label: 'Discharged at (ISO date/time)',
          required: false,
        ),
      ],
    ),
  );
}
