import 'package:flutter/material.dart';

import '../core/repositories/schema_repository.dart';
import 'catalog.dart';
import 'record_widgets.dart';

String localTime(String value) {
  if (value.isEmpty) return 'No time set';
  final time = DateTime.tryParse(value)?.toUtc().add(const Duration(hours: 5));
  if (time == null) return value;
  return '${time.toIso8601String().substring(0, 10)} ${time.toIso8601String().substring(11, 16)}';
}

String pkr(String value) =>
    'PKR ${num.tryParse(value)?.toStringAsFixed(2) ?? value}';

String careValue(String field, String value) {
  if (value.isEmpty) return '';
  if (field.endsWith('_at') ||
      field == 'previous_time' ||
      field == 'verified_time') {
    return localTime(value);
  }
  return switch (field) {
    'amount' ||
    'allocated' ||
    'advance' ||
    'paid' ||
    'due' ||
    'total' ||
    'price' ||
    'credited' ||
    'refunded' ||
    'reversed' ||
    'net_received' ||
    'gross_applied' ||
    'unit_price' ||
    'daily_rate' ||
    'tax' ||
    'discount' ||
    'line_total' ||
    'original_applied' => pkr(value),
    _ => staffValue(field, value),
  };
}

/// Compact review panel for actions whose consequences depend on the selected row.
class CareSummary extends StatelessWidget {
  const CareSummary(this.command, this.row, {super.key, this.bed});
  final String command;
  final HmsRecord row;
  final HmsRecord? bed;
  @override
  Widget build(BuildContext context) {
    final expected = row.text('expected_ward_type');
    final actual = bed?.text('category') ?? '';
    final fields = switch (command) {
      'acknowledge_notification' || 'read_notification' => [
        'type',
        'test_name',
        'version_number',
        'task_status',
        'message',
        'created_at',
      ],
      'collect_specimen' => [
        'test_name',
        'priority',
        'previous_barcode',
        'rejection_reason',
      ],
      'accept_result_work' ||
      'complete_result_work' ||
      'link_repeat_order' ||
      'close_repeat_request' ||
      'assign_result_work' => [
        'test_name',
        'version_number',
        'action',
        'owner_name',
        'due_at',
        'reviewer_name',
      ],
      'check_in' ||
      'reschedule_appointment' ||
      'cancel_appointment' ||
      'missed_appointment' => [
        'booked_doctor',
        'service_name',
        'scheduled_at',
        'end_at',
        'arrival',
      ],
      'book_follow_up' ||
      'resolve_follow_up' => ['requesting_doctor', 'requested_for'],
      'allocate_bed' || 'transfer_bed' || 'occupy_bed' || 'assign_nurse' => [
        'department_name',
        'expected_ward_type',
        'admission_urgency',
        'admission_reason',
        'ward_name',
        'bed_number',
        'bed_status',
      ],
      'complete_procedure' => [
        'service_name',
        'instructions',
        'priority',
        'created_at',
      ],
      'complete_task' => ['instructions', 'priority', 'scheduled_at', 'timing'],
      'reconcile_dose' => [
        'medication_name',
        'prescribed_dose',
        'route',
        'scheduled_at',
        'status',
        'dose',
        'administered_at',
        'reason',
        'correction_reason',
      ],
      'reply_consult' ||
      'accept_consult' ||
      'decline_consult' ||
      'reassign_consult' ||
      'close_consult' => [
        'requesting_doctor',
        'consultant',
        'content',
        'reply',
        'reason',
        'due_at',
      ],
      'reassign' ||
      'recall' ||
      'close_no_show' ||
      'cancel_encounter' ||
      'no_show' => [
        'department_name',
        'doctor_name',
        'priority',
        'queue_status',
        'queue_date',
      ],
      'stop_order' ||
      'cancel_order' ||
      'amend_order' => ['order_type', 'created_at', 'priority', 'scheduled_at'],
      'sign_order' || 'configure_schedule' => [
        'medication_name',
        'dose',
        'route',
        'frequency',
        'instructions',
        'created_at',
      ],
      _ => const <String>[],
    };
    final lines = <String>[
      for (final field in fields)
        if (row.text(field).isNotEmpty)
          "${command == 'reconcile_dose' ? doseFieldLabel(field) : careFieldLabel(field)}   ${careValue(field, row.text(field))}",
      if (actual.isNotEmpty)
        "Selected bed   ${bed!.label} · ${humanLabel(actual)}",
      if (bed?.values['needs_ward_lead'] == true)
        'No head nurse assigned. Contact ward staffing before placement.',
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xffedf7f5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(line),
            ),
          if (fields.any(
            (key) => key.endsWith('_at') && row.text(key).isNotEmpty,
          ))
            Text(
              'Times shown in Karachi',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (expected.isNotEmpty &&
              actual.isNotEmpty &&
              expected.toLowerCase() != actual.toLowerCase())
            const Text(
              'Category differs from the request. Confirm the placement exception below.',
              style: TextStyle(
                color: Color(0xff872e17),
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }
}

String doseFieldLabel(String key) => switch (key) {
  'status' => 'Original outcome',
  'dose' => 'Original dose',
  'administered_at' => 'Original time given',
  'reason' => 'Original reason',
  'effective_outcome' => 'Current outcome',
  _ => careFieldLabel(key),
};

String careFieldLabel(String key) => switch (key) {
  'visit_label' => 'Visit',
  'admission_label' => 'Visit or admission',
  'charge_state' => 'Settlement',
  'kind' => 'Request type',
  'report_title' => 'Report',
  'released_at' => 'Released (Karachi)',
  'uploaded_at' => 'Uploaded (Karachi)',
  'uploader_name' => 'Uploaded by',
  'requester_name' => 'Requested by',
  'approver_name' => 'Decided by',
  'split_number' => 'Separate invoice',
  'task_status' => 'Current state',
  'version_number' => 'Version',
  'due_at' => 'Due',
  'previous_barcode' => 'Rejected barcode',
  'reviewer_name' => 'Reviewed by',
  'owner_name' => 'Assigned to',
  'mr_number' => 'MR number',
  'medication_name' => 'Medication',
  'entered_in_error_at' => 'Corrected',
  'reviewed_at' => 'Reviewed',
  'created_at' => 'Created',
  'approved_at' => 'Approved',
  'starts_at' => 'First dose',
  'ends_at' => 'Last dose',
  'interval_minutes' => 'Interval (min)',
  'booked_doctor' => 'Booked doctor',
  'treating_doctor' => 'Treating doctor',
  'requesting_doctor' => 'Requested by',
  'correction_reason' => 'Correction reason',
  'review_reason' => 'Review reason',
  'verified_dose' => 'Verified dose',
  'verified_time' => 'Verified time given',
  'admission_reason' => 'Admission reason',
  'prescribed_dose' => 'Prescribed dose',
  'waiting_minutes' => 'Waiting (min)',
  'timing' => 'Due status',
  'queue_status' => 'Queue',
  'bed_condition' => 'Bed service',
  'bed_status' => 'Bed status',
  'requested_for' => 'Return date',
  'expected_ward_type' => 'Requested category',
  'admission_urgency' => 'Urgency',
  'previous_time' => 'Previous time',
  'scheduled_at' => 'Scheduled',
  'end_at' => 'Ends',
  'status' => 'Status',
  'effective_outcome' => 'Verified outcome',
  'department_name' => 'Department',
  'doctor_name' => 'Doctor',
  'bed_number' => 'Bed',
  'room_number' => 'Room',
  'ward_name' => 'Ward',
  'service_name' => 'Service',
  'arrival' => 'Arrival',
  'token_number' => 'Token',
  _ => humanLabel(key),
};

String? careConfirmation(String command) => switch (command) {
  'verify_result' =>
    'Verification locks the values and flags. Release is a separate step.',
  'release_result' => 'Release this verified version to the care team. Changes will require an amendment.',
  'sign_note' =>
    'Signing locks this note. Later corrections must be recorded separately.',
  'approve_test_config' =>
    'Approve these components and ranges for use in test reports.',
  'correct_allergy' => 'Mark this allergy entry as incorrect. The original entry stays in the history.',
  'reset-password' => 'Replace the current password with a one-time password for this staff member.',
  'delete-staff' =>
    'Delete this unused staff account and remove its sign-in access.',
  'void_invoice' =>
    'Void this issued invoice. It will remain in the billing history.',
  'remove_invoice_line' =>
    'Remove this charge from the draft and recalculate the invoice total.',
  'accept_handover' => 'Accept responsibility for this patient. You will replace the outgoing nurse on this visit.',
  'issue_invoice' => 'Issue the reviewed charges and apply available patient advances. Issued lines cannot be edited.',
  'mark_all_notifications_read' => 'Mark all your notices as read. Critical alerts still need acknowledgment. Assigned work stays open.',
  'acknowledge_notification' => 'Confirm that you received this critical alert. Clinical review is a separate action.',
  'accept_result_work' =>
    'Take responsibility for this request and its due time.',
  'close_repeat_request' => 'Close the request without a repeat order. Record the reason for this decision.',
  'accept_nursing_work' => 'Take responsibility for this outpatient’s signed nursing work. Your name will be recorded on the visit.',
  'complete_procedure' => 'Confirm the procedure was performed for this patient. Billing will receive one charge.',
  'sign_order' => 'Signing releases these items to the responsible team. Check the patient and planned times.',
  'complete_visit' => 'This closes the consultation. A follow-up will stay on the booking list until resolved.',
  'approve_admission' => 'This closes the consultation and sends the admission to reception for bed allocation.',
  'discharge' => 'This ends the inpatient stay. The bed remains assigned until staff release it.',
  'complete_task' =>
    'Record that this task was performed now. Check the planned time first.',
  'stop_order' => 'This stops remaining work on this order. The completed history is retained.',
  'cancel_order' =>
    'This cancels the unsigned draft. Any original signed order stays active.',
  'reconcile_dose' => 'Document only what already happened. Do not give another dose from this screen.',
  'correct_medication_outcome' => 'The original record stays in history. The assigned doctor will receive a review.',
  'correct_vitals' => 'This keeps the correction in history and checks the remaining triage assessments.',
  'reply_consult' => 'Your signed reply will be sent to the requesting doctor.',
  'close_consult' =>
    'This ends the request. Record the reason for closure or withdrawal.',
  'close_no_show' => 'Close the ticket without recording a consultation. The missed arrival stays in history.',
  'no_show' => 'The ticket leaves the active queue. It can be recalled today or closed with a reason.',
  'cancel_appointment' =>
    'Cancel this slot and return any linked follow-up to reception.',
  'cancel_encounter' => 'Remove this visit from the working queue and cancel any linked appointment.',
  'release_bed' => 'Release this bed for the next admission.',
  _ => null,
};

/// Horizontal scrolling keeps filters reachable on a narrow phone.
Map<String, Map<String, dynamic>> careFilters(String table, String role) {
  if (table == 'approval_board') {
    return const {
      'All': {},
      'Pending': {'status': 'pending'},
      'Approved': {'status': 'approved'},
      'Rejected': {'status': 'rejected'},
    };
  }
  if (table == 'invoice_dues') {
    return const {
      'All': {},
      'Drafts': {'status': 'draft'},
      'Issued': {'status': 'issued'},
      'Abandoned': {'status': 'abandoned'},
      'Void': {'status': 'void'},
    };
  }
  if (table == 'bed_reconciliation') {
    return const {
      'All': {},
      'Ready to bill': {'charge_state': 'Ready to bill'},
      'Provisional': {'provisional': true},
      'Awaiting issue': {'charge_state': 'Awaiting issue'},
    };
  }
  const all = <String, dynamic>{};
  return switch (table) {
    'notification_board' => const {
      'All notices': all,
      'Critical pending': {'critical_pending': true},
      'Unread': {'unread': true},
      'Open work': {'task_state': 'open'},
      'Resolved': {'task_state': 'resolved'},
    },
    'pending_orders' => const {
      'Pending': all,
      'Recollection required': {'recollection_required': true},
    },
    'result_inbox' => const {
      'Pending': {'review_tab': 'pending'},
      'Reviewed': {'review_tab': 'reviewed'},
      'Superseded': {'review_tab': 'superseded'},
    },
    'result_worklist' => const {
      'Outstanding': {'outstanding': true},
      'Assigned to me': {'my_work': true},
      'Overdue': {'overdue': true},
      'History': {'outstanding': false},
    },
    'encounter_board' when role == 'doctor' => const {
      'All visits': all,
      'Waiting list': {'status': 'open', 'queue_status': 'waiting'},
      'Called': {'status': 'open', 'queue_status': 'called'},
      'Admitted': {'status': 'admitted'},
      'Completed': {'status': 'completed'},
    },
    'encounter_board' when role == 'receptionist' => const {
      'Active': {'queue_rank': 0, 'status': 'open'},
      'Unassigned emergencies': {'unassigned_emergency': true},
      'No-shows': {'queue_rank': 1},
      'All visits': all,
    },
    'encounter_board' when role == 'nurse' => const {
      'All patients': all,
      'Needs outpatient nurse': {'outpatient_work_pending': true},
      'Unassigned emergencies': {'unassigned_emergency': true},
      'Review triage': {'triage_review': true},
    },
    'encounter_board' when role == 'headNurse' => const {
      'Ward': all,
      'Needs nurse': {'needs_nurse': true},
      'Reserved': {'bed_status': 'reserved'},
      'Occupied': {'bed_status': 'occupied'},
    },
    'appointment_board' => const {
      'All bookings': all,
      'Today': {'arrival_rank': 0},
      'Needs review': {'needs_review': true},
    },
    'bed_board' => const {
      'All beds': all,
      'Available': {'can_allocate': true},
      'Reserved': {'occupancy': 'reserved'},
      'Occupied': {'occupancy': 'occupied'},
    },
    'bed_history' => const {
      'All stays': all,
      'Reserved': {'status': 'reserved'},
      'Occupied': {'status': 'occupied'},
      'Needs nurse': {'needs_nurse': true},
    },
    'consult_board' => const {
      'Requests': all,
      'My next action': {'work_rank': 0},
      'Overdue': {'overdue': true},
    },
    'dose_review_board' => const {
      'Needs review': {'pending_review': true},
      'Verified': {'pending_review': false},
    },
    'follow_up_board' => const {
      'Outstanding': {'outstanding': true},
      'Deferred': {'status': 'deferred'},
      'History': {'outstanding': false},
    },
    'order_directory' => const {
      'All orders': all,
      'Drafts': {'status': 'draft'},
      'Active': {'active_order': true},
    },
    _ => const {},
  };
}

class CareFlags extends StatelessWidget {
  const CareFlags(this.row, {super.key, this.extra = const []});
  final HmsRecord row;
  final List<String> extra;
  @override
  Widget build(BuildContext context) {
    final flags = <String>{
      if (row.values['critical_pending'] == true) 'critical',
      if (row.values['unread'] == true) 'Unread',
      if (row.text('task_state') == 'resolved') 'Resolved',
      if (row.values['recollection_required'] == true) 'Recollection required',
      if (row.values['work_pending'] == true) 'Follow-up pending',
      if (row.values['unassigned_emergency'] == true) 'Unassigned emergency',
      if (extra.isEmpty && row.values['triage_review'] == true) 'Review triage',
      if (extra.isEmpty && row.values['allergy_pending'] == true)
        'Reported allergy, details pending',
      if (extra.isEmpty && row.values['allergy_review'] == true)
        'Unknown, review needed',
      if (row.values['needs_ward_lead'] == true) 'No head nurse assigned',
      if (row.values['needs_nurse'] == true) 'Needs nurse',
      if (row.values['outpatient_work_pending'] == true)
        'Needs outpatient nurse',
      if (row.values['overdue'] == true) 'overdue',
      ...extra.where(
        (v) =>
            v.isNotEmpty &&
            !(v == 'emergency' && row.values['unassigned_emergency'] == true),
      ),
    };
    return Wrap(
      spacing: 6,
      runSpacing: 5,
      children: [for (final flag in flags) StatusChip(flag)],
    );
  }
}
