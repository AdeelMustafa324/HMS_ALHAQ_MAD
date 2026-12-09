# HMS implementation checklist

Updated 7 December 2026 from all 12 numbered guide files, the decisions in
`../answers`, and the current Flutter and SQL sources. A checked box means the
change exists in this checkout. Hosted deployment and role-based acceptance
testing are tracked separately below.

## Registration and admission

- [x] **DB-001** — Migration 015 ties the admission patient to the encounter
  patient with a composite foreign key. The database also rejects a later
  change that would split that relationship.
- [x] **DB-002, DB-015** — Store known CNIC/B-Form and doctor CNIC values
  as 13 digits. Show dashed IDs in patient lookup and the doctor registry.
  Patients can omit CNIC and mobile. A generated flag identifies missing CNICs.
  Normalize mobile numbers to +923XXXXXXXXX. Use the MR number to find a
  patient whose identity document is unavailable.
- [x] **WF-001, WF-003** — Migration 016 registers the patient and encounter
  together. Inpatient registration prompts for an available bed, creates the
  admission at its current daily rate, and reserves the bed in the transaction.
  An occupied bed rolls back the registration. Retrying the same submission
  from the open form returns its receipt. Reception sees the MR and OPD token.
- [ ] **DB-003** — Tokens now grow through T-10000. Confirm the annual
  numbering example in Q2, including whether it applies to MR numbers,
  visit tokens or both. Implement the agreed scope, caller-supplied token
  rules and MR collision retry. Preserve existing printed identifiers.
- [x] **DB-004 (deletion guard)** — Migration 015 blocks encounter deletion when
  linked clinical, document or financial history exists. The existing
  cancelled encounter status remains available. Define the wider retention
  period and attributable void/archive workflow with hospital operations.
- [ ] **DB-005** — Q4 selects staff deletion with anonymized historical rows.
  Inventory all staff references, including required actor columns and Auth
  cascades. Define attribution and audit retention, then migrate and test
  deletion of a history-bearing staff member.
- [x] **MISM-003, DB-007 (admission closure)** — Cancellation has a dedicated
  timestamp and actor. Closing an admitted inpatient visit releases the bed;
  discharge generates its fee, cancellation does not. Review other lifecycle
  transitions and legacy encounter statuses.
- [ ] **DB-006** — Readmission cardinality in Q6 still needs confirmation.
- [x] **DB-009** — Changes to ward type validate existing room and bed capacity.
- [ ] **DB-014** — Multiple-doctor care-team assignment and its permissions remain open.
- [x] **WF-002** — The server returns the current Karachi-day OPD/emergency queue
  with patient name and MR. The screen resubscribes at midnight and on retry.
- [x] **MISM-002** — Reception bed availability is read-only. The registration
  action allocates a bed through the admission workflow.

## Laboratory, audit and document access

- [x] **SEC-001** — Migration 017 preserves the approved shared lab queue.
  Lab staff save through the result RPC, which validates the parameter,
  locks the order, records the actor and closes result entry on completion.
  Two synthetic lab accounts exercised submission and acknowledgement locally.
- [x] **WF-006, WF-007** — The checkout already excludes cancelled orders from
  result entry and supports critical-alert acknowledgement. Verify the actor,
  timestamp and duplicate acknowledgement behavior with hosted lab accounts.
- [ ] **DB-008, FTR-002** — Migration 019 rejects non-finite triage measurements. Add versioned,
  clinician-approved units, vital-sign limits and lab reference/critical
  ranges. Define Admin and Lab Admin permissions for settings and lab users.
  Clinical owners supply the ranges and applicability.
- [x] **DB-011 (coverage)** — Migration 017 audits assignments, nursing, fluid
  and medication events, clinical requests, consultant decisions/documents,
  doctor-private records and shifts. It supports the doctor_id primary key.
  Before/after value retention still requires a hospital privacy decision.
- [x] **MISM-001** — Migration 015 permits active receptionists to read their
  own print history. Local role tests cover another user's prints and a
  disabled account.
- [x] **WF-009 (lab reports)** — Successful print/share callbacks record the lab
  order, patient, encounter, staff, output type and server time. Retrying a failed
  audit write reuses its event key. Native printer/share-sheet behavior still
  needs device verification.

## Billing and insurance

- [x] **DB-010, WF-004** — Migration 018 locks the invoice during collection,
  accepts partial payments and separate refunds, and derives status from net
  receipts. Corrections cannot overwrite settled amounts. Rehearse simultaneous
  sessions on hosted PostgreSQL before rollout.
- [x] **DB-013, WF-010** — Configured consultation, laboratory, procedure and
  bed-stay charges have typed source references. Reception can add a manual
  medicine/service line before settlement. Review unpriced and historical
  services before rollout. No price or clinical range is seeded.
- [x] **Q10** — Hide the insurance navigation in Reception and Admin.
- [ ] **WF-005, WF-008, WF-011, DB-012** — Deferred while insurance is hidden.
  Before enabling it, define a private claim bucket/object contract, document
  upload and review with server-recorded verifier/time, coverage rules and
  reconciliation of insurer and patient shares. Validate storage references
  and document how polymorphic audit references survive archival.

## Staff, clinical operations and quality

- [x] **SEC-002, SEC-003** — The checkout already uses a one-time bootstrap
  password and an eight-character minimum for create, reset and self-change.
- [ ] **FTR-001, FTR-003, FTR-004** — After the Nurse and Medical Officer
  feature list is agreed, implement transfers, handovers, ward rounds and
  encounter-linked doctor messages with role checks, timestamps and history.
  Add referral and follow-up scheduling, cancellation and reminder rules.
- [ ] **QUA-003, FTR-005** — Design connection-loss recovery across screens.
  Registration handles replay within the open form. Durable recovery after an
  app restart and offline clinical work still need a design.
- [ ] **QUA-001** — Measure encounter, lab, invoice, document and staff joins
  with representative test data. Add FK/query indexes where plans justify them.
- [x] **MISM-004, DOC-001, DOC-002** — The setup key matches the app. The SQL
  Editor instructions, root README and project reference cover the sequence
  through 020, clinical roles, registration and shared lab permissions.
- [ ] **QUA-002** — Run the full migrated test-project rehearsal with separate
  role accounts, Auth/Edge Functions, PostgREST, Realtime, Storage and a
  browser session. Local Flutter and PostgreSQL results are recorded below.

## Test and rollout record

1. The baseline Flutter suite passed all nine tests. `flutter test --no-pub`
   passed all 14 after adding the identity cases. `flutter analyze --no-pub`
   reported no issues. `flutter build web --no-pub` produced the release build.
2. Migrations 001–020, [the registration regression](registration_test.sql) and
   [the laboratory regression](laboratory_test.sql) ran on disposable local
   PostgreSQL (PGlite) with synthetic Auth and Storage
   schemas. The regression switches to the authenticated database role for
   receptionist operations. It covers missing IDs, token rollover, repeat
   submission, admission and bed occupancy, failed-transaction rollback,
   wrong-patient rejection, clinical history retention and own-print access.
   A separate legacy-data rehearsal verified canonicalization, rejection of
   malformed/duplicate IDs and full migration rollback. The lab test covered
   shared result submission, rejection of direct writes and mismatched parameters,
   duplicate acknowledgement and audit attribution.
3. For the hosted test project, follow Q17. Run
   [the read-only diagnostics](../11_DIAGNOSTIC_SQL.txt), review existing
   identifiers, phones and admission mismatches, then apply 015–020 one at
   a time via SQL Editor. Existing duplicates or unsupported formats abort
   015 for review. Run the SQL regression only on a disposable database.
4. Run `npm run test:db` after `npm ci` to recreate the in-memory database.
   The billing, registration, lab, reception and inpatient SQL suites use
   synthetic fixtures. The inpatient test covers ward setup, nurse bed ranges,
   nursing notes and fluid charting, Head Nurse lab requests, Medical Officer
   approval, consultant isolation, bed release, discharge invoicing and payment.
   The cashier widget is tested at 360 and 1280 pixels; the admin layout at
   390, 1024 and 1440 pixels.
   The inpatient test also exercises consultant notes, prescriptions and an
   assigned nurse recording medication administration. The runner plans all
   26 SQL diagnostics against the migrated schema. On Node 24 or newer,
   `npm run test:edge` exercises all five Edge Function handlers with mocked
   Supabase HTTP, including method checks, missing sessions, role checks
   on admin routes, password boundaries and successful account operations.
5. Hosted Supabase Auth, bearer tokens, Edge Functions, PostgREST embedding,
   Realtime reconnects, Storage files, physical printers and independent
   concurrent database connections are outside the local fixture. No disposable
   hosted project was supplied.

## Comparable projects

Bahmni makes the patient identifier explicit in registration. The HMS queue
and cashier now show the MR beside the name, and the cashier accepts an exact
MR lookup. [Bahmni patient identifiers](https://bahmni.atlassian.net/wiki/spaces/BAH/pages/2850849/Patient%2BIdentifier)

Open Hospital separates cashier operations from clinical tasks through
role-specific menus. Here the hospital assigned billing to Reception, so the
Cashier tab provides settlement actions within that role, backed by a server
role check. [Open Hospital user guide](https://www.open-hospital.org/wp-content/uploads/2023/02/UserManual.pdf)
