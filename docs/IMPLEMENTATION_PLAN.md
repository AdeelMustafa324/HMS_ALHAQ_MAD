# Al-Haq HMS implementation and acceptance plan

Source: the December 2026 migration guide and HMS_Staff_Only_Corrected.docx. Current status (15 December 2026): the owner reports migrations 100-108 completed in Supabase SQL Editor. Local verification passes; hosted catalog and service acceptance remain pending. See [PROJECT_REVIEW.md](PROJECT_REVIEW.md) for current evidence and open application gaps. Earlier continuation notes below are historical.

## Live verification follow-up (16 December 2026)

[Live HTTP checks](LIVE_SUPABASE_VERIFICATION.md) passed Auth/key and private-bucket configuration checks. All seven custom schemas returned PGRST106 and all five staff function routes returned 404. Expose the intended schemas and deploy the functions after catalog review; do not rerun SQL migrations. SQL Editor check results and role/session acceptance remain pending.

## Delivery sequence

| Stage | Deliverable | Acceptance evidence |
|---|---|---|
| 0 Audit | Map old public tables to seven custom schemas; preserve old source outside the app | No legacy imports in lib; excluded features absent from navigation |
| 1 Foundation | Seven repositories, roles array, Auth metadata password gate, shared responsive shell | Unit tests for roles; widget tests on phone and desktop |
| 2 Administration | Staff, doctors, departments, services, wards, rooms, beds, audit | Create/deactivate staff; no administrator access to clinical notes |
| 3 Reception | Registration, appointments, queue, admission and bed workflows | Atomic MR/token generation; duplicate CNIC, overlapping booking and occupied bed rejected |
| 4 Clinical | Doctor, Nurse and Head Nurse portals; notes, vitals, orders and handover | Assignment checks; signed records immutable; admission creates child IPD |
| 5 Laboratory | Specimens, draft results, separate verifier, release and review | Self-verification rejected; released values immutable; no invented reference ranges |
| 6 Finance | Draft and issued invoices, cash receipts, advances, allocations and dues | Positive exact decimal amounts; no cross-patient or excess allocations |
| 7 Common | Notifications, staff messages, private documents, print auditing | Recipients only; critical acknowledgments remain explicit |
| 8 Hardening | Local tests, static analysis, web build, integration checklist | All local checks pass; separate staging verification after connection |

## Mapping and removals

| Old code/data | New destination |
|---|---|
| staff_profiles / single role | security.profiles / roles array; username addition; Auth app_metadata password flag |
| consultant and medical officer | doctor role, designation text |
| old admin setup | hospital departments, services, wards, rooms, beds; security doctors |
| patients / tokens / admissions | patient patients, encounters queue fields, bed_allocations |
| clinical assignments / head nurses | encounters.nurse_id and wards.head_nurse_id |
| notes / prescriptions | clinical notes, orders and order items |
| laboratory catalog / queues | hospital.services.test_config, laboratory specimens and versioned results |
| receptionist cashier | finance invoices, items, payments and allocations; separate Billing portal |
| generated documents / print logs | common.patient_documents and security.audit_logs |
| insurance, refunds, rosters, fluid charts, procedure checklists, fee schedules | Excluded from the new running app; preserved in legacy source only |

The user subsequently authorized implementing the remaining features before supplying database keys. Migration 106 explicitly adds the required order amendment/stop fields, medication schedules, ward memberships, and lab flag override provenance. Migration 107 adds history, schedule and dashboard read models. These are reviewable schema extensions, not changes to a live database. Idempotency continues to use the existing audit request records.

## Connection and acceptance gates

1. Migrations 100-108 are owner-reported complete. Run [POST_MIGRATION_CHECK.sql](POST_MIGRATION_CHECK.sql) and compare the installed catalog with the local schema exports.
2. Review pre-existing policies and grants before exposing the seven schemas. Do not replay the fresh-install set; any required correction needs a forward migration based on the installed definitions.
3. Deploy the five staff Edge Functions and set the server-only secret. Bootstrap the administrator and change its temporary password.
4. Supply only the new public URL and publishable key. Confirm read/write access in all seven schemas and denied access for unauthorized roles.
5. Test two simultaneous token requests, two allocations for the same bed, competing invoice allocations, own-result verification, immutability, inactive sessions, reconnect, emergency care without payment, and critical escalation.
6. Verify real printing, private files, backup/restore and hospital-approved lab configuration on staging before production.

Supabase reference: https://supabase.com/docs/guides/api/using-custom-schemas and https://supabase.com/docs/guides/database/postgres/row-level-security . Custom schemas need explicit API exposure and grants; security-invoker views retain caller RLS.


## Continuation delivered (15 December 2026)

- Added allergy recording/status review and a signed nursing-task queue, with patient/allergy banners, shared status colors, critical-alert highlighting and deterministic queue ordering.
- Fixed nurse access to a patient registered during emergency intake, stale handover access/reassignment, medication eligibility, appointment status synchronization and signing linked note corrections after discharge.
- Prevented clinical and message contents from leaking through administrator audit rows. Private file policies are now included in local regression tests.
- Enforced cash collection for receptionist and billing roles and exact two-decimal inputs on the server. Fractional invoice quantities now round to payable line totals. Tests cover automatic use of advances when a later invoice is issued.
- Lab verification/release/review waits for all result-value pages to load. Failed loads can be retried; failed saves preserve the same request identity. Existing scheduled timestamps initialize in Karachi time.
- Replaced obsolete setup instructions. No Supabase connection, database deployment, credentials change or repository commit was performed.

## Implemented application features

This table describes existing UI functionality. Migration 108 also implements backend-only capabilities without UI controls; see R02 in [PROJECT_REVIEW.md](PROJECT_REVIEW.md).

| Feature | Implemented behavior |
|---|---|
| Clinical draft recovery | Encrypted device storage scoped by project, staff account, action and record. Autosave keeps raw form text and the original retry ID. A failed server save retains the draft; confirmed success clears it. Staff may explicitly discard it. Password fields are excluded. |
| Patient history | Doctor/Nurse patient actions open a paginated timeline of visits, signed/draft notes, observations, orders, medication outcomes, released results and bed allocations. The optional broader history still respects encounter access. |
| Dashboards | Administrator KPI cards, ward occupancy summaries, recent activity and a Head Nurse ward summary. No clinical note content is exposed to administrators. |
| Search | Main record pages and pickers search all authorized database records, with pagination, debounce and stale-response protection. Search runs with caller RLS. |
| Visit printing | Reception prints token slips. Clinical staff print consultation summaries from signed notes only, with patient identification on every page and print audit events. |
| Consultation billing | Billing adds an active consultation service to a draft invoice for a completed visit. Price is snapshotted, and duplicate charges for the same visit/service are rejected across invoices. Existing cash/advance settlement handles the balance. |
| Linked order amendments | Copy an active signed order into a linked draft; edit its items and configure schedules. Signing the replacement atomically stops the previous order while preserving its historical items and administrations. Explicit stops retain actor, time and reason. |
| Recurring medication | Clinicians enter the first/last dose time and interval in minutes. Signing requires a schedule per medication item. Nurses see overdue and next-24-hour occurrences; future doses cannot be recorded early, and each scheduled occurrence has one outcome. No dosing interval is assumed. |
| Ward memberships | Admin/Head Nurse manages department-compatible ward nurses. Assignments and handovers require active membership; transfers clear assignments invalid in the destination ward. |
| Lab flag overrides | Draft-author overrides require a reason and retain the automatic flag, actor and timestamp. Verification remains separate. Changing the measured value resets the override. |

The fixed-interval medication scheduler does not interpret free-text frequency into a dose schedule. The clinician must enter explicit times. New/amended medication schedules are reviewed before signing. The generation limit of 10,001 occurrences per schedule is a technical bound, not a clinical recommendation.

## Remaining database connection and acceptance work

1. Verify the owner-reported migration completion with the read-only post-migration and catalog checks. Migration 100 encountered a pre-existing invoice table; compare its columns and constraints as well as all policies. Do not rerun 100-108.
2. Expose the seven schemas, deploy the five staff Edge Functions, configure server secrets, bootstrap the administrator, and supply the three public Flutter configuration values.
3. Set up hospital departments/staff/wards, ward memberships, services and hospital-approved lab configurations. Review any existing signed medication orders before moving to explicit schedules.
4. Configure the one-minute critical escalation scheduler. The function is implemented; it does not run automatically until scheduled.
5. Exercise real Auth/PostgREST/Storage, simultaneous token/bed/payment requests, private uploads, password gates, deactivation and reconnect in staging.
6. Validate secure draft storage on the intended devices/browser, real printing, hospital workflow acceptance and backup/restore. Local tests use synthetic data and do not replace these checks.

See [the feature workflow guide](FEATURE_WORKFLOWS.md) for screen-by-screen usage and deployment details.

## Local validation result

The checks were rerun after the owner reported migration completion: all pass, including 23 named database regressions, five Edge tests and 18 Flutter tests. See [the current review](PROJECT_REVIEW.md) for exact commands, warnings and limitations. The PDF visual-inspection statement below belongs to the earlier continuation; the current run regenerated PDFs but did not visually inspect them.

- `flutter analyze`: no issues.
- `flutter test --no-pub --reporter expanded`: 18 tests passed, including all seven workspaces at phone and desktop sizes.
- `npm run test:db`: all nine SQL migrations and workflow/storage regression cases passed in disposable PGlite.
- `npm run test:edge`: all five handler tests passed with synthetic HTTP responses.
- `flutter build web --release --no-pub`: succeeded; disconnected preview output is in `build/web`.
- `git diff --check` and bootstrap script syntax check: passed.

Synthetic token and four-page consultation PDFs were rendered and visually inspected. Full text and patient identifiers were checked on every page. These are local checks; the staging gates above remain outstanding.

## Database-only repair continuation

The approved database decisions supersede the earlier guide's payment, direct-IPD and bed-tariff wording. Migrations 100-108 are one fresh-install set. [DATABASE_FIXES.md](DATABASE_FIXES.md) maps F01-F22 to code and local regression evidence; [RUN_ORDER.md](../supabase/RUN_ORDER.md) is the review/run checklist. The contract includes the original 31 tables plus restricted clinical history and the yearly counter. Public Flutter RPC signatures are unchanged. Minimal earlier compatibility edits cover admission fields/reassignment reasons, actual-dose confirmation, and order-linked document uploads; this continuation also fixes two analyzer style findings in those uploads.

The five required local checks passed again in the current review. Real simultaneous PostgreSQL sessions and Auth/Storage/PostgREST/cron still require the separate [acceptance guide](DATABASE_CONCURRENCY.md). The owner performed the reported SQL Editor execution; this review performed no hosted operations.
