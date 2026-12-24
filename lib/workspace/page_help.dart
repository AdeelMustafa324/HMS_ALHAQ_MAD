import 'package:flutter/material.dart';

import '../core/auth/staff_profile.dart';
import 'catalog.dart';

typedef _Guide = (String, List<String>, List<String>);

// Links are resolved against the same catalog as the drawer. A guide can
// navigate to a page, never run a command or select a patient.
_Guide _guide(UserRole role, WorkPage page) => switch (page.table) {
  'encounter_board' when role == UserRole.doctor => const (
    'Start a consultation',
    [
      'Search by name or medical record number. Check the patient and token before tapping Call patient.',
      'When the patient arrives, check the details and tap Start consultation. If reception already called them, find them in Called.',
      'If another visit is open, tap Resume. Finish that visit or arrange admission before starting the next one.',
      'Write the note, save the draft and review it before signing. Add any orders, then choose Complete visit or Approve admission.',
    ],
    ['note_board', 'order_directory', 'result_inbox'],
  ),
  'dashboard' ||
  'wards' ||
  'rooms' ||
  'beds' when role == UserRole.administrator => const (
    'Set up a ward',
    [
      'Create or select the ward, then open Rooms and tap Add room.',
      'Enter a room number from 1 to 9999 with no leading zero. A number can appear only once in each ward.',
      'Set the capacity and daily rate. Open Beds to add the individual beds, then check Ward Summary.',
    ],
    ['wards', 'rooms', 'beds', 'ward_summary'],
  ),
  'profiles' ||
  'doctor_directory' when role == UserRole.administrator => const (
    'Manage staff',
    [
      'Find an existing staff member first. Check the username and employee code before editing.',
      'Use Add staff for a new account. Choose the role and department that match the person’s job.',
      'For a doctor, check the doctor profile and availability before booking. Use Record actions for account controls.',
    ],
    ['profiles', 'doctor_directory', 'departments'],
  ),
  'patients' when role == UserRole.nurse => const (
    'Open emergency intake',
    [
      'Search for an existing record first. Register the patient only if you cannot find a match.',
      'Choose Start emergency visit on the correct record and enter the department and priority.',
      'If a doctor has yet to be assigned, the visit appears in Unassigned emergencies.',
    ],
    ['encounter_board', 'observation_board'],
  ),
  'patients' ||
  'encounter_board' ||
  'appointment_board' when role == UserRole.receptionist => const (
    'Check in a patient',
    [
      'Search Patients by name or medical record number. Confirm the patient’s details to avoid a duplicate registration.',
      'For a booking, use Check in from Appointments. For a walk-in, select Start visit on the patient’s record.',
      'Check the assigned doctor and token in Visits and Queue. Use Record actions to print the token.',
    ],
    ['patients', 'appointment_board', 'encounter_board'],
  ),
  'encounter_board' ||
  'nursing_tasks' ||
  'scheduled_doses' when role == UserRole.nurse => const (
    'Find your patients and tasks',
    [
      'Check the assigned patient’s name, medical record number and allergies. Use Needs outpatient nurse to find unclaimed work.',
      'Open Tasks to review the signed instructions and scheduled time. Record the outcome on the matching patient’s card.',
      'Use Doses for the medication round. Select the correct scheduled time and record the actual outcome.',
    ],
    ['patients', 'encounter_board', 'nursing_tasks', 'scheduled_doses'],
  ),
  'ward_summary' ||
  'nurse_roster' ||
  'encounter_board' when role == UserRole.headNurse => const (
    'Assign ward care',
    [
      'Use Ward Summary to check reservations, occupied beds and patients without an assigned nurse.',
      'Open Nurse Assignment and select Needs nurse. Check the patient, ward and bed.',
      'Select Assign nurse, choose a ward nurse and enter a reason. Check the name after saving.',
    ],
    ['nurse_roster', 'encounter_board', 'bed_board'],
  ),
  'pending_orders' ||
  'specimen_board' ||
  'result_board' ||
  'component_board' ||
  'verification_queue' ||
  'released_reports' when role == UserRole.laboratory => const (
    'Process a laboratory order',
    [
      'Select the patient and test in Pending Orders. Collect the specimen with its barcode, then confirm receipt in Specimens.',
      'Create a draft in Result Entry. In Result Values, enter each approved component for the same specimen.',
      'A different laboratory user checks the values in Verification. Release is a separate step that makes the report available for review.',
    ],
    [
      'pending_orders',
      'specimen_board',
      'result_board',
      'component_board',
      'verification_queue',
    ],
  ),
  'unbilled_charges' ||
  'invoice_dues' ||
  'line_board' ||
  'outstanding_dues' ||
  'receipt_board' ||
  'allocation_board' when role == UserRole.billing => const (
    'Prepare and settle an invoice',
    [
      'Check the visit and charge dates. Open Invoices to create a new draft or resume the existing draft for the same visit.',
      'Review the items, quantities, discounts and total. Issue the invoice only when the details are correct.',
      'Record cash in Collect Payment, check how it was applied, then check Dues. Use Record actions to print a receipt.',
    ],
    ['invoice_dues', 'receipt_board', 'outstanding_dues'],
  ),
  'order_directory' || 'item_board' || 'schedule_board' => const (
    'Prepare an order',
    [
      'Start from the patient’s visit to keep the order linked. Select the type and priority.',
      'Add the items and any required schedule. Use Continue draft to return to an unfinished order.',
      'Check the complete list and sign when ready. Only signed work goes to the receiving team.',
    ],
    ['encounter_board', 'order_directory', 'item_board'],
  ),
  'result_inbox' || 'result_worklist' => const (
    'Review a result',
    [
      'Open the report and check the patient, test and version.',
      'Record the review decision. If another action is needed, check who owns it and when it is due.',
      'Check Result follow-up for outstanding work. Acknowledging an alert does not complete the follow-up.',
    ],
    ['result_inbox', 'result_worklist', 'notification_board'],
  ),
  'note_board' => const (
    'Review and sign a note',
    [
      'Check the patient and visit before writing. Save a draft to review the content.',
      'Open the draft to edit it or choose Sign note. Review all details before confirming.',
      'A signed note stays in the history. Use an amendment to record a correction.',
    ],
    ['encounter_board'],
  ),
  _ => (
    page.title,
    [
      if (page.description.isNotEmpty) page.description,
      'Use search to find a record, then check its details. Clear the search to see the full list again.',
      'Tap the three dots on a record to see details and actions available to you.',
      'Choose More on a phone or use the navigation menu to open another task.',
    ],
    [],
  ),
};

Future<String?> showPageHelp(
  BuildContext context,
  UserRole role,
  WorkPage page,
) {
  final (title, steps, links) = _guide(role, page);
  final related = pagesFor(role)
      .where((p) => p.table != page.table && links.contains(p.table));
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    backgroundColor: Colors.white,
    builder: (dialog) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close help',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(dialog),
                ),
              ],
            ),
            for (final (index, step) in steps.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: const Color(0xffdbf1ed),
                      foregroundColor: const Color(0xff005954),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(step, style: const TextStyle(height: 1.5)),
                    ),
                  ],
                ),
              ),
            if (related.isNotEmpty) ...[
              const Divider(),
              for (final dest in related)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(dest.icon),
                  title: Text(dest.title),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(dialog, dest.table),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}
