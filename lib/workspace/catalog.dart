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
      states: ['waiting', 'called', 'no_show'],
      fields: [doctorField, reasonField],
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
    'doctor_id',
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
      'Cancel',
      'cancel_appointment',
      row: true,
      confirm: true,
      states: ['scheduled'],
    ),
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
    'operational_status',
    'occupancy',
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
  'clinical_notes',
  Icons.description_outlined,
  description:
      'Save a draft, review it, then sign. Signed notes can only be amended.',
  columns: ['encounter_id', 'note_type', 'content', 'signed_at'],
  actions: [
    WorkAction('Write note', 'save_note', fields: noteFields(nursing)),
    WorkAction(
      'Edit draft',
      'save_note',
      row: true,
      fields: noteFields(nursing),
    ),
    const WorkAction('Sign note', 'sign_note', row: true, confirm: true),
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
  columns: ['full_name', 'mr_number', 'instructions', 'scheduled_at', 'status'],
  actions: [
    WorkAction('Complete task', 'complete_task', row: true, confirm: true),
  ],
);
const vitalsPage = WorkPage(
  'Vitals and Triage',
  'clinical',
  'vital_signs',
  Icons.monitor_heart_outlined,
  description: 'Record measured observations. No clinical ranges or thresholds are assumed.',
  columns: [
    'encounter_id',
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
  'clinical_orders',
  Icons.medication_outlined,
  description: 'Create an order, add its items, then sign. Only signed orders enter nursing and lab queues.',
  columns: ['encounter_id', 'order_type', 'priority', 'status', 'signed_at'],
  actions: [
    WorkAction(
      'Create order',
      'create_order',
      fields: [
        encounterField,
        FormFieldSpec(
          'order_type',
          'Order type',
          options: ['lab', 'medication', 'nursing_task'],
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
    'status',
    'dose',
    'entered_in_error_at',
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
const resultsPage = WorkPage(
  'Results to Review',
  'common',
  'results_to_review',
  Icons.fact_check_outlined,
  columns: ['full_name', 'test_name', 'version_number', 'released_at'],
  actions: [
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
        FormFieldSpec(
          'followup_owner_id',
          'Follow-up owner',
          source: 'security.staff_directory',
          required: false,
        ),
      ],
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
  columns: ['type', 'message', 'created_at', 'acknowledged_at'],
  actions: [
    WorkAction('Mark read', 'read_notification', row: true),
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
    'document_type',
    'uploaded_at',
    'uploaded_by',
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
                hint: 'Example 101 or QA-2',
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
                hint: 'Example 101 or QA-2',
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
              FormFieldSpec('expected_ward_type', 'Expected ward type'),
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
      medicationHistoryPage,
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
      medicationSchedulesPage,
      resultsPage,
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
        columns: ['full_name', 'mr_number', 'type', 'priority', 'status'],
      ),
      vitalsPage,
      allergiesPage,
      nursingTasksPage,
      medicationsPage,
      notesPage(true),
      medicationHistoryPage,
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
        columns: ['full_name', 'mr_number', 'nurse_id', 'status'],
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
        description:
            'Completed services and bed days ready to add to a draft invoice.',
        columns: [
          'full_name',
          'description',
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
        'Invoices',
        'finance',
        'invoice_dues',
        Icons.request_quote_outlined,
        columns: [
          'invoice_number',
          'full_name',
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
            fields: [serviceField],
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
          'invoice_status',
          'description',
          'quantity',
          'unit_price',
          'discount',
          'tax',
          'line_total',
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
        columns: ['invoice_number', 'full_name', 'phone', 'issued_at', 'due'],
      ),
      paymentsPage,
    ],
  },
  notificationsPage,
  messagesPage,
];
String humanLabel(String key) => key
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
    .join(' ');
