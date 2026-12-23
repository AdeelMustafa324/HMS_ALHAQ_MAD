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

Administrator Dashboard shows operational metric cards, ward occupancy and recent activity. Ward Summary is available to Admin and Head Nurse, scoped appropriately. Revision 124 searches permitted staff-facing fields and retains browsing order, filters and pagination. Search Orders, Notes and Handover, and Vitals and Triage by name, MR or visit. A correction during signing requires another review.

## Consultation billing and printing

Reception: use Print token slip on a visit. Doctor/Nurse: use Print consultation slip after signing a consultation/progress/discharge note. Only signed notes are included; amendment labels and the patient identifier appear in the PDF. The database records a print event before opening the print dialog. A cancelled print dialog may therefore leave an attempted-print event.

In the revision 126 client, **New invoice** resumes an existing draft for the visit. Use **Billing Approvals** to have a different Billing user authorize a split. A completed or discharged visit allows one consultation or follow-up fee across active invoices. A price becomes binding when added to the draft. A replacement for a voided issued charge retains its original unit price. **Review and issue** checks all lines and the total before applying advances.

Use **Applied Payments** to request a correction. Another Billing user approves or rejects it. A credit restores an advance, a reversal corrects a mistaken receipt and a refund records cash paid back. A payment allocation prevents voiding even after a correction. Short invoice and receipt numbers and the original printed aliases are searchable.

For a procedure, the assigned doctor creates a procedure order, adds an active service in the visit department and signs. **Procedures** lists the remaining work. Completion records one unit for Billing. Stop unfinished work before changing the responsible doctor or closing the visit. See the [proposed billing rules](../Documents/findings%20solutions/Done%20work/07-billing.md).

## Laboratory flag corrections

Result Values offers Override flag with reason for the draft's author. The automatic flag, override reason, actor and time are retained. Verification displays the reason and still requires another lab user. Editing the measured value recalculates its automatic flag and removes the old override. Verified/released values remain immutable; use a report amendment.

## Local verification and deployment

Run `npm run test:db`, `npm run test:edge`, `flutter analyze`, `flutter test --no-pub --reporter expanded`, and `flutter build web --release --no-pub`. Tests include synthetic PDF samples under ignored `build/print_samples`.

The last [documented staging deployment](../Documents/findings%20solutions/Done%20work/Deployment.md) reached 123. Rehearse the [upgrade](../supabase/RUN_ORDER.md) before replacing the connected build. The local suites use fictional data.

## Documents and print

The laboratory user opens Released Reports and selects Attach report. The visit, order and report version are fixed. The same account can reopen the upload on the same browser after a failed metadata request. Retry confirmation reuses the uploaded path and original request ID. An unavailable device store leaves recovery in the open dialog only.

After print authorization, select Open PDF, print from the new tab and close it. An audit event records the print request. Individual printers and browser cancellation require separate operational review.

## Database behavior

The [workflow reports](../Documents/findings%20solutions/Done%20work/README.md) describe the available screens, policy decisions and deployment status. The [earlier project review](PROJECT_REVIEW.md) documents the baseline.

- Staff roles: one role, receptionist+billing, or nurse+head_nurse. Doctor, lab and admin stand alone. Deactivation/deletion reports assignments, pending orders/tasks, critical alerts, ward leadership, handovers and appointments requiring reassignment. Historical staff references prevent deletion.
- Triage: `clinical.triage_priority(text)` is the single mapping: red/orange = emergency, yellow = urgent, green = routine. Recording triage updates queue priority atomically. A department nurse recording OPD/emergency observations becomes the encounter nurse if none is assigned.
- Admission: a doctor approves an OPD/emergency visit with a reason, expected ward type and urgency. These are saved on the child IPD encounter. Reception cannot create an IPD directly. Transfers to a different department are rejected; discharge and new admission are required. Same-department transfers clear a nurse lacking destination membership, so the receiving Head Nurse must assign a member.
- History in `clinical.encounter_history` records reasons and references for amendments, transfers, redirects and assignments. Assigned clinicians can read it. Administrator audit rows remain redacted. Corrections retain the original allergy, vital signs or medication outcome with the actor, timestamp and reason.
- Values: blood groups use A+/A-/B+/B-/AB+/AB-/O+/O-/unknown. Diagnosis payloads are lists of objects with text and kind (primary/secondary). Observations use degrees C, mmHg, bpm, percent, breaths/minute and kg, with positive finite checks and no invented normal ranges.
- Medication: a given outcome requires actual-dose confirmation; other outcomes require a reason. `recorded_at` is independent of scheduled/administered time. One outcome row is retained per item/occurrence. Entered-in-error records remain visible as corrections; they cannot be silently replaced. PRN scheduling is deferred.
- Billing: clinical contents are inaccessible to billing; `finance.unbilled_charges` provides only charge and identity fields. An unpaid void releases source claims for exactly one replacement invoice. Draft lines may be removed through `remove_invoice_line`; issued lines are immutable.
- Bed tariff uses the highest occupied rate per patient per Karachi day across transfers and readmissions. A reservation or an exact midnight release does not add another day. The current day is provisional. Billing uses **Bed Reconciliation** after midnight to open the winning admission and settle its final charge.
- Laboratory: each result stores its approved test definition. Amendments reuse it unless lab explicitly supplies `use_current_definition` and `definition_change_reason`. Critical reports route to all active department doctors if the ordering doctor is inactive. A doctor's acknowledgment resolves the report's escalation copies. The separate cron job runs each minute with a 15-minute threshold.
- Documents: lab uploads/read access is limited to lab-report documents linked to laboratory orders. The existing upload form selects an order and uses `encounter/lab/order-item/file`. Metadata requires an existing object and consistent encounter/order/result links. Clinicians follow encounter assignments. Upload without metadata remains inaccessible until reconciled; do not delete possibly committed files after an ambiguous network error.
- Doctors can set their availability, respond to consultations and book follow-ups for assigned patients. Emergency patient merge and PRN medication remain deferred.

See [the migration run order](../supabase/RUN_ORDER.md), [fix/test map](DATABASE_FIXES.md), and [manual concurrency checks](DATABASE_CONCURRENCY.md).
