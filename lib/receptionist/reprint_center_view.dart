// Live generated-document catalog backed by public.generated_documents.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'live_records_view.dart';

class ReprintCenterView extends StatelessWidget {
  const ReprintCenterView({super.key});

  @override
  Widget build(BuildContext context) => const ReceptionistLiveRecordsView(
    definition: AdminRecordDefinition(
      title: 'Reprint Center',
      description: 'Saved patient documents available for reprint.',
      table: 'generated_documents',
      orderBy: 'generated_at',
      columns: {
        'document_type': 'Document Type',
        'title': 'Title',
        'patient_id': 'Patient',
        'generated_at': 'Generated',
      },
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
  );
}
