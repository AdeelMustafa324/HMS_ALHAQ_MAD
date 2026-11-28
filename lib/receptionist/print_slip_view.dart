// Live print history backed by public.print_logs.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'live_records_view.dart';

class PrintSlipView extends StatelessWidget {
  const PrintSlipView({super.key});

  @override
  Widget build(BuildContext context) => const ReceptionistLiveRecordsView(
    definition: AdminRecordDefinition(
      title: 'Print Log',
      description: 'Recorded print events for patient documents.',
      table: 'print_logs',
      orderBy: 'printed_at',
      columns: {
        'document_type': 'Document',
        'patient_id': 'Patient',
        'printed_at': 'Time',
      },
    ),
  );
}
