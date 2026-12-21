// Live insurance document verification backed by public.claim_documents.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'live_records_view.dart';

class InsuranceVerificationView extends StatelessWidget {
  const InsuranceVerificationView({super.key});

  @override
  Widget build(BuildContext context) => const ReceptionistLiveRecordsView(
    definition: AdminRecordDefinition(
      title: 'Insurance Verification',
      description: 'Live documents submitted with insurance claims.',
      table: 'claim_documents',
      orderBy: 'created_at',
      columns: {
        'claim_id': 'Claim UUID',
        'document_name': 'Document',
        'storage_path': 'Storage Path',
        'verification_status': 'Status',
        'verified_at': 'Verified At',
      },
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
  );
}
