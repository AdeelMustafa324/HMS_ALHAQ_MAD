# Completed feature workflows

The [21 December web verification](VERIFICATION_2026-12-21.md) records the connected staging results.

## Clinical drafts

Long clinical forms save a recoverable draft on the device. Close and keep draft leaves it available when the same staff member reopens that action/record. A failed save keeps the form and request ID. A confirmed save clears the draft. Discard draft asks before removing it. Password fields are never included.

Draft storage uses [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage), namespaced by project and staff identity. Web deployment requires HTTPS or localhost. Validate platform storage configuration on each intended device before clinical use. Drafts are device-local, not cross-device synchronization; the interface reports local storage failures. Choose an encounter or a draft order before entering clinical content. Visit and order IDs separate new drafts across patients.

## Orders and medication schedules

1. Doctor: create a draft order, then use Order Items to add its items. Pickers show the patient/MR and draft order reference.
2. For every medication item, use Set medication schedule. Enter the first and last scheduled times in Karachi and the prescribed interval in minutes. Medication Schedules displays these settings and allows draft edits.
3. Sign the order only after reviewing items and schedules. Nurse Medication Round shows outstanding scheduled occurrences through the next 24 hours. Record given/held/refused/missed; non-given outcomes require a reason. Future occurrences cannot be recorded before they are due.
4. To change a signed order, choose Amend signed order and give a reason. Review/edit the copied draft items and enter replacement medication schedules starting in the future. Signing replaces the original atomically. Existing administrations remain in history.
5. Stop signed order requires a reason and records who stopped it and when. Lab orders with collected specimens must be coordinated with the laboratory rather than silently cancelled. The history timeline shows the stop reason.

This scheduler supports explicitly entered fixed intervals. It does not infer clinical dosing, invent frequencies, or implement a PRN decision protocol.

## Ward assignments

Admin or the responsible Head Nurse uses Ward Nurses to add active department-compatible nurses. Head Nurse then assigns patients. Handovers also require destination ward membership. Reassign current patients before deactivating membership. Transferring a patient to a ward outside the current nurse's membership clears that assignment for the receiving Head Nurse to manage.

## History, dashboards and search

Doctor/Nurse patient actions include Patient history. The initial timeline covers the selected encounter; Include other accessible visits expands it without bypassing assignment access. Earlier events load by page. Clinical notes, observations, medication outcomes and released results remain protected by RLS.

Administrator Dashboard shows operational metric cards, ward occupancy and recent activity. Ward Summary is available to Admin and Head Nurse, scoped appropriately. Search all records queries the server across authorized records and retains pagination. It requires the new search function in migration 106.

## Consultation billing and printing

Reception: use Print token slip on a visit. Doctor/Nurse: use Print consultation slip after signing a consultation/progress/discharge note. Only signed notes are included; amendment labels and the patient identifier appear in the PDF. The database records a print event before opening the print dialog. A cancelled print dialog may therefore leave an attempted-print event.

Billing: create a draft invoice for a completed visit, then choose Add consultation charge and an active consultation service. The database snapshots its current price and rejects duplicates for the same visit/service across non-void invoices. Issue the invoice; existing advances are applied. Reception or Billing records cash payments using the existing settlement workflow.

## Laboratory flag corrections

Result Values offers Override flag with reason for the draft's author. The automatic flag, override reason, actor and time are retained. Verification displays the reason and still requires another lab user. Editing the measured value recalculates its automatic flag and removes the old override. Verified/released values remain immutable; use a report amendment.

## Local verification and deployment

Run `npm run test:db`, `npm run test:edge`, `flutter analyze`, `flutter test --no-pub --reporter expanded`, and `flutter build web --release --no-pub`. Tests include synthetic PDF samples under ignored `build/print_samples`.

The configured staging project has 100 through 113 installed. For the current Windows browser runner, use `npm run test:chrome`. For a connected build, run `npm run build:web`. Scripts in the [demo guide](../DEMO.md) verify hosted sessions and query access.

## Documents and print

The laboratory user opens Released Reports and selects Attach report. The visit, order and report version are fixed. The same account can reopen the upload on the same browser after a failed metadata request. Retry confirmation reuses the uploaded path and original request ID. An unavailable device store leaves recovery in the open dialog only.

After print authorization, select Open PDF, print from the new tab and close it. An audit event records the print request. Individual printers and browser cancellation require separate operational review.

## Approved database behavior

These are backend guarantees, not a claim that every capability has a screen. The current catalog lacks blood-group/structured-diagnosis/weight inputs, entered-in-error actions, draft invoice-line removal, explicit lab-definition replacement, doctor self-availability and doctor follow-up booking controls. See R02 in [PROJECT_REVIEW.md](PROJECT_REVIEW.md).

- Staff roles: one role, receptionist+billing, or nurse+head_nurse. Doctor, lab and admin stand alone. Deactivation/deletion reports assignments, pending orders/tasks, critical alerts, ward leadership, handovers and appointments requiring reassignment. Historical staff references prevent deletion.
- Triage: `clinical.triage_priority(text)` is the single mapping: red/orange = emergency, yellow = urgent, green = routine. Recording triage updates queue priority atomically. A department nurse recording OPD/emergency observations becomes the encounter nurse if none is assigned.
- Admission: a doctor approves an OPD/emergency visit with a reason, expected ward type and urgency. These are saved on the child IPD encounter. Reception cannot create an IPD directly. Transfers to a different department are rejected; discharge and new admission are required. Same-department transfers clear a nurse lacking destination membership, so the receiving Head Nurse must assign a member.
- History: reasons and before/after identifiers for note amendments, transfers, queue redirects and nurse assignments live in `clinical.encounter_history`. Assigned clinicians can read them; administrator audit rows remain redacted. Entered-in-error correction commands retain allergies, vital signs and medication outcomes with actor, timestamp and reason. These are database actions; no new correction screens were added in this database-only task.
- Values: blood groups use A+/A-/B+/B-/AB+/AB-/O+/O-/unknown. Diagnosis payloads are lists of objects with text and kind (primary/secondary). Observations use degrees C, mmHg, bpm, percent, breaths/minute and kg, with positive finite checks and no invented normal ranges.
- Medication: a given outcome requires actual-dose confirmation; other outcomes require a reason. `recorded_at` is independent of scheduled/administered time. One outcome row is retained per item/occurrence. Entered-in-error records remain visible as corrections; they cannot be silently replaced. PRN scheduling is deferred.
- Billing: clinical contents are inaccessible to billing; `finance.unbilled_charges` provides only charge and identity fields. An unpaid void releases source claims for exactly one replacement invoice. Draft lines may be removed through `remove_invoice_line`; issued lines are immutable.
- Bed tariff: one charge per patient per Karachi day from occupied date through discharge date inclusive; use the highest rate across transfers/readmissions on that date. Reservations do not accrue. A day's charge is finalized after Karachi midnight, so discharge-day billing is available the next day.
- Laboratory: each result stores its approved test definition. Amendments reuse it unless lab explicitly supplies `use_current_definition` and `definition_change_reason`. Critical reports route to all active department doctors if the ordering doctor is inactive. A doctor's acknowledgment resolves the report's escalation copies. The separate cron job runs each minute with a 15-minute threshold.
- Documents: lab uploads/read access is limited to lab-report documents linked to laboratory orders. The existing upload form selects an order and uses `encounter/lab/order-item/file`. Metadata requires an existing object and consistent encounter/order/result links. Clinicians follow encounter assignments. Upload without metadata remains inaccessible until reconciled; do not delete possibly committed files after an ambiguous network error.
- Doctors may set their own availability and book follow-ups for their own patients using the existing gateways. Emergency patient merge, consult accept/reply tasks, a follow-up task queue and PRN medication remain deferred.

See [the migration run order](../supabase/RUN_ORDER.md), [fix/test map](DATABASE_FIXES.md), and [manual concurrency checks](DATABASE_CONCURRENCY.md).
