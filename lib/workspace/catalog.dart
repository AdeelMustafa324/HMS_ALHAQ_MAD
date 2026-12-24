import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/auth/staff_profile.dart';

class FormFieldSpec {
  const FormFieldSpec(
    this.key,
    this.label, {
    this.required = true,
    this.kind = 'text',
    this.options = const [],
    this.source,
    this.hint,
  });
  final String key, label, kind;
  final bool required;
  final List<String> options;
  final String? source, hint;
}

class WorkAction {
  const WorkAction(
    this.label,
    this.command, {
    this.fields = const [],
    this.row = false,
    this.confirm = false,
    this.edge = false,
    this.schema,
    this.states = const [],
  });
  final String label, command;
  final List<FormFieldSpec> fields;
  final bool row, confirm, edge;
  final String? schema;
  final List<String> states;
}

class WorkPage {
  const WorkPage(
    this.title,
    this.schema,
    this.table,
    this.icon, {
    this.description = '',
    this.columns = const ['full_name', 'status'],
    this.actions = const [],
  });
  final String title, schema, table, description;
  final IconData icon;
  final List<String> columns;
  final List<WorkAction> actions;
}

const patientField = FormFieldSpec(
  'patient_id',
  'Patient',
  source: 'patient.patients',
);
const encounterField = FormFieldSpec(
  'encounter_id',
  'Visit',
  source: 'patient.encounter_board',
);
const doctorField = FormFieldSpec(
  'doctor_id',
  'Doctor',
  source: 'security.doctor_directory',
);
const departmentField = FormFieldSpec(
  'department_id',
  'Department',
  source: 'hospital.departments',
);
const scheduleFields = [
  FormFieldSpec('starts_at', 'First dose time (Karachi)', kind: 'datetime'),
  FormFieldSpec(
    'ends_at',
    'Last dose time (Karachi)',
    kind: 'datetime',
    hint: 'YYYY-MM-DD HH:MM · Use the first dose time for a single dose.',
  ),
  FormFieldSpec(
    'interval_minutes',
    'Minutes between doses',
    kind: 'integer',
    hint: 'Enter the prescribed interval. No frequency is assumed.',
  ),
];
const editItemFields = [
  FormFieldSpec(
    'service_id',
    'Service / lab test',
    source: 'hospital.services',
    required: false,
  ),
  FormFieldSpec(
    'medication_name',
    'Medication name and strength',
    required: false,
  ),
  FormFieldSpec('dose', 'Dose', required: false),
  FormFieldSpec('route', 'Route', required: false),
  FormFieldSpec('frequency', 'Prescribed frequency', required: false),
  FormFieldSpec('duration', 'Duration', required: false),
  FormFieldSpec(
    'instructions',
    'Instructions',
    kind: 'multiline',
    required: false,
  ),
  FormFieldSpec('quantity', 'Quantity', kind: 'number', required: false),
  FormFieldSpec(
    'scheduled_at',
    'Scheduled time (Karachi)',
    kind: 'datetime',
    required: false,
  ),
];
const rosterPage = WorkPage(
  'Ward Nurses',
  'hospital',
  'nurse_roster',
  Icons.badge_outlined,
  description:
      'Add ward members before assigning patients or accepting a handover.',
  columns: ['full_name', 'ward_name', 'status', 'updated_at'],
  actions: [
    WorkAction(
      'Set ward membership',
      'set_nurse_ward',
      fields: [
        FormFieldSpec('ward_id', 'Ward', source: 'hospital.wards'),
        FormFieldSpec('nurse_id', 'Nurse', source: 'security.nurse_directory'),
        statusField,
      ],
    ),
    WorkAction(
      'Update membership',
      'set_nurse_ward',
      row: true,
      fields: [
        FormFieldSpec('ward_id', 'Ward', source: 'hospital.wards'),
        FormFieldSpec('nurse_id', 'Nurse', source: 'security.nurse_directory'),
        statusField,
      ],
    ),
  ],
);
const wardSummaryPage = WorkPage(
  'Ward Summary',
  'hospital',
  'ward_summary',
  Icons.space_dashboard_outlined,
  columns: ['name', 'beds', 'occupied', 'reserved', 'available', 'unassigned'],
);
const serviceField = FormFieldSpec(
  'service_id',
  'Service',
  source: 'hospital.services',
);
const reasonField = FormFieldSpec('reason', 'Reason', kind: 'multiline');
const statusField = FormFieldSpec(
  'status',
  'Status',
  options: ['active', 'inactive'],
);
const diagnosisField = FormFieldSpec(
  'diagnosis_data',
  'Diagnoses',
  kind: 'diagnoses',
  required: false,
  hint: 'One per line, starting with primary: or secondary:',
);
List<FormFieldSpec> noteFields(bool nursing) => [
  encounterField,
  FormFieldSpec(
    'note_type',
    'Note type',
    options: nursing
        ? const ['nursing', 'progress', 'handover']
        : const [
            'consultation',
            'progress',
            'consult_request',
            'discharge_summary',
          ],
  ),
  const FormFieldSpec('content', 'Clinical note', kind: 'multiline'),
  if (!nursing) diagnosisField,
  const FormFieldSpec(
    'recipient_id',
    'Recipient',
    source: 'security.staff_directory',
    required: false,
  ),
];
const patientFields = [
  FormFieldSpec(
    'blood_group',
    'Blood group',
    required: false,
    options: ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-', 'unknown'],
  ),
  FormFieldSpec('full_name', 'Full name'),
  FormFieldSpec(
    'gender',
    'Gender',
    required: false,
    options: ['male', 'female', 'other'],
  ),
  FormFieldSpec(
    'date_of_birth',
    'Date of birth',
    kind: 'date',
    required: false,
  ),
  FormFieldSpec(
    'cnic',
    'CNIC',
    kind: 'cnic',
    required: false,
    hint: '13 digits; optional',
  ),
  FormFieldSpec(
    'phone',
    'Mobile number',
    kind: 'phone',
    required: false,
    hint: '03XXXXXXXXX or +923XXXXXXXXX',
  ),
  FormFieldSpec('address', 'Address', required: false, kind: 'multiline'),
  FormFieldSpec(
    'emergency_contact_name',
    'Emergency contact name',
    required: false,
  ),
  FormFieldSpec(
    'emergency_contact_phone',
    'Emergency contact phone',
    kind: 'phone',
    required: false,
  ),
  FormFieldSpec(
    'allergy_status',
    'Allergy status',
    options: ['unknown', 'none_known', 'known'],
  ),
];
const placementField = FormFieldSpec(
  'placement_reason',
  'Reason for a different bed',
  required: false,
  hint: 'Required only if the placement differs from the request.',
);
const documentationField = FormFieldSpec(
  'documentation_reason',
  'Documentation exception',
  required: false,
  hint: 'Only when a signed visit note cannot be provided. This reason is recorded in history.',
);
const replyDueField = FormFieldSpec(
  'due_at',
  'Reply requested by (Karachi)',
  kind: 'datetime',
  required: false,
);
const bookingTimes = [
  FormFieldSpec('scheduled_at', 'Start time (Karachi)', kind: 'datetime'),
  FormFieldSpec('end_at', 'End time (Karachi)', kind: 'datetime'),
];
WorkPage followUpPage({required bool reception}) => WorkPage(
  'Follow-up requests',
  'patient',
  'follow_up_board',
  Icons.event_repeat_outlined,
  description:
      'Book the requested return or record what was agreed with the patient.',
  columns: const [
    'full_name',
    'mr_number',
    'requested_for',
    'requesting_doctor',
    'status',
    'reason',
  ],
  actions: [
    WorkAction(
      'Book return visit',
      'book_follow_up',
      row: true,
      states: const ['pending', 'deferred'],
      fields: [if (reception) doctorField, serviceField, ...bookingTimes],
    ),
    const WorkAction(
      'Record follow-up outcome',
      'resolve_follow_up',
      row: true,
      states: ['pending', 'deferred'],
      fields: [
        FormFieldSpec(
          'status',
          'Outcome',
          options: ['deferred', 'declined', 'external'],
        ),
        FormFieldSpec('requested_for', 'Next contact date', kind: 'date'),
        reasonField,
      ],
    ),
  ],
);
const consultsPage = WorkPage(
  'Consult requests',
  'clinical',
  'consult_board',
  Icons.forum_outlined,
  description: 'Accept a request, sign a linked reply, then return it to the referring doctor for closure.',
  columns: [
    'full_name',
    'mr_number',
    'status',
    'requesting_doctor',
    'consultant',
    'due_at',
    'content',
    'reply',
    'reason',
  ],
  actions: [
    WorkAction(
      'Accept request',
      'accept_consult',
      row: true,
      states: ['requested'],
    ),
    WorkAction(
      'Decline request',
      'decline_consult',
      row: true,
      states: ['requested', 'accepted'],
      fields: [reasonField],
    ),
    WorkAction(
      'Sign reply',
      'reply_consult',
      row: true,
      confirm: true,
      states: ['accepted'],
      fields: [
        FormFieldSpec('content', 'Consultation reply', kind: 'multiline'),
      ],
    ),
    WorkAction(
      'Reassign request',
      'reassign_consult',
      row: true,
      states: ['declined', 'requested', 'accepted'],
      fields: [
        FormFieldSpec(
          'recipient_id',
          'Receiving doctor',
          source: 'security.doctor_directory',
        ),
        replyDueField,
        reasonField,
      ],
    ),
    WorkAction(
      'Close request',
      'close_consult',
      row: true,
      confirm: true,
      states: ['requested', 'accepted', 'declined', 'replied'],
      fields: [reasonField],
    ),
  ],
);
const doseReviewsPage = WorkPage(
  'Medication reviews',
  'clinical',
  'dose_review_board',
  Icons.fact_check_outlined,
  description: 'Correct the record of a past dose. This list never instructs staff to give a dose.',
  columns: [
    'full_name',
    'mr_number',
    'medication_name',
    'scheduled_at',
    'effective_outcome',
    'correction_reason',
    'verified_dose',
    'verified_time',
    'review_reason',
  ],
  actions: [
    WorkAction(
      'Verify past outcome',
      'reconcile_dose',
      row: true,
      confirm: true,
      fields: [
        FormFieldSpec(
          'outcome',
          'Verified outcome',
          options: ['given', 'held', 'refused', 'missed'],
        ),
        FormFieldSpec('dose', 'Actual dose recorded'),
        FormFieldSpec(
          'administered_at',
          'Actual time given (Karachi)',
          kind: 'datetime',
        ),
        reasonField,
      ],
    ),
  ],
);

const patientPage = WorkPage(
  'Patients',
  'patient',
  'patients',
  Icons.people_outline,
  description: 'Find a patient by name, MR number or CNIC. Register once and keep one medical record.',
  columns: ['mr_number', 'full_name', 'phone', 'allergy_status'],
  actions: [
    WorkAction('Register patient', 'register_patient', fields: patientFields),
    WorkAction(
      'Update details',
      'update_patient',
      row: true,
      fields: patientFields,
    ),
  ],
);
const visitPage = WorkPage(
  'Visits and Queue',
  'patient',
  'encounter_board',
  Icons.format_list_numbered,
  description: 'Queue dates and times use Asia/Karachi. Emergency priority takes precedence over tokens.',
  columns: [
    'full_name',
    'mr_number',
    'type',
    'token_number',
    'priority',
    'doctor_name',
    'department_name',
    'waiting_minutes',
    'queue_status',
    'status',
  ],
  actions: [
    WorkAction(
      'Start visit',
      'create_encounter',
      fields: [
        patientField,
        departmentField,
        FormFieldSpec(
          'doctor_id',
          'Doctor',
          source: 'security.doctor_directory',
          required: false,
        ),
        FormFieldSpec('type', 'Visit type', options: ['opd', 'emergency']),
        FormFieldSpec(
          'priority',
          'Priority',
          options: ['routine', 'urgent', 'emergency'],
        ),
      ],
    ),
    WorkAction('Print token slip', 'print_token', row: true),
    WorkAction('Call patient', 'call', row: true, states: ['waiting']),
    WorkAction(
      'Mark no show',
      'no_show',
      row: true,
      confirm: true,
      states: ['waiting', 'called'],
    ),
    WorkAction(
      'Recall',
      'recall',
      row: true,
      fields: [reasonField],
      states: ['no_show'],
    ),
    WorkAction(
      'Redirect',
      'reassign',
      row: true,
      states: ['waiting', 'called'],
      fields: [doctorField, reasonField],
    ),
    WorkAction(
      'Close no-show',
      'close_no_show',
      row: true,
      confirm: true,
      states: ['no_show'],
      fields: [reasonField],
    ),
    WorkAction(
      'Cancel visit',
      'cancel_encounter',
      row: true,
      confirm: true,
      fields: [reasonField],
      states: ['waiting', 'called'],
    ),
  ],
);
const appointmentsPage = WorkPage(
  'Appointments',
  'patient',
  'appointment_board',
  Icons.event_outlined,
  description: 'Choose a start and end time. Overlapping bookings are rejected by the server.',
  columns: [
    'full_name',
    'mr_number',
    'arrival',
    'booked_doctor',
    'treating_doctor',
    'service_name',
    'scheduled_at',
    'end_at',
    'status',
  ],
  actions: [
    WorkAction(
      'Book appointment',
      'book_appointment',
      fields: [
        patientField,
        doctorField,
        serviceField,
        FormFieldSpec('scheduled_at', 'Start time (Karachi)', kind: 'datetime'),
        FormFieldSpec('end_at', 'End time (Karachi)', kind: 'datetime'),
        FormFieldSpec('reason', 'Reason', required: false),
      ],
    ),
    WorkAction('Check in', 'check_in', row: true, states: ['scheduled']),
    WorkAction(
      'Reschedule or reassign',
      'reschedule_appointment',
      row: true,
      states: ['scheduled'],
      fields: [doctorField, serviceField, ...bookingTimes, reasonField],
    ),
    WorkAction(
      'Record missed visit',
      'missed_appointment',
      row: true,
      states: ['scheduled'],
      fields: [reasonField],
    ),
    WorkAction(
      'Cancel',
      'cancel_appointment',
      row: true,
      confirm: true,
      states: ['scheduled'],
    ),
  ],
);
const awaitingBedPage = WorkPage(
  'Awaiting a bed',
  'patient',
  'awaiting_bed',
  Icons.pending_actions_outlined,
  description: 'Approved admissions in urgency order. Select an admission to see available beds in its department.',
  columns: [
    'full_name',
    'mr_number',
    'admission_urgency',
    'expected_ward_type',
    'department_name',
    'doctor_name',
    'approved_at',
  ],
);
const bedPage = WorkPage(
  'Bed Board',
  'patient',
  'bed_board',
  Icons.bed_outlined,
  description: 'Occupancy comes from active allocations. A maintenance bed cannot receive a patient.',
  columns: [
    'ward_name',
    'room_number',
    'bed_number',
    'bed_condition',
    'occupancy',
    'category',
    'full_name',
  ],
);
const allocationsPage = WorkPage(
  'Admissions and Beds',
  'patient',
  'bed_history',
  Icons.hotel_outlined,
  columns: [
    'full_name',
    'mr_number',
    'encounter_status',
    'admission_urgency',
    'expected_ward_type',
    'ward_name',
    'room_number',
    'bed_number',
    'status',
    'start_at',
  ],
  actions: [
    WorkAction(
      'Allocate bed',
      'allocate_bed',
      fields: [
        FormFieldSpec(
          'encounter_id',
          'Admission awaiting a bed',
          source: 'patient.awaiting_bed',
        ),
        FormFieldSpec('bed_id', 'Available bed', source: 'patient.bed_choices'),
        placementField,
      ],
    ),
    WorkAction('Mark occupied', 'occupy_bed', row: true, states: ['reserved']),
    WorkAction(
      'Transfer',
      'transfer_bed',
      row: true,
      fields: [
        FormFieldSpec(
          'bed_id',
          'Destination bed',
          source: 'patient.bed_choices',
        ),
        reasonField,
        placementField,
      ],
      states: ['reserved', 'occupied'],
    ),
    WorkAction(
      'Release bed',
      'release_bed',
      row: true,
      confirm: true,
      states: ['reserved', 'occupied'],
    ),
  ],
);
const paymentsPage = WorkPage(
  'Collect Payment',
  'finance',
  'receipt_board',
  Icons.payments_outlined,
  description: 'Record cash received. Unallocated money remains a patient advance. Care never waits for payment.',
  columns: [
    'receipt_number',
    'full_name',
    'mr_number',
    'amount',
    'allocated',
    'advance',
    'refunded',
    'reversed',
    'net_received',
    'paid_at',
  ],
  actions: [
    WorkAction(
      'Record cash payment',
      'record_payment',
      fields: [
        patientField,
        FormFieldSpec('amount', 'Amount (PKR)', kind: 'money'),
        FormFieldSpec('reference', 'Reference', required: false),
      ],
    ),
    WorkAction(
      'Allocate advance',
      'allocate_payment',
      row: true,
      fields: [
        FormFieldSpec(
          'invoice_id',
          'Invoice',
          source: 'finance.outstanding_dues',
        ),
        FormFieldSpec('amount', 'Allocation (PKR)', kind: 'money'),
      ],
    ),
    WorkAction('Print receipt', 'print', row: true),
  ],
);
WorkPage notesPage(bool nursing) => WorkPage(
  'Notes and Handover',
  'clinical',
  'note_board',
  Icons.description_outlined,
  description:
      'Save a draft, review it, then sign. Signed notes can only be amended.',
  columns: [
    'full_name',
    'mr_number',
    'visit_label',
    'note_type',
    'content',
    'signed_at',
  ],
  actions: [
    WorkAction('Write note', 'save_note', fields: noteFields(nursing)),
    WorkAction(
      'Edit draft',
      'save_note',
      row: true,
      fields: noteFields(nursing),
    ),
    const WorkAction(
      'Sign note',
      'sign_note',
      row: true,
      confirm: true,
      fields: [replyDueField],
    ),
    WorkAction(
      'Amend note',
      'amend_note',
      row: true,
      fields: [
        const FormFieldSpec('content', 'Corrected note', kind: 'multiline'),
        if (!nursing) diagnosisField,
        reasonField,
      ],
    ),
    if (nursing)
      const WorkAction(
        'Accept handover',
        'accept_handover',
        row: true,
        confirm: true,
      ),
  ],
);
const allergiesPage = WorkPage(
  'Allergies',
  'patient',
  'patient_allergies',
  Icons.warning_amber_outlined,
  description: 'Record confirmed allergies and reactions. Unknown allergy status remains visible until reviewed.',
  columns: ['patient_id', 'allergen', 'reaction', 'severity', 'status'],
  actions: [
    WorkAction(
      'Mark allergy entered in error',
      'correct_allergy',
      schema: 'clinical',
      row: true,
      confirm: true,
      fields: [reasonField],
    ),
    WorkAction(
      'Record allergy',
      'record_allergy',
      schema: 'clinical',
      fields: [
        encounterField,
        FormFieldSpec('allergen', 'Allergen'),
        FormFieldSpec(
          'reaction',
          'Reaction',
          required: false,
          kind: 'multiline',
        ),
        FormFieldSpec('severity', 'Severity as assessed', required: false),
      ],
    ),
    WorkAction(
      'Review allergy status',
      'set_allergy_status',
      schema: 'clinical',
      fields: [
        encounterField,
        FormFieldSpec(
          'allergy_status',
          'Allergy status',
          options: ['unknown', 'none_known'],
        ),
      ],
    ),
  ],
);
const nursingTasksPage = WorkPage(
  'Nursing Tasks',
  'clinical',
  'nursing_tasks',
  Icons.checklist,
  description: 'Complete signed tasks for your assigned patients.',
  columns: [
    'full_name',
    'mr_number',
    'priority',
    'timing',
    'instructions',
    'scheduled_at',
    'status',
  ],
  actions: [
    WorkAction(
      'Complete task',
      'complete_task',
      row: true,
      confirm: true,
      fields: [
        FormFieldSpec('reason', 'Reason for early completion', required: false),
      ],
    ),
  ],
);
const vitalsPage = WorkPage(
  'Vitals and Triage',
  'clinical',
  'observation_board',
  Icons.monitor_heart_outlined,
  description: 'Record measured observations. No clinical ranges or thresholds are assumed.',
  columns: [
    'full_name',
    'mr_number',
    'visit_label',
    'recorded_at',
    'entered_in_error_at',
    'weight_kg',
    'bp_systolic',
    'bp_diastolic',
    'pulse',
    'spo2',
    'triage_priority',
  ],
  actions: [
    WorkAction(
      'Mark observations entered in error',
      'correct_vitals',
      row: true,
      confirm: true,
      fields: [reasonField],
    ),
    WorkAction(
      'Record observations',
      'record_vitals',
      fields: [
        encounterField,
        FormFieldSpec(
          'bp_systolic',
          'Systolic blood pressure',
          kind: 'integer',
          required: false,
        ),
        FormFieldSpec(
          'bp_diastolic',
          'Diastolic blood pressure',
          kind: 'integer',
          required: false,
        ),
        FormFieldSpec(
          'temperature',
          'Temperature',
          kind: 'number',
          required: false,
        ),
        FormFieldSpec(
          'weight_kg',
          'Weight (kg)',
          kind: 'number',
          required: false,
        ),
        FormFieldSpec('pulse', 'Pulse', kind: 'integer', required: false),
        FormFieldSpec('spo2', 'SpO2', kind: 'number', required: false),
        FormFieldSpec(
          'respiratory_rate',
          'Respiratory rate',
          kind: 'integer',
          required: false,
        ),
        FormFieldSpec(
          'pain_score',
          'Pain score (0 to 10)',
          kind: 'integer',
          required: false,
        ),
        FormFieldSpec('consciousness', 'Consciousness', required: false),
        FormFieldSpec(
          'triage_priority',
          'Triage priority',
          required: false,
          options: ['red', 'orange', 'yellow', 'green'],
        ),
      ],
    ),
  ],
);
const ordersPage = WorkPage(
  'Orders',
  'clinical',
  'order_directory',
  Icons.medication_outlined,
  description: 'Create an order, add its items, then sign. Only signed orders enter nursing and lab queues.',
  columns: [
    'full_name',
    'mr_number',
    'visit_label',
    'order_type',
    'priority',
    'status',
    'scheduled_at',
    'created_at',
    'signed_at',
  ],
  actions: [
    WorkAction(
      'Create order',
      'create_order',
      fields: [
        encounterField,
        FormFieldSpec(
          'order_type',
          'Order type',
          options: ['lab', 'medication', 'nursing_task', 'procedure'],
        ),
        FormFieldSpec(
          'priority',
          'Priority',
          options: ['routine', 'urgent', 'stat'],
        ),
      ],
    ),
    WorkAction(
      'Sign order',
      'sign_order',
      row: true,
      confirm: true,
      states: ['draft'],
    ),
    WorkAction(
      'Amend signed order',
      'amend_order',
      row: true,
      fields: [reasonField],
      states: ['signed', 'in_progress'],
    ),
    WorkAction(
      'Stop signed order',
      'stop_order',
      row: true,
      confirm: true,
      fields: [reasonField],
      states: ['signed', 'in_progress'],
    ),
    WorkAction(
      'Cancel draft',
      'cancel_order',
      row: true,
      confirm: true,
      states: ['draft'],
    ),
  ],
);
const itemsPage = WorkPage(
  'Order Items',
  'clinical',
  'item_board',
  Icons.playlist_add_check,
  columns: [
    'full_name',
    'mr_number',
    'order_type',
    'order_status',
    'scheduled_at',
    'medication_name',
    'service_name',
    'instructions',
    'dose',
    'frequency',
    'status',
  ],
  actions: [
    WorkAction(
      'Add item',
      'add_order_item',
      fields: [
        FormFieldSpec(
          'order_id',
          'Draft order',
          source: 'clinical.draft_order_choices',
        ),
        FormFieldSpec(
          'service_id',
          'Service / lab test',
          source: 'hospital.services',
          required: false,
        ),
        FormFieldSpec(
          'medication_name',
          'Medication name and strength',
          required: false,
        ),
        FormFieldSpec('dose', 'Dose', required: false),
        FormFieldSpec('route', 'Route', required: false),
        FormFieldSpec('frequency', 'Frequency', required: false),
        FormFieldSpec('duration', 'Duration', required: false),
        FormFieldSpec(
          'instructions',
          'Instructions',
          required: false,
          kind: 'multiline',
        ),
        FormFieldSpec('quantity', 'Quantity', kind: 'number', required: false),
        FormFieldSpec(
          'scheduled_at',
          'Scheduled time (Karachi)',
          kind: 'datetime',
          required: false,
        ),
      ],
    ),
    WorkAction(
      'Edit draft item',
      'edit_order_item',
      row: true,
      fields: editItemFields,
    ),
    WorkAction(
      'Set medication schedule',
      'configure_schedule',
      row: true,
      fields: scheduleFields,
    ),
  ],
);
const proceduresPage = WorkPage(
  'Procedures',
  'clinical',
  'procedure_board',
  Icons.medical_services_outlined,
  description: 'Signed procedures for your patients. Confirm after performing the procedure. Completion creates one unbilled charge.',
  columns: [
    'full_name',
    'mr_number',
    'visit_label',
    'service_name',
    'instructions',
    'priority',
    'created_at',
  ],
  actions: [
    WorkAction(
      'Complete procedure',
      'complete_procedure',
      row: true,
      confirm: true,
      fields: [FormFieldSpec('reason', 'Completion note', kind: 'multiline')],
    ),
  ],
);
const medicationSchedulesPage = WorkPage(
  'Medication Schedules',
  'clinical',
  'schedule_board',
  Icons.schedule,
  description: 'Explicit start, end and interval for each prescribed medication. Signed schedules require an order amendment.',
  columns: [
    'full_name',
    'medication_name',
    'dose',
    'starts_at',
    'ends_at',
    'interval_minutes',
    'status',
  ],
  actions: [
    WorkAction(
      'Edit draft schedule',
      'configure_schedule',
      row: true,
      fields: scheduleFields,
      states: ['draft'],
    ),
  ],
);
const medicationHistoryPage = WorkPage(
  'Medication history',
  'clinical',
  'medication_history',
  Icons.history,
  description:
      'Review the original outcome and correction history in View details.',
  columns: [
    'full_name',
    'mr_number',
    'medication_name',
    'scheduled_at',
    'nurse_id',
    'effective_outcome',
    'verified_dose',
    'verified_time',
    'status',
    'dose',
    'administered_at',
    'entered_in_error_at',
    'reviewed_at',
  ],
  actions: [
    WorkAction(
      'Mark outcome entered in error',
      'correct_medication_outcome',
      row: true,
      confirm: true,
      fields: [reasonField],
    ),
  ],
);
const medicationsPage = WorkPage(
  'Medication Round',
  'clinical',
  'scheduled_doses',
  Icons.medical_services_outlined,
  description: 'Prescribed doses due through the next 24 hours. Overdue doses stay visible. Record each outcome once.',
  columns: [
    'full_name',
    'medication_name',
    'dose',
    'route',
    'status',
    'scheduled_at',
  ],
  actions: [
    WorkAction(
      'Record outcome',
      'record_scheduled_dose',
      row: true,
      fields: [
        FormFieldSpec(
          'status',
          'Outcome',
          options: ['given', 'held', 'refused', 'missed'],
        ),
        FormFieldSpec(
          'dose',
          'Actual dose (required when given)',
          required: false,
        ),
        FormFieldSpec('reason', 'Reason', required: false, kind: 'multiline'),
      ],
    ),
  ],
);
const openReportAction = WorkAction('Open report', 'open_report', row: true);
const resultOwnerField = FormFieldSpec(
  'followup_owner_id',
  'Follow-up owner',
  source: 'common.result_owner_choices',
);
const resultDueField = FormFieldSpec(
  'due_at',
  'Due time (Karachi)',
  kind: 'datetime',
);
const resultsPage = WorkPage(
  'Results to Review',
  'common',
  'result_inbox',
  Icons.fact_check_outlined,
  description: 'Review each released version. Open Reviewed to see previous decisions and follow-up.',
  columns: [
    'full_name',
    'mr_number',
    'test_name',
    'version_number',
    'released_at',
    'action',
    'reviewed_at',
  ],
  actions: [
    openReportAction,
    WorkAction(
      'Record review',
      'review_result',
      row: true,
      fields: [
        FormFieldSpec(
          'action',
          'Review and follow-up action',
          options: ['reviewed', 'no_action', 'repeat_test', 'follow_up'],
        ),
        resultOwnerField,
        resultDueField,
      ],
    ),
  ],
);
const resultWorkPage = WorkPage(
  'Result follow-up',
  'common',
  'result_worklist',
  Icons.assignment_turned_in_outlined,
  description: 'Accept assigned work. For a repeat test, sign a new lab order for the same patient and test, then link it here.',
  columns: [
    'full_name',
    'mr_number',
    'test_name',
    'version_number',
    'action',
    'status',
    'owner_name',
    'due_at',
    'reviewer_name',
    'decision_reason',
  ],
  actions: [
    openReportAction,
    WorkAction(
      'Accept request',
      'accept_result_work',
      row: true,
      confirm: true,
      states: ['pending'],
    ),
    WorkAction(
      'Complete follow-up',
      'complete_result_work',
      row: true,
      states: ['accepted'],
      fields: [FormFieldSpec('reason', 'Follow-up outcome', kind: 'multiline')],
    ),
    WorkAction(
      'Link repeat order',
      'link_repeat_order',
      row: true,
      states: ['accepted'],
      fields: [
        FormFieldSpec(
          'order_item_id',
          'Signed repeat test',
          source: 'common.repeat_order_choices',
        ),
      ],
    ),
    WorkAction(
      'Close without repeat',
      'close_repeat_request',
      row: true,
      confirm: true,
      states: ['accepted'],
      fields: [
        FormFieldSpec(
          'reason',
          'Why the repeat is no longer needed',
          kind: 'multiline',
        ),
      ],
    ),
    WorkAction(
      'Assign owner',
      'assign_result_work',
      row: true,
      states: ['needs_assignment', 'pending', 'accepted'],
      fields: [resultOwnerField, resultDueField, reasonField],
    ),
  ],
);
const messagesPage = WorkPage(
  'Messages',
  'common',
  'staff_messages',
  Icons.chat_bubble_outline,
  columns: ['sender_id', 'recipient_id', 'message', 'created_at', 'read_at'],
  actions: [
    WorkAction(
      'New message',
      'send_staff_message',
      fields: [
        FormFieldSpec('recipient_id', 'To', source: 'security.staff_directory'),
        FormFieldSpec('message', 'Message', kind: 'multiline'),
      ],
    ),
    WorkAction('Mark read', 'read_message', row: true),
  ],
);
const notificationsPage = WorkPage(
  'Notifications',
  'common',
  'notification_board',
  Icons.notifications_outlined,
  description: 'Critical alerts remain active until explicitly acknowledged.',
  columns: [
    'type',
    'full_name',
    'mr_number',
    'test_name',
    'version_number',
    'task_status',
    'message',
    'created_at',
    'read_at',
    'acknowledged_at',
  ],
  actions: [
    WorkAction('Mark all read', 'mark_all_notifications_read', confirm: true),
    WorkAction('Mark read', 'read_notification', row: true),
    WorkAction('Record review', 'review_notice', row: true),
    WorkAction(
      'Acknowledge',
      'acknowledge_notification',
      row: true,
      confirm: true,
    ),
  ],
);
const documentsPage = WorkPage(
  'Patient Documents',
  'common',
  'document_board',
  Icons.folder_open,
  description: 'Private encounter documents. Links expire after one minute.',
  columns: [
    'full_name',
    'mr_number',
    'report_title',
    'version_number',
    'released_at',
    'uploaded_at',
    'uploader_name',
  ],
  actions: [WorkAction('Open document', 'open_document', row: true)],
);
List<WorkPage> pagesFor(UserRole role) => [
  ...switch (role) {
    UserRole.administrator => [
      const WorkPage(
        'Dashboard',
        'security',
        'dashboard',
        Icons.dashboard_outlined,
        description: 'Operational totals without clinical content.',
        columns: ['metric', 'value'],
      ),
      wardSummaryPage,
      rosterPage,
      const WorkPage(
        'Staff and Roles',
        'security',
        'profiles',
        Icons.badge_outlined,
        columns: [
          'full_name',
          'username',
          'employee_code',
          'roles',
          'designation',
          'status',
        ],
        actions: [
          WorkAction(
            'Add staff',
            'create-staff',
            edge: true,
            fields: [
              FormFieldSpec('full_name', 'Full name'),
              FormFieldSpec('username', 'Username'),

              FormFieldSpec('roles', 'Roles', kind: 'roles'),
              FormFieldSpec('employee_code', 'Employee code', required: false),
              FormFieldSpec(
                'phone',
                'Mobile number',
                kind: 'phone',
                required: false,
              ),
              FormFieldSpec(
                'department_id',
                'Department',
                source: 'hospital.departments',
                required: false,
              ),
              FormFieldSpec('designation', 'Designation', required: false),
              FormFieldSpec(
                'specialization',
                'Doctor specialization',
                required: false,
              ),
              FormFieldSpec(
                'qualification',
                'Doctor qualification',
                required: false,
              ),
              FormFieldSpec(
                'registration_number',
                'Doctor registration number',
                required: false,
              ),
            ],
          ),
          WorkAction(
            'Edit staff',
            'update_profile',
            row: true,
            fields: [
              FormFieldSpec('full_name', 'Full name'),
              FormFieldSpec('roles', 'Roles', kind: 'roles'),
              FormFieldSpec(
                'department_id',
                'Department',
                source: 'hospital.departments',
                required: false,
              ),
              FormFieldSpec('designation', 'Designation', required: false),
              FormFieldSpec(
                'phone',
                'Mobile number',
                kind: 'phone',
                required: false,
              ),
            ],
          ),
          WorkAction(
            'Change status',
            'set-staff-status',
            row: true,
            edge: true,
            fields: [statusField],
          ),
          WorkAction(
            'Reset one-time password',
            'reset-password',
            row: true,
            edge: true,
            confirm: true,
          ),
          WorkAction(
            'Rename username',
            'rename-staff',
            row: true,
            edge: true,
            fields: [FormFieldSpec('username', 'New username')],
          ),
          WorkAction(
            'Delete unused staff',
            'delete-staff',
            row: true,
            edge: true,
            confirm: true,
          ),
        ],
      ),
      const WorkPage(
        'Doctors',
        'security',
        'doctor_directory',
        Icons.medical_services_outlined,
        columns: [
          'full_name',
          'specialization',
          'registration_number',
          'availability_status',
        ],
        actions: [
          WorkAction(
            'Edit doctor',
            'update_doctor',
            row: true,
            fields: [
              FormFieldSpec('specialization', 'Specialization'),
              FormFieldSpec('qualification', 'Qualification', required: false),
              FormFieldSpec('registration_number', 'Registration number'),
              FormFieldSpec(
                'availability_status',
                'Availability',
                options: ['available', 'unavailable'],
              ),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Departments',
        'hospital',
        'departments',
        Icons.business_outlined,
        columns: ['name', 'code', 'department_type', 'status'],
        actions: [
          WorkAction(
            'Add department',
            'save_department',
            fields: [
              FormFieldSpec(
                'name',
                'Name',
                kind: 'setupName',
                hint: '2 to 80 characters',
              ),
              FormFieldSpec(
                'code',
                'Code',
                kind: 'setupCode',
                hint: 'Up to 16 letters or digits, separated by hyphens or underscores',
              ),
              FormFieldSpec(
                'department_type',
                'Department type',
                options: ['clinical', 'laboratory', 'support'],
              ),
              statusField,
            ],
          ),
          WorkAction(
            'Edit',
            'save_department',
            row: true,
            fields: [
              FormFieldSpec(
                'name',
                'Name',
                kind: 'setupName',
                hint: '2 to 80 characters',
              ),
              FormFieldSpec(
                'code',
                'Code',
                kind: 'setupCode',
                hint: 'Up to 16 letters or digits, separated by hyphens or underscores',
              ),
              FormFieldSpec(
                'department_type',
                'Department type',
                options: ['clinical', 'laboratory', 'support'],
              ),
              statusField,
            ],
          ),
        ],
      ),
      const WorkPage(
        'Services and Prices',
        'hospital',
        'services',
        Icons.sell_outlined,
        columns: ['name', 'department_id', 'code', 'type', 'price', 'status'],
        actions: [
          WorkAction(
            'Add service',
            'save_service',
            fields: [
              FormFieldSpec(
                'type',
                'Type',
                options: ['consultation', 'lab', 'procedure', 'other'],
              ),
              departmentField,
              FormFieldSpec(
                'name',
                'Name',
                kind: 'setupName',
                hint: '2 to 80 characters',
              ),
              FormFieldSpec(
                'code',
                'Code',
                kind: 'setupCode',
                hint: 'Up to 16 letters or digits, separated by hyphens or underscores',
              ),
              FormFieldSpec(
                'price',
                'Price (PKR)',
                kind: 'money',
                hint: 'Up to PKR 9,999,999.99',
              ),
              statusField,
            ],
          ),
          WorkAction(
            'Edit price / status',
            'update_service',
            row: true,
            fields: [
              FormFieldSpec(
                'name',
                'Name',
                kind: 'setupName',
                hint: '2 to 80 characters',
              ),
              FormFieldSpec(
                'price',
                'Price (PKR)',
                kind: 'money',
                hint: 'Up to PKR 9,999,999.99',
              ),
              statusField,
            ],
          ),
        ],
      ),
      const WorkPage(
        'Wards',
        'hospital',
        'wards',
        Icons.apartment_outlined,
        columns: ['name', 'department_id', 'head_nurse_id', 'status'],
        actions: [
          WorkAction(
            'Add ward',
            'save_ward',
            fields: [
              departmentField,
              FormFieldSpec(
                'name',
                'Name',
                kind: 'setupName',
                hint: '2 to 80 characters',
              ),
              FormFieldSpec(
                'head_nurse_id',
                'Head nurse',
                source: 'security.head_nurse_directory',
                required: false,
              ),
              statusField,
            ],
          ),
          WorkAction(
            'Edit ward',
            'save_ward',
            row: true,
            fields: [
              departmentField,
              FormFieldSpec(
                'name',
                'Name',
                kind: 'setupName',
                hint: '2 to 80 characters',
              ),
              FormFieldSpec(
                'head_nurse_id',
                'Head nurse',
                source: 'security.head_nurse_directory',
                required: false,
              ),
              statusField,
            ],
          ),
        ],
      ),
      const WorkPage(
        'Rooms',
        'hospital',
        'rooms',
        Icons.meeting_room_outlined,
        columns: [
          'room_number',
          'ward_id',
          'category',
          'bed_capacity',
          'daily_rate',
          'status',
        ],
        actions: [
          WorkAction(
            'Add room',
            'save_room',
            fields: [
              FormFieldSpec('ward_id', 'Ward', source: 'hospital.wards'),
              FormFieldSpec(
                'room_number',
                'Room number',
                kind: 'integer',
                hint: '1 to 9999, for example 101',
              ),
              FormFieldSpec(
                'category',
                'Category',
                options: [
                  'general',
                  'private',
                  'semi_private',
                  'isolation',
                  'icu',
                  'hdu',
                  'emergency',
                  'other',
                ],
              ),
              FormFieldSpec(
                'bed_capacity',
                'Bed capacity',
                kind: 'integer',
                hint: '1 to 50 beds per room',
              ),
              FormFieldSpec(
                'daily_rate',
                'Daily rate (PKR)',
                kind: 'money',
                hint: 'Up to PKR 999,999.99',
              ),
              statusField,
            ],
          ),
          WorkAction(
            'Edit room',
            'save_room',
            row: true,
            fields: [
              FormFieldSpec('ward_id', 'Ward', source: 'hospital.wards'),
              FormFieldSpec(
                'room_number',
                'Room number',
                kind: 'integer',
                hint: '1 to 9999, for example 101',
              ),
              FormFieldSpec(
                'category',
                'Category',
                options: [
                  'general',
                  'private',
                  'semi_private',
                  'isolation',
                  'icu',
                  'hdu',
                  'emergency',
                  'other',
                ],
              ),
              FormFieldSpec(
                'bed_capacity',
                'Bed capacity',
                kind: 'integer',
                hint: '1 to 50 beds per room',
              ),
              FormFieldSpec(
                'daily_rate',
                'Daily rate (PKR)',
                kind: 'money',
                hint: 'Up to PKR 999,999.99',
              ),
              statusField,
            ],
          ),
        ],
      ),
      const WorkPage(
        'Beds',
        'hospital',
        'beds',
        Icons.bed_outlined,
        columns: ['bed_number', 'room_id', 'operational_status'],
        actions: [
          WorkAction(
            'Add bed',
            'save_bed',
            fields: [
              FormFieldSpec('room_id', 'Room', source: 'hospital.rooms'),
              FormFieldSpec(
                'bed_number',
                'Bed number',
                hint: 'One bed label, e.g. 1, A or QA-2',
              ),
              FormFieldSpec(
                'operational_status',
                'Operational status',
                options: ['available', 'maintenance'],
              ),
            ],
          ),
          WorkAction(
            'Edit bed',
            'save_bed',
            row: true,
            fields: [
              FormFieldSpec('room_id', 'Room', source: 'hospital.rooms'),
              FormFieldSpec(
                'bed_number',
                'Bed number',
                hint: 'One bed label, e.g. 1, A or QA-2',
              ),
              FormFieldSpec(
                'operational_status',
                'Operational status',
                options: ['available', 'maintenance'],
              ),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Audit Log',
        'security',
        'audit_logs',
        Icons.history,
        columns: ['created_at', 'user_id', 'action', 'table_name'],
      ),
    ],
    UserRole.receptionist => [
      patientPage,
      visitPage,
      appointmentsPage,
      followUpPage(reception: true),
      awaitingBedPage,
      bedPage,
      allocationsPage,
      paymentsPage,
    ],
    UserRole.doctor => [
      const WorkPage(
        'My Patients',
        'patient',
        'encounter_board',
        Icons.groups_outlined,
        description: 'Your assigned visits and consultations.',
        columns: [
          'full_name',
          'mr_number',
          'type',
          'token_number',
          'priority',
          'queue_status',
          'status',
        ],
        actions: [
          WorkAction('Call patient', 'call', row: true, states: ['waiting']),
          WorkAction(
            'Start consultation',
            'start_consultation',
            row: true,
            states: ['called'],
          ),
          WorkAction(
            'Complete visit',
            'complete_visit',
            row: true,
            confirm: true,
            fields: [
              FormFieldSpec(
                'disposition',
                'Outcome',
                options: ['completed', 'refer', 'follow_up'],
              ),
              FormFieldSpec(
                'requested_for',
                'Requested return date',
                kind: 'date',
              ),
              documentationField,
            ],
            states: ['in_consultation'],
          ),
          WorkAction(
            'Approve admission',
            'approve_admission',
            row: true,
            states: ['in_consultation'],
            confirm: true,
            fields: [
              reasonField,
              FormFieldSpec(
                'expected_ward_type',
                'Expected ward type',
                options: [
                  'general',
                  'private',
                  'semi_private',
                  'isolation',
                  'icu',
                  'hdu',
                  'emergency',
                  'other',
                ],
              ),
              documentationField,
              FormFieldSpec(
                'admission_urgency',
                'Admission urgency',
                options: ['routine', 'urgent', 'emergency'],
              ),
            ],
          ),
          WorkAction(
            'Discharge',
            'discharge',
            row: true,
            confirm: true,
            states: ['admitted'],
          ),
        ],
      ),
      allergiesPage,
      notesPage(false),
      consultsPage,
      followUpPage(reception: false),
      medicationHistoryPage,
      doseReviewsPage,
      const WorkPage(
        'My availability',
        'security',
        'doctor_directory',
        Icons.event_available,
        columns: ['full_name', 'availability_status'],
        actions: [
          WorkAction(
            'Change availability',
            'update_doctor',
            row: true,
            fields: [
              FormFieldSpec(
                'availability_status',
                'Availability',
                options: ['available', 'unavailable'],
              ),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Follow-up appointments',
        'patient',
        'appointment_board',
        Icons.event_repeat,
        columns: [
          'full_name',
          'mr_number',
          'service_name',
          'scheduled_at',
          'end_at',
          'status',
        ],
        actions: [
          WorkAction(
            'Book follow-up',
            'book_appointment',
            fields: [
              patientField,
              serviceField,
              FormFieldSpec(
                'scheduled_at',
                'Start time (Karachi)',
                kind: 'datetime',
              ),
              FormFieldSpec('end_at', 'End time (Karachi)', kind: 'datetime'),
              FormFieldSpec('reason', 'Reason', required: false),
            ],
          ),
        ],
      ),
      ordersPage,
      itemsPage,
      proceduresPage,
      medicationSchedulesPage,
      resultsPage,
      resultWorkPage,
      vitalsPage,
      documentsPage,
    ],
    UserRole.nurse => [
      const WorkPage(
        'Emergency Intake',
        'patient',
        'patients',
        Icons.emergency_outlined,
        description: 'Register a placeholder identity when needed. Emergency care does not wait for payment.',
        columns: ['mr_number', 'full_name', 'allergy_status'],
        actions: [
          WorkAction(
            'Register patient',
            'register_patient',
            fields: patientFields,
          ),
          WorkAction(
            'Start emergency visit',
            'create_encounter',
            fields: [
              patientField,
              departmentField,
              FormFieldSpec(
                'doctor_id',
                'Doctor',
                source: 'security.doctor_directory',
                required: false,
              ),
              FormFieldSpec('type', 'Visit type', options: ['emergency']),
              FormFieldSpec(
                'priority',
                'Priority',
                options: ['emergency', 'urgent'],
              ),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Assigned Patients',
        'patient',
        'encounter_board',
        Icons.groups_outlined,
        actions: [
          WorkAction(
            'Accept outpatient work',
            'accept_nursing_work',
            row: true,
            confirm: true,
            states: ['open'],
          ),
        ],
        columns: [
          'full_name',
          'mr_number',
          'type',
          'priority',
          'doctor_name',
          'department_name',
          'waiting_minutes',
          'status',
        ],
      ),
      vitalsPage,
      allergiesPage,
      nursingTasksPage,
      medicationsPage,
      notesPage(true),
      medicationHistoryPage,
      doseReviewsPage,
      allocationsPage,
      documentsPage,
    ],
    UserRole.headNurse => [
      wardSummaryPage,
      rosterPage,
      const WorkPage(
        'Ward Overview',
        'patient',
        'bed_history',
        Icons.dashboard_outlined,
        columns: [
          'full_name',
          'ward_name',
          'room_number',
          'bed_number',
          'nurse_id',
          'status',
        ],
      ),
      const WorkPage(
        'Nurse Assignment',
        'patient',
        'encounter_board',
        Icons.assignment_ind_outlined,
        columns: [
          'full_name',
          'mr_number',
          'bed_status',
          'ward_name',
          'bed_number',
          'admission_urgency',
          'nurse_id',
          'status',
        ],
        actions: [
          WorkAction(
            'Assign nurse',
            'assign_nurse',
            row: true,
            states: ['admitted'],
            fields: [
              FormFieldSpec(
                'nurse_id',
                'Ward nurse',
                source: 'patient.assignment_choices',
              ),
              reasonField,
            ],
          ),
        ],
      ),
      bedPage,
    ],
    UserRole.laboratory => [
      const WorkPage(
        'Test Configuration',
        'hospital',
        'services',
        Icons.tune,
        description: 'Enter only hospital-approved components and reference limits. No ranges are supplied by the app.',
        columns: ['name', 'code', 'type', 'test_config'],
        actions: [
          WorkAction(
            'Add / update component',
            'save_test_component',
            schema: 'laboratory',
            row: true,
            fields: [
              FormFieldSpec('code', 'Component code'),
              FormFieldSpec('name', 'Component name'),
              FormFieldSpec('unit', 'Unit', required: false),
              FormFieldSpec(
                'reference_range',
                'Approved reference range',
                required: false,
              ),
              FormFieldSpec(
                'low',
                'Approved lower limit',
                kind: 'number',
                required: false,
              ),
              FormFieldSpec(
                'high',
                'Approved upper limit',
                kind: 'number',
                required: false,
              ),
              FormFieldSpec(
                'critical_low',
                'Approved critical lower limit',
                kind: 'number',
                required: false,
              ),
              FormFieldSpec(
                'critical_high',
                'Approved critical upper limit',
                kind: 'number',
                required: false,
              ),
            ],
          ),
          WorkAction(
            'Approve configuration',
            'approve_test_config',
            schema: 'laboratory',
            row: true,
            confirm: true,
          ),
        ],
      ),
      const WorkPage(
        'Pending Orders',
        'laboratory',
        'pending_orders',
        Icons.science_outlined,
        columns: [
          'full_name',
          'mr_number',
          'test_name',
          'priority',
          'previous_barcode',
          'rejection_reason',
          'scheduled_at',
          'created_at',
        ],
        actions: [
          WorkAction(
            'Collect specimen',
            'collect_specimen',
            row: true,
            fields: [
              FormFieldSpec('barcode', 'Barcode'),
              FormFieldSpec('specimen_type', 'Specimen type'),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Specimens',
        'laboratory',
        'specimen_board',
        Icons.biotech_outlined,
        columns: [
          'full_name',
          'mr_number',
          'test_name',
          'barcode',
          'specimen_type',
          'collected_at',
          'received_at',
          'status',
        ],
        actions: [
          WorkAction(
            'Receive',
            'receive_specimen',
            row: true,
            states: ['collected'],
          ),
          WorkAction(
            'Reject',
            'reject_specimen',
            row: true,
            fields: [reasonField],
            states: ['collected', 'received'],
          ),
        ],
      ),
      const WorkPage(
        'Result Entry',
        'laboratory',
        'result_board',
        Icons.edit_note,
        description: 'Create a draft for a received specimen, then enter every approved component below.',
        columns: [
          'full_name',
          'mr_number',
          'test_name',
          'barcode',
          'version_number',
          'entered_by',
          'status',
        ],
        actions: [
          WorkAction(
            'Create result draft',
            'save_result_draft',
            fields: [
              FormFieldSpec(
                'specimen_id',
                'Received specimen',
                source: 'laboratory.specimen_board',
              ),
            ],
          ),
          WorkAction(
            'Amend released result',
            'amend_result',
            row: true,
            fields: [
              reasonField,
              FormFieldSpec(
                'use_current_definition',
                'Replace original test definition?',
                options: ['no', 'yes'],
              ),
              FormFieldSpec(
                'definition_change_reason',
                'Reason for replacing definition',
                required: false,
              ),
            ],
            states: ['released', 'amended'],
          ),
        ],
      ),
      const WorkPage(
        'Result Values',
        'laboratory',
        'component_board',
        Icons.table_chart_outlined,
        description: 'Reference ranges must come from an approved test configuration. Missing ranges display as unapproved.',
        columns: [
          'full_name',
          'mr_number',
          'test_name',
          'version_number',
          'result_status',
          'component_name',
          'value',
          'unit',
          'reference_range',
          'flag',
        ],
        actions: [
          WorkAction(
            'Override flag with reason',
            'override_result_flag',
            row: true,
            fields: [
              FormFieldSpec(
                'flag',
                'Reviewed flag',
                options: [
                  'normal',
                  'low',
                  'high',
                  'critical_low',
                  'critical_high',
                ],
              ),
              reasonField,
            ],
          ),
          WorkAction(
            'Enter component',
            'save_result_value',
            fields: [
              FormFieldSpec(
                'result_id',
                'Draft result',
                source: 'laboratory.result_board',
              ),
              FormFieldSpec('component_code', 'Approved component code'),
              FormFieldSpec('value', 'Measured value'),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Verification',
        'laboratory',
        'verification_queue',
        Icons.verified_outlined,
        description: 'Verify a result entered by another laboratory user. Review all values before release.',
        columns: [
          'full_name',
          'test_name',
          'version_number',
          'entered_by',
          'status',
        ],
        actions: [
          WorkAction(
            'Verify result',
            'verify_result',
            row: true,
            confirm: true,
            states: ['draft'],
          ),
          WorkAction(
            'Release result',
            'release_result',
            row: true,
            confirm: true,
            states: ['verified'],
          ),
        ],
      ),
      const WorkPage(
        'Released Reports',
        'laboratory',
        'released_reports',
        Icons.summarize_outlined,
        columns: [
          'full_name',
          'test_name',
          'version_number',
          'released_at',
          'status',
        ],
        actions: [
          WorkAction('Print report', 'print', row: true),
          openReportAction,
          WorkAction('Attach report', 'upload_lab_report', row: true),
        ],
      ),
      documentsPage,
    ],
    UserRole.billing => [
      const WorkPage(
        'Unbilled Charges',
        'finance',
        'unbilled_charges',
        Icons.receipt_long_outlined,
        description: 'Service prices are estimates until added to a draft. A reissued charge keeps its original billed price.',
        columns: [
          'full_name',
          'mr_number',
          'admission_label',
          'description',
          'pricing',
          'tariff_version',
          'quantity',
          'unit_price',
          'charge_date',
        ],
        actions: [
          WorkAction(
            'Add to invoice',
            'add_charge',
            row: true,
            fields: [
              FormFieldSpec(
                'invoice_id',
                'Draft invoice',
                source: 'finance.invoice_dues',
              ),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Bed Reconciliation',
        'finance',
        'bed_reconciliation',
        Icons.bed_outlined,
        description: 'Billing settles the highest occupied rate per patient and Karachi day. Today is provisional until midnight. Reservations are free.',
        columns: [
          'full_name',
          'mr_number',
          'admission_label',
          'charge_date',
          'unit_price',
          'charge_state',
          'reconcile_on',
          'responsible',
          'invoice_number',
        ],
        actions: [WorkAction('Review admission', 'review_bed_day', row: true)],
      ),
      const WorkPage(
        'Invoices',
        'finance',
        'invoice_dues',
        Icons.request_quote_outlined,
        description: 'Resume an existing draft for the visit. A separate invoice requires approval from a different billing staff member.',
        columns: [
          'invoice_number',
          'full_name',
          'mr_number',
          'visit_label',
          'total',
          'paid',
          'due',
          'status',
        ],
        actions: [
          WorkAction('New invoice', 'create_invoice', fields: [encounterField]),
          WorkAction(
            'Add consultation charge',
            'add_consultation_charge',
            row: true,
            fields: [
              FormFieldSpec(
                'service_id',
                'Consultation or follow-up',
                source: 'finance.fee_choices',
              ),
            ],
            states: ['draft'],
          ),
          WorkAction(
            'Resume draft',
            'resume_invoice',
            row: true,
            states: ['draft'],
          ),
          WorkAction(
            'Request split invoice',
            'request_split',
            row: true,
            confirm: true,
            fields: [reasonField],
            states: ['draft'],
          ),
          WorkAction(
            'Abandon draft',
            'abandon_draft',
            row: true,
            confirm: true,
            fields: [reasonField],
            states: ['draft'],
          ),
          WorkAction(
            'Issue invoice',
            'issue_invoice',
            row: true,
            confirm: true,
            states: ['draft'],
          ),
          WorkAction(
            'Void invoice',
            'void_invoice',
            row: true,
            confirm: true,
            fields: [reasonField],
            states: ['issued'],
          ),
          WorkAction(
            'Print invoice',
            'print',
            row: true,
            states: ['issued', 'void'],
          ),
        ],
      ),
      const WorkPage(
        'Invoice Lines',
        'finance',
        'line_board',
        Icons.list_alt,
        columns: [
          'invoice_number',
          'full_name',
          'mr_number',
          'invoice_status',
          'description',
          'quantity',
          'unit_price',
          'discount',
          'tax',
          'line_total',
          'tariff_version',
          'priced_at',
        ],
        actions: [
          WorkAction(
            'Remove draft line',
            'remove_invoice_line',
            row: true,
            confirm: true,
            fields: [reasonField],
          ),
          WorkAction(
            'Set discount',
            'set_discount',
            row: true,
            fields: [
              FormFieldSpec('discount', 'Line discount (PKR)', kind: 'money'),
            ],
          ),
        ],
      ),
      const WorkPage(
        'Dues',
        'finance',
        'outstanding_dues',
        Icons.account_balance_wallet_outlined,
        columns: [
          'invoice_number',
          'full_name',
          'mr_number',
          'phone',
          'issued_at',
          'due',
        ],
      ),
      paymentsPage,
      const WorkPage(
        'Applied Payments',
        'finance',
        'allocation_board',
        Icons.payments_outlined,
        description: 'Review each receipt and invoice. Only the remaining applied amount can be corrected.',
        columns: [
          'invoice_number',
          'receipt_number',
          'full_name',
          'mr_number',
          'gross_applied',
          'credited',
          'refunded',
          'reversed',
          'amount',
          'paid_at',
        ],
        actions: [
          WorkAction(
            'Request correction',
            'request_correction',
            row: true,
            confirm: true,
            fields: [
              FormFieldSpec(
                'kind',
                'Correction',
                options: ['credit', 'refund', 'reversal'],
              ),
              FormFieldSpec('amount', 'Amount (PKR)', kind: 'money'),
              reasonField,
            ],
          ),
        ],
      ),
      const WorkPage(
        'Billing Approvals',
        'finance',
        'approval_board',
        Icons.fact_check_outlined,
        description: 'A different billing staff member must check and decide each correction or split request.',
        columns: [
          'invoice_number',
          'receipt_number',
          'full_name',
          'mr_number',
          'kind',
          'amount',
          'reason',
          'requester_name',
          'requested_at',
          'status',
          'approver_name',
          'decided_at',
          'decision_note',
          'split_number',
        ],
        actions: [
          WorkAction(
            'Approve request',
            'approve_billing',
            row: true,
            confirm: true,
            states: ['pending'],
            fields: [
              FormFieldSpec('reason', 'Approval note', kind: 'multiline'),
            ],
          ),
          WorkAction(
            'Reject request',
            'reject_billing',
            row: true,
            confirm: true,
            states: ['pending'],
            fields: [
              FormFieldSpec(
                'reason',
                'Reason for rejection',
                kind: 'multiline',
              ),
            ],
          ),
        ],
      ),
    ],
  },
  notificationsPage,
  messagesPage,
];

/// Both list layouts use the same set of state columns.
const statusFields = {
  'priority',
  'queue_status',
  'status',
  'admission_urgency',
  'occupancy',
  'timing',
  'effective_outcome',
  'allergy_status',
  'bed_status',
  'bed_condition',
  'flag',
  'encounter_status',
  'order_status',
  'result_status',
  'invoice_status',
  'task_status',
  'task_state',
  'operational_status',
  'availability_status',
  'triage_priority',
};

// Some read-only states are never selectable in an action.
final _knownStates = <String>{
  for (final role in UserRole.values)
    for (final page in pagesFor(role))
      for (final action in page.actions) ...[
        ...action.states,
        ...action.fields.expand((field) => field.options),
      ],
  'active',
  'inactive',
  'available',
  'maintenance',
  'occupied',
  'reserved',
  'overdue',
  'scheduled',
  'open',
  'closed',
  'cancelled',
  'completed',
  'paid',
  'unpaid',
  'partial',
  'void',
  'abandoned',
  'resolved',
  'declined',
  'requested',
  'admission_approved',
  'review_pending',
  'needs_assignment',
  'normal',
  'high',
  'low',
  'critical',
  'critical_low',
  'critical_high',
  'unknown',
  'known',
  'none_known',
  'unread',
  'read',
  'due',
  'rejected',
  'approved',
  'released',
  'accepted',
  'signed',
  'draft',
  'in_progress',
};
final _reportedStates = <String>{};
final _stateCode = RegExp(r'^[a-z][a-z0-9_]{0,49}$');

String statusLabel(String value) {
  // Only machine codes from state fields, never a row, identifier or note.
  if (kDebugMode &&
      _stateCode.hasMatch(value) &&
      !_knownStates.contains(value) &&
      _reportedStates.add(value)) {
    debugPrint('Unmapped workflow state: $value');
  }
  return value == 'known' ? 'Reported allergy' : humanLabel(value);
}

/// Format controlled values only. Staff-entered names and narrative text
/// must keep their original spelling, punctuation and underscores.
String staffValue(String field, String value) => switch (field) {
  _ when statusFields.contains(field) => statusLabel(value),
  'kind' ||
  'document_type' ||
  'note_type' ||
  'gender' ||
  'order_type' ||
  'action' ||
  'type' ||
  'category' ||
  'expected_ward_type' ||
  'disposition' ||
  'automatic_flag' ||
  'department_type' ||
  'method' ||
  'severity' ||
  'roles' ||
  'source_type' ||
  'charge_type' ||
  'price_basis' => humanLabel(value),
  _ => value,
};

String humanLabel(String key) => switch (key) {
  'none_known' => 'No known allergies',
  'stat' => 'STAT',
  _ =>
    key
        .split('_')
        .map(
          (word) => switch (word) {
            '' => '',
            'icu' ||
            'hdu' ||
            'mr' ||
            'id' ||
            'ipd' ||
            'opd' ||
            'cnic' ||
            'bp' => word.toUpperCase(),
            'spo2' => 'SpO2',
            _ => word[0].toUpperCase() + word.substring(1),
          },
        )
        .join(' '),
};
