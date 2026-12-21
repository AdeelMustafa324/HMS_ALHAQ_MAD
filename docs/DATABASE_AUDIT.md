# Database creation guide review and integrity audit

Reviewed: 15 December 2026 (Asia/Karachi).

Current status: the owner subsequently reports migrations 100-108 completed. Local checks have been rerun successfully. Read [PROJECT_REVIEW.md](PROJECT_REVIEW.md) for the current assessment. The hosted observations and pre-fix findings below are historical and were not rechecked after migration completion.

**Historical pre-fix audit (100-107).** The approved repairs are now in 100-108; see [the current F01-F22 fix/test map](DATABASE_FIXES.md), [local regression evidence](DATABASE_AUDIT_EVIDENCE.json), and [run order](../supabase/RUN_ORDER.md). The findings below preserve the original assessment and are not the current local database state. Hosted observations below belong to the earlier audit; this repair made no hosted connection.

**Original assessment:** The prepared database was not ready for deployment. Its organization is sensible, but the migration set omits all 72 foreign keys required by the original 28-table specification. Local reproductions also establish assignment bypasses, unsafe staff deletion, broken triage updates, and billing/care-transfer defects. These are findings about the local migration set, not proof of damage in the hosted project.

## Scope and evidence

Read the repository's `Al-Haq_HMS_Database_Migration_and_Role-Based_Redesign_Guide (1).docx`, the original `HMS_Staff_Only_Corrected.docx` in Downloads, the extracted [schema contract](schema_contract.json), all eight migrations 100–107, deployment notes, relevant Edge Functions and application forms/repositories, and the existing database tests.

Reviewed **31 application tables in seven schemas**: 28 original tables; `common.staff_messages` added in 100; `clinical.medication_schedules` and `hospital.nurse_ward_memberships` added in 106. Supabase-managed Auth and Storage tables are dependencies, not part of this count. The older `guide/` audit targets another project and the legacy schema; it must not be used as the current assessment.

Evidence labels used below:

- **Reproduced:** executed against a fresh, disposable PGlite database loaded with migrations 100–107. Findings A01–A14 and all missing FK names are saved in [DATABASE_AUDIT_EVIDENCE.json](DATABASE_AUDIT_EVIDENCE.json).
- **Static:** directly traced in SQL/code; the particular scenario has not been executed.
- **Decision gap:** current behavior is clear, but the intended hospital policy is not sufficiently specified.
- **Hosted observation:** read-only API metadata response; no hosted SQL or patient data was accessed.

The existing `npm run test:db` suite passes. Running `node scripts/audit_database.mjs` reruns that suite and reproduces 14 additional findings. Audit cases use transactions that are rolled back; the database is discarded afterward. At audit time this script asserted that defects existed. It has now been converted to fixed-behavior regressions and invokes the complete local suite; DATABASE_AUDIT_EVIDENCE.json now records those current results. It is not a production acceptance test.

## Hosted connection result

The supplied server key successfully accessed the project's REST metadata endpoint (HTTP 200). The default OpenAPI document advertised only `/`. A publishable-key request to that metadata endpoint returned HTTP 401, “Secret API key required”; that response alone does not establish that the publishable key is invalid for ordinary client requests.

All seven requests with `Accept-Profile: security/hospital/patient/clinical/laboratory/finance/common` returned HTTP 406, `PGRST106`, “Invalid schema”.

**Conclusion:** the hosted Data API does not currently accept the seven required custom schemas. This does not prove that their tables are absent internally. Their installed columns, constraints, policies, migration versions, row counts, Auth configuration, Storage behavior and scheduler remain unverified. A SQL Editor catalog export is needed to establish the installed database state.

The four supplied settings are saved in ignored `.env`, with escaped URL punctuation and trailing backslashes removed. The application marker is retained. An ignored `.env.flutter` contains only the URL, publishable key and `HMS_SCHEMA_VERSION=staff_v2`. README now uses that public-only file. Do not pass the server-secret `.env` to Flutter. This matches [Supabase's API-key guidance](https://supabase.com/docs/guides/getting-started/api-keys).

## Highest-priority defects

### F01 — All 72 original foreign keys are missing
**Critical deployment blocker. Reproduced: A01, A02, A03.**

[Migration 100](../supabase/migrations/100_new_schema_contract.sql) creates UUID columns without the `REFERENCES` clauses described in the source contract. Loading all eight migrations produces only ten application foreign keys: two for staff messages and eight for extension columns/tables. None of the 72 original relationships is enforced.

For example, `encounters.patient_id`, `invoices.encounter_id`, `lab_results.specimen_id`, `profiles.id → auth.users.id`, and `payment_allocations.payment_id` are ordinary UUID columns.

An authenticated receptionist successfully created an encounter for a nonexistent patient through the normal RPC. The resulting orphan disappears from inner-joined patient boards. This is not merely a risk from administrators running manual SQL.

[Migration 104](../supabase/migrations/104_staff_provisioning.sql) says RESTRICT foreign keys protect staff history, but those keys are absent. A newly created receptionist registered a patient, then `remove_unused_staff` successfully deleted the receptionist's profile while leaving the registration pointing at it. Some extension relationships may block particular deletions; that does not protect ordinary histories.

**Correction:** add all 72 contract FKs with the agreed RESTRICT behavior after finding and repairing existing orphans. Include the Auth link, all actors, composite payment references and self-links. Add explicit RPC existence checks for clear errors. Correct the setup guide's inaccurate claim that migration 100 already creates these FKs. Do not expose the API until the resulting catalog is verified.

### F02 — Mixed roles bypass clinical assignment
**High. Reproduced: A04.**

In [101, security.can_clinical](../supabase/migrations/101_access_and_integrity.sql), access is “has doctor/nurse role AND can_encounter”. But `can_encounter` grants receptionists and billing users all encounters. An account holding both nurse and receptionist therefore gets clinical access to unassigned encounters.

The local test cleared the nursing assignment, added receptionist to a nurse, and still read four clinical notes. Similar composition affects doctor/billing and other broad-access combinations. The role switcher does not constrain server-side permissions.

**Correction:** make clinical access check the actual doctor/nurse assignment, signed consultation grant, valid handover, or permitted emergency department directly. Keep administrative encounter visibility separate. Test allowed combinations of roles, including writes to open encounters, not only one role at a time.

### F03 — Billing receives unnecessary clinical contents
**High. Reproduced: A05.**

`security.can_order` grants billing access to every clinical order, including medication details and drafts. `can_item` inherits that permission. Released-result access then relies on `can_item`, so billing can read laboratory result values too.

The test returned two medication items and a laboratory value to a billing-only account.

**Correction:** expose a narrow billing projection containing patient/encounter identity, billable service, completion date, quantity and price. Remove billing from clinical-content helpers and test direct table access as well as screens.

### F04 — Triage does not update the queue or nurse assignment
**High. Reproduced: A06.**

The guide explicitly says triage updates encounter priority and assigns the nurse. `record_vitals` in [102](../supabase/migrations/102_workflow_commands.sql) only inserts a vital-sign row.

A nurse recorded red triage on an emergency encounter whose priority was routine. The encounter remained routine and `nurse_id` remained null. Queue ordering uses encounter priority, so entering triage does not make that patient move up the queue.

**Correction:** define the approved mapping between red/orange/yellow/green and routine/urgent/emergency, then update triage and encounter assignment atomically. Do not invent that clinical mapping. OPD triage also needs an explicit assignment path: the current Head Nurse assignment path requires an active bed allocation.

### F05 — Cross-department transfer can strand nursing assignment
**High. Reproduced: A13.**

Bed transfer accepts an available destination ward in another department, but leaves `encounters.department_id` unchanged. The extension clears a nurse who lacks destination membership. Assigning a new nurse then requires both membership of the destination ward and membership of the encounter's old department.

The test transferred a patient successfully, then rejected a valid destination nurse with “Choose an active nurse in this department.”

**Correction:** either block cross-department transfers or create an explicit clinical transfer that updates department, responsible clinician and nursing responsibility together. Define destination acceptance and maintain the history.

### F06 — Voiding an invoice permanently traps its source charges
**High. Reproduced: A07.**

The unbilled view in [103](../supabase/migrations/103_read_models_and_rpc.sql) excludes an order or bed-day source if any invoice item exists, even when its invoice is void. The unique source indexes in 100 also retain the void invoice's claim on the source. The consultation extension handles void invoices differently.

**Correction:** preserve the original invoice, but permit a controlled replacement invoice to claim a voided source. Enforce one active claim per source transactionally. Do not delete issued invoice lines. This is correction of an unpaid void invoice, not the deferred refund feature.

### F07 — Bed-day charging has an unresolved policy and loses occupancy timing
**High financial design gap. Reproduced: A08; further behavior traced statically.**

The unbilled view generates every calendar date from allocation start through end, inclusive, once per allocation. Two allocations on the same day therefore produce two full daily charges. The synthetic same-day transfer produced two charges of 100, totaling 200.

This may or may not match the hospital's intended tariff; the guide never chooses a transfer-day or midnight policy. Additionally, allocation starts at reservation time, while `occupy_bed` only changes status. There is no dedicated occupancy-start timestamp. A reserved allocation can be ended at discharge and included in charges.

**Correction:** decide reservation charging, occupied-start time, midnight cutoffs, transfer-day sharing and discharge-day treatment. Persist the timestamps needed for that policy and charge from them. Do not assume a calendar-day-per-allocation rule is approved.

### F08 — Required clinical reasons and assignment history are discarded
**High traceability gap. Reproduced: A09.**

The audit trigger intentionally redacts patient/clinical/lab/common values. Command audit rows also omit reasons for those schemas. Several actions require a reason without persisting it elsewhere: note amendments, bed transfers, queue redirects and nurse reassignment. FKs alone will not fix this.

A supplied note-amendment reason was absent from both the note and all audit changes. The audit stores a fingerprint, not recoverable text. Field-name lists also cannot reconstruct old doctor, nurse or bed assignments.

**Correction:** store reason, actor, timestamp and relevant before/after identifiers in restricted clinical history or event records. Provide administrators a redacted projection. Preserve sensitive history without exposing its text to administrators.

## Other confirmed defects and material gaps

| ID / priority | Finding and evidence | Required correction |
| --- | --- | --- |
| F09 / Medium | **Reproduced A10, A12.** Department status accepts arbitrary text through the admin RPC. Doctor availability and ward status similarly lack controlled-value checks. A held medication administration with NULL reason passes the table CHECK, although its RPC rejects a missing reason. | Enforce all agreed states and use explicit non-null tests for conditionally required fields. PostgreSQL CHECK accepts NULL as well as true; see [constraint documentation](https://www.postgresql.org/docs/18/ddl-constraints.html). Apply the same correction to specimen rejection reasons. |
| F10 / Medium | **Reproduced A14.** Patient registration ignores supplied `blood_group`; note saving ignores supplied `diagnosis_data`. Columns exist but the normal workflow never saves them. | Implement typed forms and writes, or explicitly defer them. Avoid accepting a payload and silently dropping its fields. |
| F11 / Medium | **Reproduced A11.** A lab-only account can read lab-report document metadata through RLS but cannot access the corresponding Storage object. Storage requires `can_clinical`. The attach-document command also requires clinical access. | Define one document authorization rule covering metadata, upload and signed-URL generation. Limit laboratory access to appropriate released reports. |
| F12 / High | **Static.** Critical release notifies only `ordered_by`. Deactivation/deletion or changed clinical responsibility can leave that recipient unable to act. Escalation is a function only; no cron job is installed. Lab escalation notifications remain independently unacknowledged even after the doctor acknowledges the original. | Validate and monitor scheduling; define fallback clinician ownership, escalation resolution and what acknowledgment of a copy means. Preserve each actor's acknowledgment without leaving resolved alerts permanently pending. |
| F13 / Medium | **Static.** Lab components and limits live in one mutable `services.test_config`. Values snapshot display units/ranges, but a report has no immutable config-version reference. An amendment after configuration changes is entered against today's components/limits. | Introduce approved immutable configuration versions or snapshots linked to each report; explicitly decide amendment behavior when the catalog changes. Retain approval provenance and finite-value/type validation. |
| F14 / Medium | **Static.** No ordinary correction/status-change workflow exists for an erroneous allergy, vital-sign record or medication outcome. Active allergies permanently block changing status to none_known, and there is no controlled way to mark an erroneous allergen inactive. | Add linked corrections or entered-in-error transitions with reasons and timestamps; retain originals. Do not implement silent overwrites. |
| F15 / Medium | **Static.** Room-to-ward, ward-to-department and bed-to-room setup edits can change how historical allocations are interpreted. Only directly editing a currently allocated bed has an occupancy guard. | Restrict structural reparenting when referenced, or model effective-dated location history. Do not rewrite historical ward context through a catalog edit. |
| F16 / Medium | **Static.** Medication outcomes accept missing actual dose, and held/refused/missed rows have no dedicated recorded-at timestamp. The timeline falls back to scheduled time. No unique `(order_item_id,scheduled_at)` constraint exists, although the normal RPC serializes and checks duplicates. | Define required actual-dose confirmation; store event/recorded times separately; add the occurrence uniqueness constraint. Fixed-interval scheduling still needs explicit handling if PRN or variable schedules enter scope. |
| F17 / Medium | **Static.** Clinical order headers are never advanced to in_progress/completed when their items finish. The schema supports these states but normal task/report completion changes only items. | Choose whether header status is derived or maintained. Update it consistently when all eligible items finish; preserve cancellation semantics. |
| F18 / Medium | **Static.** Review actions accept arbitrary text and any followup_owner UUID. There is no follow-up task lifecycle or notification to that owner. Consult requests can be created and read but have no dedicated accept/reply/done workflow. | Validate active assignees and supported review actions; model or explicitly defer task completion and consultation outcomes. A notification alone is not a task state. |
| F19 / Medium | **Static.** Document metadata checks the encounter path prefix but not object existence; linked order/result fields and release lifecycle are not populated. Upload and metadata insertion are separate, with manual reconciliation after partial failure. | Add staged uploads/finalization or a reconciliation workflow, object/link checks, unique file references and release rules. |
| F20 / Medium | **Static.** Relationship indexes are sparse, while RLS repeatedly joins encounters, orders, notes and allocations. Generic search serializes entire rows and performs substring scans. MR generation scans the current year's identifiers under a global annual lock. | Add measured indexes on common FK/filter paths; use typed indexed search and a locked year counter for scale. Review query plans with representative data. PostgreSQL does not automatically index the referencing side of a foreign key. |
| F21 / Medium | **Static concurrency concern.** Original clinical commands lock encounter then order; extension commands can lock order then encounter. Transfer takes allocation then encounter, while related membership operations use other lock orders. | Establish one lock order and retry behavior; verify with real concurrent PostgreSQL sessions. PGlite's sequential tests cannot prove these paths deadlock-free. |
| F22 / Medium | **Static.** State/timestamp coherence and cross-link checks are incomplete: appointment/parent patient agreement, same-order specimen/result linkage, amendment ancestry, encounter/document linkage, and valid invoice source combinations rely on partial command logic rather than full database enforcement. | Add FK/composite constraints and targeted triggers/controlled RPC validation. Do not try to enforce cross-table invariants with a row-only CHECK. Add negative tests for each relationship. |

F13–F22 are not claims that every associated bad state was reproduced. Their evidence is the SQL definitions and missing workflow paths. Performance and concurrency severity must be reassessed with live query plans and concurrent sessions.

## Table-by-table review

**All original FK columns listed in the schema contract are missing their FK constraints in the migration set.** That shared defect applies to every original table that declares an outgoing relationship. The rows below describe additional findings and the main correction needed. A schema's presence does not imply all of its workflows are complete.

| # | Table | Logical or missing elements beyond the common FK defect |
| --- | --- | --- |
| 1 | `security.profiles` | Auth identity is not enforced; role/doctor record consistency is only partially checked. Deactivation can leave active clinical assignments and critical-alert ownership without a working staff member. Define reassignment before deactivation, and reject invalid role arrays. |
| 2 | `security.doctors` | Availability has no CHECK; removing doctor role can leave its credential row. The guide's doctor-controlled availability toggle has no doctor-authorized update path: the dispatcher requires admin. |
| 3 | `security.audit_logs` | Clinical values/reasons are discarded rather than retained under stricter access. Staff deletion protection is absent. Payment-allocation keys identify only payment_id, not both parts of the composite key. Idempotency records share this table, so future retention/purge must not silently allow old commands to replay. |
| 4 | `hospital.departments` | Status can be arbitrary; inactive departments are not consistently rejected when creating services/encounters. Define the effects of disabling a department with active care. |
| 5 | `hospital.services` | Approved lab configuration is mutable and unversioned. Appointment service compatibility is unchecked. Only two price decimals are validated in RPCs; numeric safety must also cover direct imports. Price snapshot at charge-addition matches the guide. |
| 6 | `hospital.wards` | Missing status CHECK and structural history rules. Changing department/head nurse can invalidate existing nursing membership. No required go-live coverage check for every active ward's head nurse. |
| 7 | `hospital.rooms` | Daily rate is snapshotted correctly on allocation. Reparenting rooms can silently move active and historical allocations between wards. Define category values and safe edit rules. |
| 8 | `hospital.beds` | Active occupancy uniqueness and maintenance state checks exist. Direct bed edits guard active allocation, but changing parent room/ward bypasses that structural guard. History still resolves through today's hierarchy. |
| 9 | `patient.patients` | CNIC uniqueness/format is implemented. `blood_group` is unwritten by RPC. No duplicate/unknown-patient merge workflow or explicit identity-reconciliation state. Names/phones alone cannot establish duplicate identity. |
| 10 | `patient.patient_allergies` | No recorded_at, corrected_at, reason or linked correction; no normal status-update action. A mistaken active allergy cannot be resolved in the app. Cross-row allergy summary consistency is only partially handled by commands. |
| 11 | `patient.appointments` | Per-doctor overlap locking exists. Missing active consultation-service/department checks; no reschedule or standalone scheduled-appointment no-show command. The guide promises doctor follow-up booking, but booking currently requires receptionist. |
| 12 | `patient.encounters` | Orphan patients accepted; parent/appointment consistency not comprehensively enforced. No triage-to-priority update, no ordinary OPD nursing assignment path, and cross-department transfer leaves old department. Queue fields/timestamps can be inconsistent through privileged writes. |
| 13 | `patient.bed_allocations` | One active bed per encounter and one active allocation per bed are protected. No occupied_at or dedicated transfer-reason field; historical range overlaps are not constrained. Reservation/transfer/discharge tariff policy is incomplete. |
| 14 | `clinical.clinical_notes` | Signed content is protected and previous_note_id exists. Diagnosis JSON is ignored; amendment reason is lost; consult lifecycle is incomplete. Add ancestry consistency and restricted correction provenance. |
| 15 | `clinical.vital_signs` | No correction linkage, separate observation versus entry timestamp, or unit contract. Empty observations and unvalidated triage values are possible. Record vitals without inventing clinical “normal” limits; agree units and permitted values with the hospital. |
| 16 | `clinical.clinical_orders` | Extension adds amendment/stop provenance. Header completion is not maintained; reviewer_id is unused; mixed-role access can broaden who creates orders. Lock order differs between old and new dispatchers. |
| 17 | `clinical.clinical_order_items` | Signed fields are protected from normal edits. No general positive/finite quantity constraint or comprehensive type-specific required-field checks at table level. Draft item removal is absent; billing can read medication instructions. |
| 18 | `clinical.medication_administrations` | RPC checks prescribed occurrence and duplicate outcome. Missing unique occurrence constraint, conditional non-null reason check, actual-dose requirement, recorded_at and correction linkage. |
| 19 | `laboratory.lab_specimens` | Collection/receipt/rejection commands exist. Rejection CHECK permits NULL; no unique live-specimen constraint despite RPC locking. Specimen type/barcode lifecycle and order linkage need database validation. One specimen per item is a limitation if shared samples/panels are needed. |
| 20 | `laboratory.lab_results` | Separate verifier and released immutability are implemented. Add specimen/order consistency, previous-version consistency, immutable test-config identity and explicit releasing actor. Verify/release timestamp ordering is not enforced. |
| 21 | `laboratory.lab_result_values` | Unique components and versioned result values exist; override provenance is added in 106. Billing can read values. Original flag domain is not CHECK constrained; config snapshots omit complete numeric-threshold/version provenance. |
| 22 | `finance.invoices` | Issued invoices are guarded; payment totals are derived. No draft cancellation/removal workflow, explicit replacement link or void timestamp/actor columns. Unpaid voids strand source charges. Paid reversal/refunds are explicitly deferred. |
| 23 | `finance.invoice_items` | Positive quantity, rounded line amounts, discount bound and zero tax exist. Add source exclusivity/consistency and a replacement-safe uniqueness design. No app workflow removes an accidentally added draft line. |
| 24 | `finance.payments` | Cash, positive exact-decimal input and automatic advance allocation exist. No FK to patient or cashier, and no dedicated table immutability trigger. App clients have no direct write grant; privileged import/repair paths still need rules. |
| 25 | `finance.payment_allocations` | Normal RPCs lock patient/receipt/invoice and prevent cross-patient or excessive allocation. Database FKs and broader enforcement are missing. Composite-key audit identification is incomplete; created_at/allocated_by are absent. |
| 26 | `common.notifications` | Recipient-only reads and separate read/ack timestamps exist. Critical scheduling is not installed; inactive-recipient fallback and escalation resolution are missing. Event identity/deduplication must remain stable across retries. |
| 27 | `common.diagnostic_reviews` | Version-specific review is modeled. Follow-up ownership lacks active-user checks, task notification/due/completion state. Repeat reviews are allowed; decide whether they are an event history or one review per doctor/version. |
| 28 | `common.patient_documents` | Private storage and short signed URLs exist. Lab metadata/file rules disagree; object existence, linked-order/result consistency, release state and upload reconciliation need completion. |
| 29 | `common.staff_messages` | Both staff FKs, length validation and participant-only reads are implemented. No threading/attachments are required by the accepted scope. Retention must account for referenced staff; message read events currently lose contents in audit by design. |
| 30 | `clinical.medication_schedules` | Both FKs and interval/end constraints exist; signed schedules are guarded. Fixed intervals only; no PRN or changing-dose interpretation. Record schedule edit provenance in restricted history and define how an existing order becomes complete after its last occurrence. |
| 31 | `hospital.nurse_ward_memberships` | All three FKs, uniqueness and status CHECK exist. Current-state updates do not provide effective-dated memberships. Ward/staff department changes can invalidate memberships; assignment-removal concurrency needs testing. |

## Missing or contradictory requirements in the guide itself

These require explicit design decisions rather than blindly adding tables.

1. **Payment authority conflicts.** Section 3 says receptionist records cash; section 7.6 says Receptionist or Billing. Current code enforces receptionist-only collection. Keep one agreed rule in the guide and tests.
2. **Direct IPD creation conflicts with approved admission.** Start Visit describes IPD as a selectable type, while the admission flow requires a doctor-approved child encounter. Code correctly requires the latter. Correct the guide's Start Visit description.
3. **Bed tariff is unspecified.** The guide gives a daily rate without deciding reservation billing, transfer days, midnight or discharge cutoffs. The current inclusive date expansion is an implementation assumption.
4. **Triage domains differ.** Four triage colors and three encounter priorities have no approved mapping. The promised “save updates priority” behavior cannot be implemented responsibly without that rule.
5. **Admission-request fields are not modeled.** Reason, expected ward type and urgency are described in the UI, but dedicated fields/history are absent. Do not silently discard them or hide them in an administrator-visible audit payload.
6. **Consult acceptance/reply/completion and follow-up action ownership are incomplete.** accepted_at alone is not a complete consult task lifecycle; diagnostic_reviews alone does not model a follow-up work queue.
7. **Emergency identity reconciliation is missing.** Placeholder registration is supported, but there is no controlled merge into an existing MR record if the person is later identified as an existing patient.
8. **Single encounter nurse is a deliberate limitation.** It models one current assignee, not a full care team or effective-dated staffing history. Handover/reassignment history must remain recoverable.
9. **Structured diagnoses and clinical units need a contract.** diagnosis_data is arbitrary JSON without an agreed schema; temperature/BP/SpO2 units and observation-time rules are not specified.
10. **Catalog approval and result amendment need stable version semantics.** Define whether an amended report preserves the original test definition, and how superseded reports are labeled and notified.
11. **The contract is outdated for extensions.** schema_contract.json still lists the original 28 tables and omits username, staff messages, order stop/amendment fields, override provenance, schedules and memberships. It cannot validate the final schema alone.
12. **Scope exclusions are intentional.** Insurance, pharmacy/inventory, refunds, expenses, radiology, operation theatre, rosters, fluid balance and patient login are explicitly deferred. Their absence is not an accidental missing-table defect.

The original guide also contains old phase-stop/kickoff instructions. They are historical project guidance, not evidence that the current implementation was validated or deployed.

## What is already sound

The seven-schema division separates setup, patient identity, clinical work, laboratory, finance and shared communications. Clinical records derive patient identity through the encounter/order chain, which avoids unnecessary duplicate patient IDs.

There are useful safeguards: RLS is enabled, ordinary application tables are SELECT-only, mutations use reviewed command gateways, active/password gates are checked server-side, tokens use transactional locking plus uniqueness, active bed occupancy is unique, signed records have guards, laboratory verification requires a different user, prices are snapshotted, payment allocation has transactional checks, retries have fingerprints, and documents are stored privately.

Those mechanisms need the missing relationships and negative tests. Their existence does not cancel the reproduced defects.

## Correction sequence and acceptance

1. **Reconcile the installed catalog first.** Use the read-only [catalog review SQL](DATABASE_CATALOG_REVIEW.sql) in the intended new project's SQL Editor. Compare it with the source contract plus extensions. Preserve results and take a restore-tested backup before any actual schema change.
2. **Repair referential integrity.** Draft an incremental migration for the 72 original FKs, detect orphans, fix invalid data through reviewed mappings, then validate every constraint. Add role/actor/link consistency rules and missing indexes.
3. **Repair authorization.** Separate clinical assignment from reception/billing visibility, narrow billing projections and align document metadata/Storage permissions. Test mixed-role accounts through direct SQL/REST.
4. **Repair care transitions.** Implement approved triage priority/assignment updates, cross-department transfer behavior, deactivation reassignment and restricted history/reasons.
5. **Repair financial transitions.** Define bed-day policy, preserve occupancy timing, implement unpaid-void replacement charging and draft invoice correction. Keep refunds out of scope unless explicitly added.
6. **Complete field and correction workflows.** Blood group, structured diagnosis, allergies, vital/MAR corrections, consult follow-up and approved test-version references must be implemented or clearly deferred.
7. **Validate real services and concurrency.** Run separate PostgreSQL sessions for token/bed/payment conflicts, order stop versus collection/administration, membership changes versus assignment, and amendment/configuration races. Validate actual Auth, PostgREST grants, Storage signed URLs, cron execution and reconnects.
8. **Expose the schemas only after permissions are verified.** Migrations 101 and 106 are not blindly replayable; existing policies are not automatically reconciled, and 106 renames the old dispatcher. Use an incremental reviewed migration when any earlier draft is already installed.

Minimum regression expectations: nonexistent references fail; historical staff cannot be deleted; mixed-role users cannot read/write unassigned clinical content; billing sees charge data only; triage updates the approved queue priority; transfers retain valid nursing ownership; unpaid void charges can be rebilled exactly once; transfer/reservation charges match the chosen tariff; mandatory reasons remain recoverable by authorized reviewers; lab document access matches metadata; every required saved field round-trips; scheduler and critical ownership are observable.

No application migrations, hosted schema changes, staff creation, deployment or repository commit were performed by this audit. Changes are limited to local environment configuration/run documentation, this review, catalog diagnostics, and the local reproduction script/evidence.
