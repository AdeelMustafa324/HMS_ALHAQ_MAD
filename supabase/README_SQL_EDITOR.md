# New database setup and SQL review

Status update, 15 December 2026: the owner reports migrations 100-108 completed in Supabase SQL Editor. The reviewing agent reran local tests only. Start with [POST_MIGRATION_CHECK.sql](../docs/POST_MIGRATION_CHECK.sql) and [PROJECT_REVIEW.md](../docs/PROJECT_REVIEW.md); do not replay the fresh-install set. The setup sequence below remains reference for a new installation. The old app and SQL are preserved under `legacy/`; do not apply that SQL to the redesigned database.

Read [RUN_ORDER.md](RUN_ORDER.md) for each file's purpose, risks, verification SQL and rollback note. The complete fresh-install set is 100-109; run all ten before bootstrapping staff or exposing the API.

## Current onboarding update

For a fresh installation include 109 after 108. For the existing project use the [maintenance instructions](RUN_ORDER.md) and apply only 109 for onboarding. The [current README](../README.md) supersedes the five-function deployment and manual profile-creation instructions below. Deploy seven functions including complete-first-login and rename-staff. Migration 109 provisions profiles within the Auth transaction.

## Review each file before applying

| Order | File | Changes |
|---|---|---|
| 1 | `migrations/100_new_schema_contract.sql` | Baseline tables in seven schemas, owner-approved username/staff messages, foreign keys, status checks, uniqueness and RLS enabled. Compare against `docs/schema_contract.json` and the actual new database first. |
| 2 | `migrations/101_access_and_integrity.sql` | Active-account/password helpers, role/assignment read policies, immutable-record triggers and audit events. Clinical/patient/lab/message audit contents are redacted so administrators cannot read them indirectly. |
| 3 | `migrations/102_workflow_commands.sql` | Transactional commands for setup, patients, queues, beds, notes, allergies, handovers, orders, laboratory, cash, invoices, notifications and documents. Retries reuse audit request IDs. |
| 4 | `migrations/103_read_models_and_rpc.sql` | Security-invoker boards, nursing tasks, critical-first notification views, counts, invoice dues, RPC wrappers and explicit grants. Defines the critical escalation function. |
| 5 | `migrations/104_staff_provisioning.sql` | Service-only atomic profile/doctor provisioning and deletion of unused staff subject to RESTRICT history checks. |
| 6 | `migrations/105_private_storage.sql` | Private `patient-documents` bucket, 10 MB PDF/JPEG/PNG limits and assignment-based insert/read policies. No app overwrite/delete policy. |
| 7 | `migrations/106_completion_workflows.sql` | Explicit order amendment/stop fields, medication schedules, nurse ward membership, flag override provenance, caller-RLS search, consultation charges and slip auditing. Wraps the original dispatcher; no live deployment. |
| 8 | `migrations/107_history_and_dashboards.sql` | Assignment-scoped clinical timelines, aggregate ward/KPI summaries, readable order selection and medication schedule review views. |
| 9 | `migrations/108_database_hardening.sql` | Final constraints, restricted history, corrections, roles, critical fallback, charge claims/tariff, counters, indexes, document parity and serialized command wrapper. |

These drafts were revised during the continuation. If earlier versions have already been applied, compare installed functions/policies first and prepare a reviewed incremental change. Do not replay the entire set blindly: policy creation is deliberately not an automatic replacement of existing policies. `CREATE TABLE IF NOT EXISTS` also does not repair incompatible columns or constraints.

## Connection sequence

1. Compare the existing new schema with the reference contract. Review each SQL file, then apply it in dependency order using the new staging project's SQL Editor. Keep its results for the integration audit.
2. Verify every application table has RLS enabled and inspect existing policies. Expose the seven schemas in API settings only after the reviewed permissions are in place. No application access is granted to `anon`.
3. Deploy `complete-first-login`, `rename-staff`, `create-staff`, `reset-password`, `set-staff-status`, `delete-staff` and `change-own-password`. Configure `HMS_SUPABASE_SECRET_KEY` only on the server. Each handler validates the Auth token and active profile; admin operations also require the password-change gate to be cleared.
4. Bootstrap the administrator, sign in and change its temporary password. Configure departments and active staff, then doctors, wards, rooms, beds, nurse ward memberships, services and approved lab test components. A separate lab user must verify/release a result.
5. Configure the three public Flutter values shown in the root README and run the staging acceptance checklist in `docs/IMPLEMENTATION_PLAN.md`.
6. After reviewing scheduler access, review and run `CRITICAL_ESCALATION_CRON.sql` to schedule `common.escalate_critical_results()` every minute in the staging project. It alerts eligible lab users after 15 minutes without acknowledgment. The SQL drafts do not install a scheduler; creating the function alone does not run escalation.

The app refreshes records every 30 seconds, with manual refresh and retry. Notifications are sorted with pending critical alerts first, and reading one does not acknowledge it.

## What the local tests establish

`npm run test:db` applies all nine migrations to a disposable PGlite database. Minimal `auth` and `storage` catalogs support permission checks but do not emulate the Supabase services. Tests check sequential collision rejection, not two real simultaneous sessions. Validate concurrency, function invocation, private upload/signed URLs, password resets, account deactivation and reconnect against the new staging project before production.

Clinical audit rows retain actor, action, table, key and field names without clinical values. Command audit rows retain the retry fingerprint and result; clinical/patient/lab/common free-text reasons are not exposed in the administrator audit log. This intentionally avoids providing administrators with clinical content through audit details.


## Feature extension review notes

Migration 106 renames the original internal dispatcher to `execute_command_v1` and installs the wrapper. It is not intended to be replayed. Review/apply it once after 100-105. If any previous draft has already been applied, compare versions first; the immutable-order guard in 101 now allows only status/stop-provenance changes to signed orders. Never skip that guard update when migrating an existing staging install.

Medication schedules are explicit, fixed intervals with inclusive start/end times. Existing signed medication orders without schedules need clinician review and replacement orders; the software does not infer schedules from free text. Ward membership is backfilled from existing active allocations, then maintained through Admin/Head Nurse controls.

`security.search_records` is SECURITY INVOKER. It only accepts application schemas, quotes identifiers, uses bound search parameters, and retains the caller's table grants and RLS. All new tables have RLS and SELECT-only application grants; writes use the command dispatcher.

Reasons remain recoverable by assigned clinicians in `clinical.encounter_history`. See [the fixed findings](../docs/DATABASE_FIXES.md) and [concurrency acceptance](../docs/DATABASE_CONCURRENCY.md). Both reception and billing collect cash; admission requires doctor approval; bed-day charges use occupied time and the highest patient/day rate, finalized after Karachi midnight.
