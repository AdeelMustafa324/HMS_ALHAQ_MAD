# Al-Haq HMS | Pending work and release blockers

**18 December 2026 · Asia/Karachi · [Completed work and test results](COMPLETED_WORK_2026-12-18.md)**

**Release decision — hold connected use.** The web preview can demonstrate navigation. A connected demonstration needs working sign-out, a confirmed Supabase target and verified staff sessions. Keep patient data out of testing. Resolve the medication outcome issue before demonstrating medication recording or relying on it operationally.

Priority reflects this review. **Reproduced** means observed in a new test. **Source** means traced in the current code. **Historical** means prior evidence that needs confirmation. **Unverified** means no acceptance result is available.

## P0 · Fix first

### 1. Restore sign-out and account recovery

**Reproduced · Flutter** — [AuthRepository.signOut](../lib/core/auth/auth_repository.dart#L75) awaits itself at line 77. An isolated Flutter test calling `await const AuthRepository().signOut()` terminated with `Stack Overflow` and exit 79 before any network call. The [existing onboarding test](../test/onboarding_test.dart#L44) returns success from a fake sign-out method.

- **Affected paths** include manual logout, first-login success, normal password change followed by logout, failed profile loading and session restoration. See [main.dart](../lib/main.dart#L140) and [workspace_shell.dart](../lib/workspace/workspace_shell.dart). Only the repository failure was directly reproduced.
- **Fix** by calling the underlying Supabase Auth client's sign-out method, handling the result in every caller and showing recovery guidance when session cleanup fails. Avoid reporting successful setup while silently ignoring cleanup failures.
- **Close when** a repository test with a controlled Auth client confirms one SDK call and a returned result on success and failure. Verify the five paths with synthetic staff, including reload after logout and a network interruption.

### 2. Require an explicit medication outcome

**Reproduced · Nursing workflow** — Open Medication Round → Record outcome on a synthetic overdue row with a prescribed dose. Tap Save without making any selection or entering text. A capturing gateway received `status=given`, the prescribed value in `dose`, and a null reason. The review used a fake gateway and made no database write.

The [form initializer](../lib/workspace/workflow_form.dart#L69) chooses the first required option when the row status is outside the allowed list and copies same-named fields from the row. The [outcome action](../lib/workspace/catalog.dart#L726) lists `given` first. The [scheduled dose view](../supabase/migrations/106_completion_workflows.sql#L50) provides the prescribed dose. SQL checks for a nonempty actual dose, so the default can satisfy that check.

- **Fix** by showing the prescription separately, leaving the outcome unselected and requiring deliberate entry or confirmation of the actual dose. Require a reason for held, refused and missed outcomes. Keep the patient, medication and scheduled time visible.
- **Close when** an untouched form sends no command, each outcome validates its required fields, and an explicit submission records the intended occurrence once. Repeat with two nurses and a retry after a lost response.

### 3. Align the hosted project and verify the database before deployment

**Reproduced · Environment** — The two ignored project files match the project pinned in [demo_check.mjs](../scripts/demo_check.mjs). The shell URL and Supabase CLI link each point elsewhere. The public file includes only the expected settings and the `staff_v2` marker. That marker cannot verify installed migrations.

| Current check on the pinned project | Result | Required evidence to close |
|---|---|---|
| REST reads with `limit=0` for security, hospital, patient, clinical, laboratory, finance and common | 7/7 returned HTTP 406, `PGRST106` | Confirm the intended target. Verify its catalog and grants, then expose the seven schemas there. Authorized role reads and denied out-of-scope reads must both behave as expected |
| Browser preflight for create-staff, reset-password, rename-staff, set-staff-status, delete-staff, complete-first-login and change-own-password | 7/7 returned HTTP 404, `NOT_FOUND` | Verify inventory, shared helper and server secret on that target. Restore missing deployments. Check preflight, unauthenticated rejection and authorized behavior for every handler |
| Hosted SQL and Auth | Unverified this run | Establish installed migration versions, verify the actual administrator and exercise first login, session expiry, rename, reset, deactivation and recovery |

**Historical catalog discrepancy.** [Earlier project evidence](README.md) records 16/18 hosted checks passing, 153 foreign keys versus 89 locally, and 13 non-RESTRICT delete actions. [Earlier reconciliation](LIVE_TEST_SOLUTIONS.md) says removing 63 duplicate copies would still leave 90. The HTTP results do not establish which database objects exist.

1. Match the dashboard, environment files, shell, CLI and demo target to one isolated test project. Do this before any write. Keep server secrets out of Flutter.
2. Compare the [post-migration checks](POST_MIGRATION_CHECK.sql), [catalog](DATABASE_CATALOG_REVIEW.sql), [foreign key review](FOREIGN_KEY_REVIEW.sql) and the final verification SELECT of [migration 109](../supabase/migrations/109_staff_onboarding.sql). The local 109 result was `true, 33, false`. Resolve unexplained relationships and review existing policies before changing exposure. Do not replay fresh-install migrations or run blanket cleanup against a populated project.
3. Follow the [recovery guide](LIVE_TEST_SOLUTIONS.md) and [staff staging checklist](STAFF_STAGING.md). The prior failed administrator login is historical. No credentials were tried here. The shared demo staff password was absent. Only seed approved synthetic data after preflight passes. Confirm visible records and access boundaries for every role.

## P1 · Finish the application workflows

These are source and runtime catalog findings. The local database supports more operations than the running Flutter interface exposes.

| Area | Outstanding work | Acceptance check |
|---|---|---|
| Billing | [Reception](../lib/workspace/catalog.dart#L1165) includes `paymentsPage`. [Billing](../lib/workspace/catalog.dart#L1562) exposes only receipt printing on its payment page. [SQL](../supabase/migrations/102_workflow_commands.sql#L312) supports both cash collection roles. Add collection and advance allocation for Billing and expose `remove_invoice_line` on drafts | A Billing-only account collects cash, prints a receipt and allocates the balance. Draft lines can be removed. Issued lines remain protected |
| Role-specific actions | [Doctor Order Items](../lib/workspace/catalog.dart#L681) offers Complete nursing task, but [SQL](../supabase/migrations/102_workflow_commands.sql#L232) requires Nurse. Shared note types also offer doctor-only choices to nurses. Draft invoices offer Print even though SQL allows issued or void invoices | Hide or disable unsupported actions by role and state. Verify a nurse can complete an assigned task and a doctor cannot. Test draft and issued invoice menus |
| Clinical corrections | Expose `correct_allergy`, `correct_vitals` and `correct_medication_outcome` with a required reason and original-record history | Authorized corrections preserve originals and attribution. Repeated and unauthorized corrections fail |
| Missing inputs | Add blood group, structured diagnosis and weight controls for `blood_group`, `diagnosis_data` and `weight_kg` | Enter, save and reopen each field. Verify invalid values and missing optional data |
| Doctor and lab | Add doctor self-availability and own follow-up booking. For lab amendments expose `use_current_definition` and `definition_change_reason` | Test self-only changes, overlapping appointments, default snapshot reuse and explicitly justified replacement |
| Draft recovery | [New clinical forms](../lib/workspace/workflow_form.dart#L90) use the same `new` record key for a staff member and action before choosing an encounter. Existing draft tests do not establish separation of two new notes for different patients | Test switching encounters with an unsaved note. Require clear identity confirmation or separate drafts per encounter. Test restart, logout and device storage failure |
| Printing and uploads | Helvetica Unicode warnings occurred. [Receipts](../lib/workspace/document_controller.dart#L88) use raw patient and invoice IDs. Printing is audited before the print dialog completes. [Uploads](../lib/core/repositories/document_repository.dart) can leave a file awaiting metadata reconciliation | Validate Urdu and English, long reports, readable MR and invoice numbers, and print cancellation. Verify signed-link expiry, access after reassignment, interrupted upload and recovery |

## P1 · Deployment and operational acceptance

- **Staff credentials.** [Creation](../supabase/functions/create-staff/index.ts), [reset](../supabase/functions/reset-password/index.ts) and [bootstrap](../scripts/initial_admin.mjs) derive predictable test passwords. Before operational deployment, replace this convention with unique, expiring credentials or single-use invitations. Confirm successive resets invalidate prior access. Exercise failed Auth and profile synchronization and verify the final account state.
- **Critical notifications.** The escalation function passed local tests. Confirm the separate [scheduler](../supabase/CRITICAL_ESCALATION_CRON.sql) is installed and runs successfully. Verify that reading an alert leaves it pending and acknowledgment ends escalation.
- **Concurrent writes and recovery.** Use the [concurrency plan](DATABASE_CONCURRENCY.md) with independent staging sessions for tokens, beds, payments, lab verification and scheduled outcomes. Test backup restoration in isolation, compare record counts and verify access policies after restore.
- **End-to-end acceptance.** Run one synthetic patient from registration through consultation, admission, bed movement, nurse handover, laboratory verification by a second user, discharge, invoice and receipt. Check unauthorized access, audit history, retries and the Karachi midnight bed-charge boundary. Record expected and actual totals.

## Platform delivery and test reliability

| Target | Current evidence | Remaining work |
|---|---|---|
| Android | `flutter build apk --release --no-pub` encountered SDK network timeouts. The stalled first download was stopped. The automatic retry failed with `CXX1101` because NDK 28.2.13676358 lacked `source.properties`. Flutter Doctor also flagged missing command-line tools and unknown license status | Repair the incomplete NDK using SDK Manager, verify licenses and rebuild. Replace the [example identifier and debug release signing](../android/app/build.gradle.kts). Check the merged release manifest for Internet permission and test the signed app on a device |
| Windows | `flutter build windows --release --no-pub` exited 1 because plugin symlinks were unavailable. Flutter Doctor also identified incomplete Visual Studio Build Tools | Enable symlink support on the build host, complete the C++ toolchain and verify the packaged app |
| iOS | No macOS or iOS run | Build and sign on macOS, then verify login, secure drafts, uploads and printing on a device |
| Web | Preview release compiled. The Chrome test server returned 404 for CanvasKit assets. After supplying local build assets, 14 tests passed, then Flutter exited 1 during temporary-directory cleanup | Restore normal test asset serving, obtain a clean Chrome test exit and run the configured release against staging. Replace scaffold [web metadata](../web/index.html) |
| Coverage | VM line coverage was 54.4%. Auth repository reached 1/69 lines. Document repository, document controller and upload form reached 0/37, 0/80 and 0/102 | Add regression tests for the two reproduced issues, real repository adapters, document failure paths, printing and denied role actions |
| Repeatable delivery | The working tree contains untracked application files, tests, handlers and migrations. [Demo instructions](../DEMO.md) and preflight list only five handlers. Node also warned about module type detection | Review and version the complete redesign without secrets. Verify a fresh checkout, update preflight for rename and setup, and run the suites on a clean build host |

**Deferred scope.** The [implementation plan](IMPLEMENTATION_PLAN.md) and [database decisions](DATABASE_FIXES.md) exclude or defer insurance, refunds and reversals, emergency identity merge, consult replies, a follow-up task queue and as-needed medication scheduling. Track these separately from regressions in the agreed redesign.

**Suggested order** — repair sign-out and medication capture first. Confirm the project and catalog in parallel. Restore service access, complete staff and role tests, then finish workflow gaps and validate each intended release platform. Keep the release on hold until the relevant checks have recorded outcomes.
