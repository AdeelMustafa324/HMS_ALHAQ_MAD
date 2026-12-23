[All findings](README.md) / [Retest plan](11-retest-plan.md)

# Database findings and proposed solutions

The 23 December 2026 staging review recorded **11 observations**. They overlap with the workflow register. Use the linked issue IDs for priority and implementation ownership. The counts describe synthetic staging data and do not establish how often a defect occurs in clinical use.

## Scope and interpretation

| Check | Audit result |
| --- | --- |
| Contract coverage | 32 of 33 tables, 309 columns and 1,788 rows. Access to `patient.mr_counters` was denied. |
| Content scan | 5,458 non-null text cells and 1,176 structured cells yielded 15,490 string values, including nested values. |
| SQL-like values | Zero recognizable query or default-expression matches in the scanned values. The originally reported screen remains unidentified. |
| Relationships | 1,895 populated references matched their parents. Of 88 checked relationships, 13 had no populated child references. The link from `security.profiles.id` to `auth.users.id` was outside the scan. |
| Business checks | 66 initial and 4 targeted checks. Nine had no eligible rows. An empty result set cannot establish that the workflow works. |
| Snapshot limitation | Paged API reads at 14:54 Karachi time and targeted reads at 15:06 did not share a single transaction. Production and the installed function definitions were outside this review. |

### Investigating a cell that looks like SQL

1. Capture the project, schema, table, field and whether the text appeared in a data grid, default definition, generated view or application screen. Use a fictional record and retain only a redacted example.
2. Compare that field with the value returned by an authorized read of the same row. The [local contract](../../docs/schema_contract.json) contains 47 defaulted columns. A default such as `gen_random_uuid()` describes how a value is generated.
3. For a JSON field, check its expected structure. Test definitions, audit changes and source claim keys serve different purposes. Render only approved staff-facing fields.
4. If a literal query is confirmed in a business field, trace the form payload, command and import path. Correct the writer first. Preserve original values and validate a narrowly scoped repair on a copy before considering any data change. Never execute the stored text.

### What the snapshot could not reveal

The staging recheck found **zero repeated patients among 12 active admissions and 12 active bed allocations**. Local scenario Q14 still allowed two stays and two occupied beds for one patient. See [F29](03-admissions-and-beds.md#f29). Similarly, no staged encounter linked to an appointment, so [F07](01-reception-and-queue.md#f07), [F08](01-reception-and-queue.md#f08) require dedicated test cases.

## Observation index

| ID | Subject | Related workflow |
| --- | --- | --- |
| [D01](#d01) | Invoice and receipt references | [U03](07-billing.md#u03) |
| [D02](#d02) | Document paths on staff screens | [U02](08-identity-and-data-display.md#u02) |
| [D03](#d03) | Report release and document dates | [U02](08-identity-and-data-display.md#u02), [F19](05-laboratory.md#f19) |
| [D04](#d04) | Completed visits without notes | [F10](02-clinical-visits.md#f10) |
| [D05](#d05) | Follow-up without a later booking | [F17](02-clinical-visits.md#f17) |
| [D06](#d06) | Unread notices and completed work | [F16](06-notifications.md#f16) |
| [D07](#d07) | Reservation awaiting a nurse | [F14](03-admissions-and-beds.md#f14) |
| [D08](#d08) | Missing laboratory reference text | [F01](05-laboratory.md#f01), [F19](05-laboratory.md#f19) |
| [D09](#d09) | Procedure catalog coverage | [F27](07-billing.md#f27) |
| [D10](#d10) | Reported allergy without a detail record | [F31](02-clinical-visits.md#f31) |
| [D11](#d11) | Scheduled bookings past their end time | [F28](01-reception-and-queue.md#f28), [F12](01-reception-and-queue.md#f12) |

## D01

**Invoice and receipt references** · Display defect · [U03](07-billing.md#u03)

**Location** · `finance.invoices.invoice_number` and `finance.payments.receipt_number`

**Observation**

30 of 30 invoice and 23 of 23 receipt identifiers matched their full row IDs after removing hyphens, converting to uppercase and adding INV- or RCPT-. These are 36 and 37 characters.

**Proposed solution**

Generate unique business numbers independently of row keys. Keep issued references searchable as aliases. Preserve existing primary keys, allocations and document links.

**Acceptance test**

Compare newly issued references with the normalized row ID and check for collisions. Confirm historical receipts can still be located, displayed and reconciled.

## D02

**Document paths on staff screens** · Presentation · [U02](08-identity-and-data-display.md#u02)

**Location** · `common.patient_documents.file_path`

**Observation**

7 of 7 stored paths include an internal key. Structure is expected for private storage. The local details page displayed the whole path by default.

**Proposed solution**

Keep the object path in storage metadata. Exclude it from the staff details field list and use a title, test and version. Leave the private file resolution mechanism intact.

**Acceptance test**

Compare file access before and after the change for authorized and unrelated users. Inspect the details panel for path fragments, including text available to copy.

## D03

**Report release and document dates** · Meaning of dates · [U02](08-identity-and-data-display.md#u02), [F19](05-laboratory.md#f19)

**Location** · `common.patient_documents.released_at` and `laboratory.lab_results.released_at`

**Observation**

All 7 documents linked to released results lacked their own release time. The file detail shows “Not recorded”. Document upload and result release can be distinct events.

**Proposed solution**

Display the linked result’s release timestamp as Report released and the upload timestamp as Document uploaded. Show a separate document release time only if that event exists. Define its meaning before considering a backfill.

**Acceptance test**

Use a report released on one day and uploaded on another. Check both times and verify a missing document event does not suggest the report is unreleased.

## D04

**Completed visits without notes** · Documentation review · [F10](02-clinical-visits.md#f10)

**Location** · `patient.encounters` and `clinical.clinical_notes`

**Observation**

2 of 31 completed outpatient or emergency visits had no note of any kind. Neither had an issued invoice. All 3 discharged admissions had signed summaries.

**Proposed solution**

Check the two encounter histories with the clinical owner. Classify approved exceptions separately. Guard future completion against unresolved drafts and define an audited late-entry route. Never generate placeholder clinical notes.

**Acceptance test**

Compare completed outpatient and emergency visits with note authors, signature status and closure exceptions. Every exception should have an accountable decision and retained history.

## D05

**Follow-up without a later booking** · Follow-up review · [F17](02-clinical-visits.md#f17)

**Location** · `patient.encounters.disposition` and `patient.appointments`

**Observation**

8 of 8 completed visits marked `follow_up` had no later appointment in this table. A booking may be external or intentionally pending.

**Proposed solution**

Track the next step through a linked booking or a work item. Let staff record deferred, external or declined arrangements. Reconcile the eight staging examples before deciding which need action.

**Acceptance test**

Trace each follow-up to its disposition. A later appointment for another purpose must not silently close the request.

## D06

**Unread notices and completed work** · Task status · [F16](06-notifications.md#f16)

**Location** · `common.notifications` and `patient.bed_allocations`

**Observation**

25 of 26 unread admission notices concerned a visit with an allocation in its history. Counts are notifications, potentially several per patient. Unread is distinct from outstanding.

**Proposed solution**

Derive task state from the current admission and bed allocation. Keep read status personal to each recipient. Distinguish a historical allocation from an active bed.

**Acceptance test**

Group by encounter before counting outstanding admissions. Test multiple recipients, transfers, cancelled reservations and discharge. Avoid counting one patient twice.

## D07

**Reservation awaiting a nurse** · Ward review · [F14](03-admissions-and-beds.md#f14)

**Location** · `patient.encounters.nurse_id` and `patient.bed_allocations.status`

**Observation**

1 of 12 admitted visits had no assigned nurse. Its bed was reserved. Zero occupied beds lacked a nurse in this snapshot.

**Proposed solution**

List reserved and occupied cases separately on the receiving ward. Agree when the nurse assignment becomes due. Preserve visibility for the head nurse when the current assignment is cleared.

**Acceptance test**

Check all active stays against active ward membership, then exercise reservation, occupancy and transfer. Verify the outstanding assignment is visible until resolved.

## D08

**Missing laboratory reference text** · Configuration review · [F01](05-laboratory.md#f01), [F19](05-laboratory.md#f19)

**Location** · `laboratory.lab_result_values.reference_range`

**Observation**

11 of 12 value rows lacked reference-range text. This check did not evaluate numeric limits, the applicability of ranges or clinical correctness.

**Proposed solution**

Have the laboratory owner review the approved definition snapshot, numeric limits, units and applicability for each component. Display an explicit unavailable or inapplicable state where appropriate. Never infer reference ranges from examples.

**Acceptance test**

Test text-only and numeric definitions, missing fields and an amended report. Preserve the originally released definition and flag history.

## D09

**Procedure catalog coverage** · Feature coverage · [F27](07-billing.md#f27)

**Location** · `hospital.services.type` and `finance.invoice_items.service_id`

**Observation**

4 of 20 active services were procedures. None of the 30 lines linked to a procedure. The active order form only exposes the service selector on lab items.

**Proposed solution**

Confirm whether the four active entries are intended for ordering. For supported procedures, connect authorized performance and charge capture. Mark unsupported entries as unavailable to order.

**Acceptance test**

Trace a procedure through completion and billing. Ensure there is a single active claim for completed work, none for cancelled work and no need to classify a procedure as a lab test.

## D10

**Reported allergy without a detail record** · Allergy completeness · [F31](02-clinical-visits.md#f31)

**Location** · `patient.patients.allergy_status` and `patient.patient_allergies.status`

**Observation**

1 of 4 patients marked known had no active allergy detail. This is the opposite direction to the original check, which found no active allergy hidden by an unknown or negative flag.

**Proposed solution**

Keep the warning visible. Request clinical confirmation and distinguish a reported allergy awaiting details from a fully recorded reaction. Do not change a positive flag to a negative one through automatic cleanup.

**Acceptance test**

Check both directions. Active details must have a visible warning. A positive flag without active details must have a visible pending review or documented resolution.

## D11

**Scheduled bookings past their end time** · Appointment status · [F28](01-reception-and-queue.md#f28), [F12](01-reception-and-queue.md#f12)

**Location** · `patient.appointments.status` and `patient.appointments.end_at`

**Observation**

10 of 20 scheduled appointments were already past their end time at 15:06 Karachi time. This does not prove any patient attended or missed the appointment.

**Proposed solution**

Add a shift-end review queue for expired bookings. Offer recorded outcomes for attendance, missed arrival, cancellation or rescheduling. Keep the original booking linked to a replacement.

**Acceptance test**

Compare the end time with the server clock and display Karachi time. Refresh after each decision. A missed visit must not create an attendance token or charge.

## Evidence

The audit folder contains `Database report.html`, `Recheck/Staging aggregates.json` and `Recheck/Targeted checks.json`. Use the [retest plan](11-retest-plan.md) to compare these observations with local command scenarios. No hosted changes were made while preparing these notes.
