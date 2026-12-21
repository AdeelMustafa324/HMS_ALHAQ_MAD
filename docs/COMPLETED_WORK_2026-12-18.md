# Al-Haq HMS | Completed work and test results

**18 December 2026 · Asia/Karachi · Staff-only Flutter redesign**

**The disconnected web preview builds. The connected application is blocked.** All 20 existing Flutter tests, eight Node tests and the local database suite passed. Two additional checks exposed a sign-out crash and a medication form that submits a default outcome. The configured Supabase project also rejected every application schema and returned 404 for every staff function preflight. See the [prioritized pending report](PENDING_WORK_2026-12-18.md) for fixes and acceptance tests.

## What is implemented

The counts below come from running [pagesFor](../lib/workspace/catalog.dart) for every role. Each count includes Notifications and Messages. Shared pages count once per role. The 66 entries use 39 different database tables or views and declare 78 distinct action names. These are navigation and code counts, not a percentage of work completed.

| Workspace | Entries | Available in the application | Evidence from local tests |
|---|---:|---|---|
| Administrator | 13 | Dashboard, staff and roles, doctor registry, departments, prices, wards, rooms, beds, membership and audit | Role restrictions, one-time credential dialog, duplicate registration rollback, assignment and history guards |
| Receptionist | 8 | Patient intake, visits, priority queue, appointments, admissions, bed moves, payments, advances and token printing | Registration retries, duplicate identity, queue changes, bed collisions, cash precision and token PDF generation |
| Doctor | 11 | Assigned visits, consultation, admission and discharge, notes, orders, recurring schedules, results, patient history and documents | Signed-record protections, linked amendments, schedule generation, review gating and consultation PDF generation |
| Nurse | 11 | Emergency intake, assigned patients, vitals, allergies, nursing tasks, rounds, handovers and beds | Emergency workflows, assignment loss, dose timing and duplicate outcomes. The outcome form needs correction |
| Head Nurse | 7 | Ward summary, membership, occupancy, bed board and nurse assignment | Ward compatibility, assignment and transfer checks |
| Laboratory | 9 | Test definitions, order queue, specimens, draft values, overrides, independent verification, release and reports | Author cannot self-verify, released values lock, amendment snapshots, flag reasons and multi-page review |
| Billing | 7 | Unbilled charges, invoices, consultation charges, discounts, dues and printable receipts | Charge uniqueness, void/rebill, daily bed rates, allocations and advances in SQL. The Billing screen lacks payment entry |

The table combines Flutter features with separate database or widget evidence. A successful SQL test does not show that the corresponding screen completed a live transaction.

## Shared work delivered

- **Account management.** Seven [staff functions](../supabase/functions) implement creation, reset, rename, activation status, deletion, first login and password change. [Migration 109](../supabase/migrations/109_staff_onboarding.sql) adds Auth event processing, session checks and restrictive policies. The UI supports one role and the two allowed pairs, Receptionist with Billing and Nurse with Head Nurse.
- **Records and access.** The [repositories](../lib/core/repositories/schema_repository.dart) support schema-specific reads, pagination, server search and command calls. Local tests cover assignment boundaries, private document policies, audit privacy, critical notifications and acknowledgment.
- **Recovery and printing.** The [draft store](../lib/core/repositories/draft_store.dart) serializes saves. Tests exercise recovery, retry IDs, cleanup after confirmed saves and stale-response handling. Token and consultation PDFs were generated from synthetic data. Invoice, receipt and lab printing exist in source. Their physical output remains unverified.

## Fresh verification results

| Check | Result | What ran |
|---|---|---|
| Dart analysis | **Pass** | `flutter analyze --no-pub` reported no issues |
| Flutter VM | **20/20 passed** | All four files in [test](../test), including phone and desktop layouts at 390 × 844 and 1440 × 1000 |
| Dart line coverage | **54.4%** | 1,037 of 1,906 instrumented lines across 20 library files. This excludes the extra review probes |
| Local database | **Pass** | [Database runner](../scripts/test_database.mjs) applied migrations 100–109 to a fresh PGlite database. Workflow, onboarding, duplicate-constraint and storage suites passed, including 23 named regressions A01–A14 and B01–B09 |
| Local catalog | **18/18 passed** | [Post-migration checks](POST_MIGRATION_CHECK.sql) found 33 application tables, all with row-level security, and 89 RESTRICT foreign keys. Migration 109 returned the expected `true, 33, false` |
| Flutter to SQL comparison | **66/66 passed** | Exported page definitions at runtime. Checked display and sort columns, picker sources, then ran ordered reads and search calls for each entry as its synthetic staff role. Empty results were allowed |
| Node and Edge | **8/8 passed** | [Edge runner](../scripts/test_edge.mjs) tested seven handlers and bootstrap using mocked HTTP. All 14 JavaScript modules in `scripts/` passed `node --check` |
| Release web build | **Pass** | JavaScript bundle produced in `build/review-20261218/web/`. Wasm dry run succeeded. No connection settings were compiled into the preview |
| Chrome subset | **14/14 tests passed, runner exited 1** | Three test files ran after supplying the missing CanvasKit JS and Wasm files from the local build to the test browser. Flutter then failed deleting its temporary directory. These cases overlap the 20 VM tests |
| Repository whitespace | **Pass** | `git diff --check` for tracked changes |

### Findings outside the passing suites

| Additional check | Result |
|---|---|
| Real `AuthRepository.signOut()` in an isolated Flutter test | **Failed** with stack overflow at [auth_repository.dart](../lib/core/auth/auth_repository.dart) line 77. The existing onboarding test uses a fake gateway |
| Untouched overdue medication form with a capturing gateway | **Failed the review safeguard**. One Save tap sent `status=given` and the prescribed dose without explicit entry. No medication record was written |
| Configured demo project | **Blocked**. Seven zero-row REST reads returned HTTP 406 `PGRST106`. Seven function `OPTIONS` requests returned HTTP 404 `NOT_FOUND`. The CLI link and shell disagree with the two app files |
| Native delivery | **Unverified**. Windows build stopped at plugin symlink support. Android hit SDK network timeouts and the Gradle retry failed with an incomplete NDK installation. iOS requires a macOS build host. No physical-device run |

## Reproduction and scope

Reviewed the on-disk working tree on `main` based on `ffb87cb`, including substantial uncommitted redesign work. The archived `legacy/` tree was excluded per [analyzer configuration](../analysis_options.yaml). Windows, Flutter 3.47.4, Dart 3.13.3 and Node 26.13.1 were used with existing dependencies. A clean checkout was not validated.

```powershell
flutter analyze --no-pub
flutter test --no-pub --coverage --coverage-path=build/review-20261218/lcov.info --reporter expanded
npm.cmd run test:db
npm.cmd run test:edge
flutter build web --release --no-pub --output=build/review-20261218/web
```

The database suite refreshes [local regression evidence](DATABASE_AUDIT_EVIDENCE.json). The additional review harnesses, logs and coverage file are local build artifacts under `build/review-20261218/` and can disappear after a clean. The [pending report](PENDING_WORK_2026-12-18.md) includes reproduction steps independent of those files.

The hosted checks used only the app's publishable key against the project pinned by [demo_check.mjs](../scripts/demo_check.mjs). No patient rows were retrieved. No sign-in, seed, deployment, hosted SQL, account change or application source fix was performed. PGlite uses synthetic Auth and Storage catalogs and a single connection. Real simultaneous requests, signed-in services, printers and recovery remain open.
