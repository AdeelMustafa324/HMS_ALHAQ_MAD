// Live room and bed availability backed by public.rooms and public.beds.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'live_records_view.dart';

class BedAllocationView extends StatelessWidget {
  const BedAllocationView({super.key});

  @override
  Widget build(BuildContext context) => const ReceptionistLiveRecordsView(
    definition: AdminRecordDefinition(
      title: 'Bed Allocation',
      description: 'Live beds and their current availability.',
      table: 'beds',
      orderBy: 'bed_number',
      columns: {
        'bed_number': 'Bed',
        'room_id': 'Room',
        'status': 'Status',
        'isolation': 'Isolation',
      },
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
  );
}
