// Live insurance claim management backed by public.insurance_claims.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'live_records_view.dart';

class InsuranceClaimView extends StatelessWidget {
  const InsuranceClaimView({super.key});

  @override
  Widget build(BuildContext context) => const ReceptionistLiveRecordsView(
    definition: AdminRecordDefinition(
      title: 'Insurance Claims',
      description: 'Live insurance claims and submission status.',
      table: 'insurance_claims',
      orderBy: 'created_at',
      columns: {
        'claim_number': 'Claim',
        'patient_id': 'Patient',
        'requested_amount': 'Amount',
        'status': 'Status',
        'created_at': 'Created',
      },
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
  );
}
