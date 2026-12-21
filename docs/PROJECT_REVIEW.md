# Project review after migrations 100-108

Reviewed on 15 December 2026 (Asia/Karachi).

**Live follow-up, 16 December:** [Current live verification](LIVE_SUPABASE_VERIFICATION.md) found seven rejected Data API schemas and five missing staff function routes. Auth and the private bucket checks passed. Installed catalog, role sessions and service acceptance remain pending. The dated review below records the earlier local work.

The active application passes the available local database, Edge Function, Flutter analysis, widget/unit, and release web build checks. This establishes a working local baseline, not production acceptance. The owner reports that all migrations 100-108 completed in Supabase SQL Editor. Their installed definitions, existing policies, live services and scheduler have not been independently verified in this review.

## Scope and evidence

Reviewed active `lib/` authentication, configuration, repositories, role/workflow catalog, forms, controllers, drafts, documents, printing and workspace navigation; migrations 100-108; all five Edge Functions and shared authorization; bootstrap/test scripts; dependency and platform configuration; and existing documentation. `legacy/` is archived, excluded from active Dart analysis, and was not revalidated. No hosted writes, staff creation, deployment, credentials changes or migration edits were performed.

Local tools: Windows PowerShell, Node.js 26.13.1, Flutter 3.47.4 and Dart 3.13.3. PostgreSQL server/psql, Docker and Deno were not available on PATH. Dependencies already installed in this workspace were used; a clean dependency installation was not tested.

Evidence labels: **Executed** means a command completed in this review. **Static** means traced in source but not reproduced in a live session. **Owner-reported** means supplied in this conversation. **Pending** means no current execution evidence.

## Verification results

| Check | Result | What it establishes |
|---|---|---|
| `npm.cmd run test:db -- --export-schema` | PASS | All nine migrations apply to a fresh disposable PGlite database; workflow/storage suites and 23 named regressions pass; exports 33 tables and 89 RESTRICT foreign keys. |
| `npm.cmd run test:edge` | PASS, 5 tests | All staff handlers execute with mocked Auth/PostgREST HTTP responses; checks include missing authorization, prohibited roles, password limits and metadata. |
| `flutter analyze --no-pub` | PASS, no issues | Static analysis of the active Dart project. |
| `flutter test --no-pub --reporter expanded` | PASS, 18 tests | Role parsing, validation, preview/workspace layouts at phone and desktop sizes, stale responses, retry IDs, paginated result review, draft recovery and synthetic PDF generation. |
| `flutter build web --release --no-pub` | PASS | Release JavaScript web compilation; Flutter's Wasm dry run also succeeded. No public configuration was supplied to this build, so `build/web` starts in disconnected preview. This is not a live login test or a separate Wasm release build. |
| `node --check scripts/bootstrap_admin.mjs` | PASS | Bootstrap JavaScript syntax only; script was not executed against Auth. |
| `git diff --check` | PASS | Tracked-file whitespace checks; existing LF/CRLF conversion warnings are non-failing. Newly created documentation is checked separately. |
| Post-migration diagnostic SQL | PASS, 18 checks | Ran `POST_MIGRATION_CHECK.sql` against a fresh local baseline. A separate disposable drift case correctly failed the required-column, RLS and internal-function-exposure checks. |
| Documentation validation | PASS | Local links, trailing whitespace, Markdown fence balance and generated evidence/schema counts checked. |

Current database evidence is in [DATABASE_AUDIT_EVIDENCE.json](DATABASE_AUDIT_EVIDENCE.json). Schema exports are [schema_contract.json](schema_contract.json) and [SCHEMA_CONSTRAINTS.json](SCHEMA_CONSTRAINTS.json). These describe local migrations, not an export of the hosted database.

Non-failing output: Node emitted `MODULE_TYPELESS_PACKAGE_JSON` while loading TypeScript handlers; PDF generation emitted Helvetica/Helvetica-Bold Unicode-support warnings. These warnings remain open. The current PDF tests check the PDF signature and generate synthetic files; they do not prove Unicode rendering, visual pagination quality or physical printer behavior. No fresh visual PDF review was performed.

## Architecture and tested behavior

| Area | Implementation and verified scope | Limit |
|---|---|---|
| Identity and roles | Username aliases use Auth; active `security.profiles` records provide seven role types. SQL and Edge validation permit only receptionist+billing and nurse+head_nurse pairs. SQL password gates read authoritative Auth metadata. | Real session expiry, reset, deactivation and browser recovery need acceptance tests. |
| Data access | Seven schema repositories read through RLS; writes use `hms_command` or staff Edge Functions. Internal dispatchers are not callable by authenticated users in the local catalog. | Existing hosted policies/grants can differ from the fresh test database. |
| Reception and clinical care | Tested registration/retry, duplicate identity rejection, queues, doctor-approved admissions, ward membership, bed conflicts, notes, allergies, triage and signed-record protection. | Some new fields and correction actions are backend-only; see R02. |
| Laboratory | Tested separate verifier, released-result immutability, definition snapshots, flag overrides, amendments, critical fallback and acknowledgment/escalation logic. | Real cron execution is separate from the migration. |
| Billing | Tested exact cash precision, advances, allocations, consultation charges, invoice source claims, void/rebill and occupied bed-day pricing. | Current-day bed charges finalize after Karachi midnight; refunds/reversals remain deferred. |
| Documents and printing | Local SQL exercises assignment-scoped metadata and Storage policies. Flutter tests cover signed-note selection and PDF generation. | Real Storage, signed URLs, upload reconciliation and printers are not exercised by mocks. |
| UI state and drafts | Tests cover stale-response rejection, stable retry identity, recovery and serialized draft cleanup. | Physical-device secure storage and browser lifecycle remain unverified. |

## Open findings

### R01 - Hosted installation still needs catalog and service verification

**Priority: before operational use. Evidence: owner-reported plus executed local comparison.**

Migration 100 initially failed because an existing `finance.invoices` lacked `created_by`. The owner reported zero invoices, received an additive column repair, and subsequently reported all migrations complete. This establishes that the target was not an entirely empty application schema. A successful migration run alone does not establish that pre-existing columns, extra constraints, grants or permissive policies match the fresh baseline.

Run [POST_MIGRATION_CHECK.sql](POST_MIGRATION_CHECK.sql) and retain its results, then review [DATABASE_CATALOG_REVIEW.sql](DATABASE_CATALOG_REVIEW.sql). Compare the installed columns/constraints with the local exports. Extra objects or count differences require explanation, not automatic deletion. Do not replay 100-108: policy creation, constraint creation and dispatcher renames are not generally replayable. Any necessary hosted correction should be a new forward migration based on actual catalog evidence.

### R02 - Database capabilities exceed the visible Flutter workflows

**Priority: functional completion. Evidence: static source comparison; backend behavior is covered by database regressions.**

[The workflow catalog](../lib/workspace/catalog.dart) does not expose these implemented capabilities:

| Backend capability | Current UI gap |
|---|---|
| `blood_group`, structured `diagnosis_data`, `weight_kg` | No matching input fields in the active Flutter catalog. Passing database round trips do not establish screen support. |
| `correct_allergy`, `correct_vitals`, `correct_medication_outcome` | No correction actions in the catalog. Existing history can display corrections created through an authorized gateway. |
| `remove_invoice_line` | No draft-line removal action in the catalog. |
| Lab amendment `use_current_definition` / `definition_change_reason` | No controls for opting into a new approved definition; default snapshot reuse remains implemented. |
| Doctor self-availability and own follow-up appointment booking | SQL supports these paths; doctor navigation has neither the administrator Doctors editor nor the receptionist Appointments page. |

Add scoped controls and interaction tests before calling these features complete in the app. These are documented gaps, not application changes made during this review.

### R03 - Password-change recovery can leave the form busy

**Priority: usability/recovery. Evidence: static.**

In [main.dart](../lib/main.dart), `_PasswordChangeRequiredScreenState._submit` sets `_isSaving=true`, then awaits `onPasswordChanged` after a successful password update. If the subsequent `restoreSession` returns `AppFailure`, `_refreshProfile` stores `_authError` but retains the old profile. That error is not passed to the password screen, and the successful-update branch never resets `_isSaving`. The form can remain busy until the user signs out/restarts.

Also, [AuthRepository.restoreSession](../lib/core/auth/auth_repository.dart) awaits `signOut()` after profile-load failure without catching a sign-out exception. A thrown exception can escape the caller's result handling. Add explicit recovery and tests for password-success/profile-refresh-failure and failed session cleanup. Existing tests do not cover these paths.

### R04 - PDF Unicode and printed identity need acceptance work

**Priority: before multilingual printing. Evidence: executed warnings plus static source.**

[Visit printing](../lib/workspace/visit_printing.dart) and [report printing](../lib/workspace/document_controller.dart) create `pw.Document()` without embedded font configuration. The test run emitted Unicode-support warnings. Urdu names and other non-Latin text are not validated. Cash receipt headers and allocation lines also use raw patient/invoice IDs rather than resolving patient/MR and invoice numbers.

Use suitable embedded fonts, test actual intended scripts and long records, resolve human-readable receipt references, and inspect output before production printing. A generated `%PDF` header is not visual acceptance.

### R05 - Platform delivery is validated only for web compilation

**Priority: before Android/device distribution. Evidence: static configuration review.**

[Android build configuration](../android/app/build.gradle.kts) retains `com.example.flutter_application_1` and signs release builds with the debug signing configuration. The main Android manifest does not explicitly request Internet permission; only debug/profile source manifests do. Inspect the final merged release manifest and test a signed release device build rather than inferring connectivity from debug success. No Android/iOS/Windows binary or physical-device run was tested here. Web metadata still uses the scaffold title/description in [web/index.html](../web/index.html).

### R06 - Automated coverage does not establish service failure recovery or load behavior

**Priority: acceptance testing. Evidence: inspected test harnesses.**

The Edge tests stub `Deno.serve` and HTTP; they do not run Deno deployment, real Auth/Storage, staff creation compensation failures, failed Auth status synchronization, inactive/password-gated admin responses, or concurrent service requests. PGlite uses one embedded connection and synthetic Auth/Storage catalogs. It verifies sequential collisions, not real simultaneous sessions. No coverage-percentage claim is made.

The command mutex serializes supported writers. [WorkspaceController](../lib/workspace/workspace_controller.dart) also resolves each uncached referenced ID through a separate list request, and the shell refreshes every 30 seconds. Measure query counts and response times with representative record volumes. Follow [DATABASE_CONCURRENCY.md](DATABASE_CONCURRENCY.md) for concurrency, load, service and backup/restore acceptance.

## Next steps after the completed migrations

1. Run the read-only post-migration checks and compare the catalog, especially `finance.invoices.created_by`, RLS, pre-existing policies and internal-function privileges.
2. Verify the seven custom schemas are exposed in the Data API and the five Edge Functions are deployed with their server-only secret. These are separate from SQL migrations.
3. Verify an initial administrator exists; bootstrap only if absent, then test sign-in and mandatory password change. Build/run the app with the public-only `.env.flutter` values; do not use the server-secret file as Dart defines.
4. Configure hospital setup and approved lab definitions. Exercise real role sessions with synthetic patient data, including denied reads/writes and private file access.
5. Verify the separately installed critical escalation job and its successful execution history. Review midnight bed billing with operators.
6. Resolve the relevant open UI/recovery/printing/platform findings and complete concurrency, device, backup/restore and hospital workflow acceptance.

Migrations are owner-reported complete. Local automated checks pass. Hosted service acceptance and the open findings above remain outstanding.
