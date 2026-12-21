# Database audit fixes and regression map

Updated 15 December 2026. This is the local database repair assessment; [DATABASE_AUDIT.md](DATABASE_AUDIT.md) retains the original pre-fix findings. The owner subsequently reported all migrations 100-108 completed in Supabase SQL Editor. Local tests were rerun successfully and the evidence/schema exports regenerated. Hosted installation is not independently verified; see [PROJECT_REVIEW.md](PROJECT_REVIEW.md) for the current whole-project review and [POST_MIGRATION_CHECK.sql](POST_MIGRATION_CHECK.sql) for read-only checks.

The complete fresh-install set is [100-108](../supabase/RUN_ORDER.md). The original 31 application tables remain, with two approved additions: `clinical.encounter_history` and `patient.mr_counters`. The [exported contract](schema_contract.json) covers every column of all 33 tables; [constraints](SCHEMA_CONSTRAINTS.json) include all 89 foreign keys, each with ON DELETE RESTRICT (72 original, 10 earlier extensions, 7 new). `finance.payment_allocations` retains its composite primary key and both payment/invoice references.

`npm run test:db` applies all nine migrations in a disposable PGlite database, runs the original workflow/storage suite, [completion tests](../scripts/test_completion.mjs), and the fixed-behavior [A01-A14](../scripts/audit_database.mjs) and [B01-B09](../scripts/test_integrity.mjs) regressions. [DATABASE_AUDIT_EVIDENCE.json](DATABASE_AUDIT_EVIDENCE.json) records the latest successful regression run. No original audit assertion intentionally expects a defect anymore.

| Finding | Implemented fix | Regression / verification |
|---|---|---|
| F01 Foreign keys | 100 adds all 72 original RESTRICT FKs, including Auth, actors, self-links and both payment-allocation key references; extension FKs remain. 108 adds payload existence checks and clear history errors. | A01 checks the contract's FK edges and orphan diagnostics; A02 nonexistent references; A03 history protection; B07 Auth deletion; B08 pins 33 tables/89 RESTRICT FKs. |
| F02 Role composition | 101 separates clinical assignment from reception/billing visibility. 108 and create-staff enforce only the two approved role pairs. | A04 assignment isolation and forbidden combinations; Edge create-staff negative tests. |
| F03 Billing privacy | 101 removes billing from order/item clinical helpers. 108 provides the gated narrow charge projection. | A05 denies clinical notes/orders/items/result values; B08 denies internal projection function execution. |
| F04 Triage | 108 atomically assigns an unowned OPD/emergency visit to the recording department nurse and maps queue priority through `clinical.triage_priority`. | A06 all four colors plus nurse ownership. |
| F05 Transfer safety | 108 rejects cross-department allocations/transfers. 106 clears destination-ineligible nurses; restricted history keeps before/after bed and nurse identifiers. | A13 rejection without assignment loss; B09 same-department transfer, ownership clearing and receiving-nurse reassignment. |
| F06 Invoice correction | 108 uses unique active source claims, releases them on void and supports draft-line removal. 101 preserves issued/void line history. Inserts into issued invoices are also blocked. | A07 void/rebill once, draft removal and issued removal rejection; B07 issued-line insertion denial. |
| F07 Bed tariff | 102 stores occupied_at. 108 aggregates maximum occupied rate per patient/Karachi day through discharge inclusive, ignores reservations and prevents duplicate patient/day claims. | A08 transfer maximum, inclusive days and reservation exclusion. Current-day charges finalize after midnight; review timing below. |
| F08 Clinical reasons | 108 writes append-only restricted history with actor, reason and before/after identifiers. 101 redacts admin audit values; the existing timeline includes authorized correction events. | A09 authorized reason recovery/admin denial; B09 transfer and assignment history. |
| F09 Domains/NULLs | 108 controlled states, explicit nonempty required reasons, positive/finite observations and provenance checks. | A10 NULL held/given details; A12 invalid department state; A14 diagnoses/NaN; B08 blood group and finite-positive round trips. |
| F10 Dropped fields | 108 persists blood_group and structured diagnosis_data through the unchanged gateways; 102 stores weight and other observations. | A14 and B08 round trips; B05 child admission fields. |
| F11 Document authorization | 108 unifies metadata and Storage checks; lab access is order-linked lab-report only. Existing upload code supplies the order path. | A11 lab metadata/object parity and billing denial; original private Storage policy suite. |
| F12 Critical routing/staff safety | 108 blocks staff deactivation/deletion with active obligations, routes inactive-requester results to active department doctors and resolves escalation copies on doctor acknowledgment. Separate cron file schedules the 15-minute escalation function every minute. | A03 blockers; B03 inactive-requester fallback/read access/escalation resolution; original suite checks read vs acknowledgment and repeat escalation. Real cron execution remains manual. |
| F13 Definition snapshots | 102/108 snapshot the approved definition, reuse it on amendment and require an explicit reason for switching to the current definition. | B02 original definition retained, original units used, missing reason denied and explicit replacement saved. |
| F14 Entered-in-error | 108 retains original allergies/observations/outcomes and correction provenance, limited to recorder or assigned doctor. Existing timeline labels corrected entries. | B01 authorized correction, original retention, repeated/unassigned rejection; B08 timeline labels and privacy. |
| F15 Structural history | 108 rejects bed/room/ward reparenting when allocation history exists; ward memberships also prevent department moves. | A12 room relocation rejection; B09 maintains valid ward/nurse ownership. |
| F16 Medication occurrence | 108 requires actual dose for given, reason for other outcomes, independent recorded_at and unique item/scheduled occurrence. | A10 missing details; B01 corrected outcome retains original; completion suite duplicate/due/schedule checks. |
| F17 Order header | 108 maintains signed/in-progress/completed headers from item changes, including medication occurrence completion/correction. | B05 task completion advances header; completion suite lab/schedule/amend/stop workflows. |
| F18 Review scope | 108 restricts review actions and validates active follow-up owners. Consult accept/reply tasks and follow-up task queue are explicitly deferred. | Original review workflow plus schema diagnostic_action constraint; application workflows remain unchanged. |
| F19 Object/link integrity | 108 checks Storage object existence, unique path, encounter/order/result linkage and immutable references. | B06 missing object; A11 valid linked report; original Storage suite blocks unrelated access/overwrite/delete. |
| F20 Indexes/MR | 108 indexes FK columns and common queue/history/status/appointment filters; yearly locked MR counter replaces the scan. | B05 counter increments/year reset; B08 catalog; read-only catalog review lists indexes. Representative query plans remain manual. |
| F21 Lock order | Every supported writer first acquires `security.command_lock`, then request-specific/row locks; internal dispatchers are not callable by app users. | B08 privilege checks; sequential collision/idempotency tests; [two-session concurrency procedure](DATABASE_CONCURRENCY.md). No claim of measured real concurrency. |
| F22 Cross-table coherence | 108 checks patient/appointment/parent identity, specimen/item and amendment ancestry, invoice source exclusivity, receipt ownership/balance, provenance and document links. | B06/B07 negative cross-links and immutable invoices; A10 conditional reasons; original payments and separate-verification tests. |

## Interface compatibility

Existing Flutter RPC names and signatures are unchanged: seven `hms_command(p_action text,p_payload jsonb)` gateways and `security.search_records(text,text,text,integer,jsonb)`. Staff provisioning and unused-staff removal interfaces remain. The service-only `security.set_staff_status(uuid,text)` is added; the status Edge Function now uses it instead of a direct table update.

Earlier minimal client compatibility edits in this repair supply admission reason/expected ward/urgency, nurse-assignment reason, actual-dose confirmation, and order-linked lab document selection/path in `lib/workspace/catalog.dart`, `lib/workspace/document_upload_form.dart` and `lib/core/repositories/document_repository.dart`. Two upload analyzer findings were fixed in this continuation. No redesign or new correction/finance screens were added. New database actions are available through existing gateways.

## Review limits

Bed-day amounts finalize **after Karachi midnight**, including the discharge date, to select one maximum across every transfer/readmission that day while keeping issued invoice lines immutable. Therefore same-day discharge does not immediately make that day's bed charge invoiceable. This timing is explicitly documented in the run order and workflow guide.

The coarse transaction mutex deliberately serializes supported writes. This favors correctness but can constrain throughput; inspect wait times and query plans with representative data. Direct owner/import writes must acquire the same lock before touching rows; the owner can otherwise bypass application guarantees. Real Auth, PostgREST, Storage, cron, concurrent sessions and backup/restore are not emulated by PGlite.

Deferred: emergency patient merge, consult accept/reply tasks, follow-up task queue and PRN medication. No additional hospital-policy decision is required to review this local set.

## Final local verification

- PASS `npm run test:db -- --export-schema`: all nine migrations, existing workflow/storage tests and 23 named audit/integrity regressions; exported 33 tables and 89 RESTRICT FKs.
- PASS `npm run test:edge`: five staff handlers.
- PASS `flutter analyze`: no issues.
- PASS `flutter test --no-pub --reporter expanded`: 18 tests.
- PASS `flutter build web --release --no-pub`: build/web generated.
- PASS `git diff --check`: no whitespace errors.

These results apply to local source and synthetic fixtures. The real-session/service checks above remain unexecuted.
