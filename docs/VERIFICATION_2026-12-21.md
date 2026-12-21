# Al-Haq HMS verification, 21 December 2026

## Connected web release

The application runs in [local Chrome](http://127.0.0.1:5237/) using hosted synthetic staging. [Login and restart instructions](../DEMO.md) and [iteration reports](itrations/00.md) describe the current build. This section supersedes the earlier preview assessment preserved below.

| Check | Observed result |
|---|---|
| Static analysis | Flutter reported no issues. |
| Flutter VM and Chrome | All 44 tests passed independently on each target. Both runs exited successfully. |
| Staff services | Eight local handler tests passed. All seven deployed routes accepted browser preflight and returned 401 for unauthenticated POST. |
| Authentication | Seven roles signed in, reloaded, logged out and remained logged out. The browser lifecycle covered setup, password mismatches, change, retired credentials and revocation with an open dialog. Separate live tests covered administrator rename, reset and recovery. |
| Workspace reads | Chrome navigated 71 role pages. The API performed list and search checks for 106 role and endpoint combinations. |
| Synthetic journey | Registration through discharge and payment passed via authenticated APIs. Individual browser tests covered actual registration, mobile MR search, secure draft recovery, document upload and printable PDFs. |
| Concurrency | Parallel reservations produced one valid booking and one bed winner. Independent visits received unique tokens. Replayed dose requests wrote a single outcome. Two payments covered PKR 2,000 and left PKR 250 in advance. |
| Local database | All 14 migrations passed on a clean PGlite instance, including the A/B regression suite. A second instance restored 37 table counts, 68 policies and the expected role restrictions. |
| Hosted database | All 13 [staging checks](WEB_STAGING_CHECK.sql) passed. All 33 tables had RLS and restrictive setup policies. All 15 added views used caller permissions. No direct staff writes, missing objects, unattached uploads, overallocated receipts or unauthorized releases were found by those checks. |
| Hosted operations | An inspection recorded 39 successful minute-job runs and zero failures. Critical-result acknowledgment and escalation were exercised in the local database tests. |
| Browser printing | Receipt, invoice, released report, queue token and signed consultation opened in separate PDF tabs. The browser session remained usable after closing each tab. The long sample rendered English and Urdu across four pages. |

### Database differences retained

The [baseline comparison](POST_MIGRATION_CHECK.sql) passed 18 of 18 on the fresh local installation and 16 of 18 on staging. Hosted PostgreSQL has 153 foreign keys across 90 distinct relationships. All 89 baseline relationships exist. The extra relationship validates a specimen and order item as a pair. The other 63 copies include 13 NO ACTION copies with validated RESTRICT counterparts. All 90 relationships have a validated RESTRICT constraint. No foreign keys were dropped. The [orphan scan](DATABASE_ORPHAN_CHECK.sql) returned zero across all 89 baseline relationships.

The project uses `wcqupnyrowjovqabocrr`. The local CLI link and environment can refer to other projects, so deployment and database commands used an explicit target. Migrations 100 through 108 already existed. The new work applied 109 through 113 and deployed seven functions. The functions use the platform-provided server credential if no dedicated credential is set. Client builds use the publishable key only.

### Release limits

This is a synthetic staging demonstration. Hosted recovery, production load, hospital approval of clinical definitions, physical printing and real-device acceptance remain unverified. The hosted bed-day test did not cross Karachi midnight. Its boundary calculations were tested locally. The browser audit records print authorization. It cannot prove paper output. No native platform release is included in this web pass.

## Earlier disconnected review

The remainder records the state before the connected web work began.

The disconnected preview is available for review. Connected use remains blocked. This report supersedes the local sign-out, medication and workflow findings in the [18 December review](PENDING_WORK_2026-12-18.md).

## Local results

| Command | Result |
|---|---|
| `dart analyze lib test` | No issues |
| `flutter test --no-pub --reporter expanded` | 36 tests passed |
| `node --test scripts/test_edge.mjs` | 8 tests passed with synthetic requests |
| `node scripts/test_database.mjs` | Passed in isolated PGlite with migrations 100 through 109, including all 23 A/B regression groups |
| `flutter build web --release --no-pub` | Passed. Headless Chrome opened the local build and created the Flutter view. |
| `flutter build apk --release --no-pub` | Passed. The 49.8 MB preview has Internet permission and a verified APK v2 signature. It uses the Android debug key and example application ID. No physical device test was run. |
| `node scripts/demo_check.mjs` | Failed on the hosted API and function checks. No login attempted |

The repository calls Supabase sign-out once. Cleanup errors reach the login screen after manual sign-out, setup, password change, and failed profile checks. The tests use a controlled Auth client and synthetic accounts.

Medication rounds display the prescription and Karachi schedule separately. No outcome or actual dose is copied in. Given requires an actual dose. Held, refused and missed require a reason. The form tests capture the command and retry ID. Database tests separately verify assignment, timing, duplicate prevention and replay.

The app now separates new clinical drafts by visit. Select the visit first to recover its draft. Previous unscoped drafts are not automatically applied. The tests cover switching, reopening and a failed write.

Billing can record and allocate payments. Invoice state controls draft line removal and printing. Nursing and doctor actions differ by role. Corrections retain original observations and outcomes. Added blood group, weight, diagnoses, doctor availability, follow-up booking and the lab definition choice. Database tests cover the corresponding permissions and record history. Full live UI acceptance remains pending.

A file whose upload succeeded can retry attachment with the same path and request ID while the dialog remains open. If the dialog closes first, an administrator may need to reconcile the object. Printing requires server authorization before the dialog. The audit entry denotes a print request. The app reports cancellation when the platform returns it. Receipts resolve MR and invoice numbers. Helvetica Unicode warnings remain, so verify Urdu output before clinical use.

Staff creation, reset and bootstrap issue unique credentials for mandatory setup within 72 hours. Bootstrap only displays its password in a private interactive terminal. Do not redirect its output. The demo checker now probes all seven functions and does not guess an administrator password.

## Hosted findings

Read-only SQL explicitly targeted `wcqupnyrowjovqabocrr`, the project shared by the app files and demo script. The shell and linked CLI target differ. No deployment, schema change, account creation, data seeding or foreign key removal occurred.

- All 33 application tables have RLS enabled. The project had zero Auth users, staff profiles and patient rows at review time.
- The [post-migration checks](POST_MIGRATION_CHECK.sql) passed 16 of 18 checks. The two differences are 153 foreign keys versus 89 expected, and 13 NO ACTION rules versus none expected.
- The [comparison](FOREIGN_KEY_REVIEW.sql) found all 89 expected keys plus 63 additional copies of existing relationships, including the 13 NO ACTION rules. The remaining additional key is `laboratory.lab_results.lab_results_specimen_id_order_item_id_fkey`. It restricts `(specimen_id, order_item_id)` to the matching pair in `laboratory.lab_specimens`. All 90 distinct relationships have a validated RESTRICT constraint. Preserve the pairing check during review. The existing 89-key cleanup script is unsuitable for this inventory.
- The migration 109 session helper and the cron catalog are absent. The seven application schemas returned HTTP 406. All seven function routes returned HTTP 404. The CLI reported no deployed functions and no HMS server secret.
- Confirm the hosted target before changes. Apply only the reviewed onboarding migration after checking prerequisites. Verify its final SELECT, configure the server secret, deploy all seven handlers, review API grants and expose only the intended schemas. Then verify the [staff staging checklist](STAFF_STAGING.md) with synthetic accounts. Review scheduled escalation separately.

Local tests do not establish hosted authorization, real staff sessions, printing on physical hardware, cross-device concurrency or backup recovery.
