# SQL Editor run order — fresh staff-only database

For a fresh project, use migration files 100 through 117 in numeric order. The synthetic project already had 100 through 108 installed. During the 21 December web build, 109 through 113 were applied individually after inspection. Do not replay these files on that project. See the [staging verification](../docs/VERIFICATION_2026-12-21.md) and [post-migration checks](../docs/POST_MIGRATION_CHECK.sql).

There are **33 application tables**: the original 31 including earlier extensions, plus the explicitly requested restricted clinical history and a yearly MR counter. The exported [schema contract](../docs/schema_contract.json) covers every column and all **89 foreign keys**: the 72 original relationships, 10 earlier extension relationships, and 7 new relationships. All FK deletion actions are RESTRICT. [SCHEMA_CONSTRAINTS.json](../docs/SCHEMA_CONSTRAINTS.json) records the actual locally installed constraints.

Do not bootstrap staff, invoke commands or expose schemas until **all seventeen migrations** have committed. Functions in earlier files intentionally call helpers installed by 108. Each file uses a transaction. This set targets an empty application database; it is not an incremental upgrade script. [Orphan diagnostics](../docs/DATABASE_ORPHAN_CHECK.sql) are read-only preparation for a possible future incremental migration, not permission to delete invalid data.

## 100_new_schema_contract.sql

Purpose: create 29 baseline/application-message tables, all 72 original foreign keys, initial checks, unique indexes and RLS.
Risk: pre-existing incompatible tables or duplicate data cause failure. FKs retain Auth/staff/history references.
Read-only verification:

```sql
select count(*) as expected_72_core_fks_plus_2_message_fks
from pg_constraint c join pg_namespace n on n.oid=c.connamespace
where c.contype='f' and n.nspname in ('security','hospital','patient','clinical','laboratory','finance','common');
```

Rollback: a failed transaction rolls back automatically. After commit on a disposable empty project, restore/recreate the empty project; do not cascade-drop populated schemas.

## 101_access_and_integrity.sql

Purpose: active/password helpers, role/assignment RLS, audit redaction and signed-record protection. Clinical assignment does not inherit receptionist/billing visibility.
Risk: existing policies may broaden access; policy creation is deliberately not a blind replacement. The mixed-role cases are covered by regression A04.
Read-only verification:

```sql
select schemaname,tablename,policyname,qual from pg_policies
where schemaname in ('security','hospital','patient','clinical','laboratory','finance','common')
order by 1,2,3;
```

Rollback: transaction rollback on failure; otherwise restore the preceding empty-project snapshot. Removing RLS to fix access is not a rollback strategy.

## 102_workflow_commands.sql

Purpose: existing transactional workflows and internal dispatcher. Preserves hms_command payload conventions, adds admission fields, approved lab-definition snapshots, occupied_at handling and both cash-collection roles.
Risk: do not invoke before 108. Admission now requires reason, expected_ward_type and admission_urgency; the existing form is updated.
Read-only verification:

```sql
select to_regprocedure('security.execute_command(text,text,jsonb)');
select proname,prosecdef,proconfig from pg_proc
where pronamespace='security'::regnamespace and proname='execute_command';
```

Rollback: transaction rollback on failure; otherwise restore previous migration definitions on an empty installation. Do not remove financial/history guards from a populated install.

## 103_read_models_and_rpc.sql

Purpose: compatible read models, seven hms_command(text,jsonb) gateways, explicit grants and the 15-minute critical escalation function.
Risk: this creates the escalation function, not its schedule. Permissions are finalized by 108.
Read-only verification:

```sql
select n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where p.proname='hms_command' order by 1;
```

Rollback: transaction rollback; otherwise restore the previous empty installation. Do not leave callable gateways while removing their authorization helpers.

## 104_staff_provisioning.sql

Purpose: atomic profile/doctor provisioning after Auth creation, service-only lifecycle RPCs.
Risk: Auth is an external service; SQL rollback does not roll back an Auth API request. Edge creation compensates failed SQL creation. Deletion is blocked by historical FKs.
Read-only verification:

```sql
select has_function_privilege('authenticated','security.provision_staff(uuid,jsonb,jsonb)','execute') as must_be_false,
       has_function_privilege('service_role','security.provision_staff(uuid,jsonb,jsonb)','execute') as must_be_true;
```

Rollback: transaction rollback; use reviewed Auth cleanup only for an unused identity, never historical staff. After 108, remove_unused_staff also lists active blockers.

## 105_private_storage.sql

Purpose: private patient-documents bucket with size/type limits and initial policies.
Risk: existing buckets can have other policies. 108 replaces these HMS policies with matching metadata/order-aware upload/read rules. Upload and metadata finalization remain separate calls with safe reconciliation on failure.
Read-only verification:

```sql
select id,public,file_size_limit,allowed_mime_types from storage.buckets where id='patient-documents';
select policyname,cmd,qual,with_check from pg_policies where schemaname='storage' and tablename='objects';
```

Rollback: transaction rollback. Do not delete a bucket containing clinical files; restore policy definitions and preserve objects.

## 106_completion_workflows.sql

Purpose: order amendments/stops, explicit medication schedules, ward memberships, flag overrides and search.
Risk: renames the first dispatcher; not replayable. Existing signed schedules are not inferred from text. Only fixed intervals are supported.
Read-only verification:

```sql
select to_regclass('clinical.medication_schedules'),to_regclass('hospital.nurse_ward_memberships'),
       to_regprocedure('security.execute_command_v1(text,text,jsonb)');
```

Rollback: transaction rollback. Once orders or schedules exist, use a forward migration; do not discard schedule/history columns.

## 107_history_and_dashboards.sql

Purpose: existing timeline, KPI, ward and schedule views. Keeps current UI data sources.
Risk: view permissions and RLS must be checked with real staff sessions, not only the database owner.
Read-only verification:

```sql
select n.nspname,c.relname,c.reloptions from pg_class c join pg_namespace n on n.oid=c.relnamespace
where c.relkind='v' and c.relname in ('encounter_timeline','ward_summary','dashboard','schedule_board');
```

Rollback: transaction rollback or restore previous view definitions. No table data is dropped.

## 108_database_hardening.sql

Purpose: final constraints, restricted history, corrections, role combinations, department-safe transfer, clinical assignment, critical fallback/resolution, staff blockers, source claims, one patient/day tariff, counters, indexes and final command wrapper.
Risk: deliberately serializes supported writers using a transaction advisory mutex. Throughput is bounded by the longest write transaction; benchmark before production. Bed charges finalize after Karachi midnight to determine the maximum across all transfers/readmissions in that calendar day. No reserved time is charged. Original records and issued invoice lines remain immutable.
Read-only verification:

```sql
select count(*) as expected_33_tables from pg_tables
where schemaname in ('security','hospital','patient','clinical','laboratory','finance','common');
select count(*) as expected_89_fks from pg_constraint c join pg_namespace n on n.oid=c.connamespace
where c.contype='f' and n.nspname in ('security','hospital','patient','clinical','laboratory','finance','common');
select to_regclass('clinical.encounter_history'),to_regclass('patient.mr_counters');
select has_function_privilege('authenticated','security.execute_command(text,text,jsonb)','execute') as must_be_false;
select has_function_privilege('authenticated','finance.charge_rows_internal()','execute') as must_be_false;
```

Rollback: transaction rollback on failure. After clinical/financial use, restore a tested backup or make a reviewed forward correction; do not drop history, claims, counters or FK constraints to bypass errors.

## Separate, optional execution after verification

[CRITICAL_ESCALATION_CRON.sql](CRITICAL_ESCALATION_CRON.sql) installs one named job every minute. It is deliberately outside migrations and never loaded by PGlite. Owner reviews and runs it only after all migrations and authorization checks. Verify both cron.job and cron.job_run_details; function existence alone proves no execution.

After the entire set: run [catalog review SQL](../docs/DATABASE_CATALOG_REVIEW.sql), inspect schema/API exposure and existing policies, then perform [manual concurrency/service acceptance](../docs/DATABASE_CONCURRENCY.md). Real Auth/PostgREST/Storage/cron and backup/restore remain staging checks.

RPC signatures remain unchanged: each schema's hms_command(p_action text,p_payload jsonb), security.search_records(text,text,text,integer,jsonb), and existing staff provisioning/deletion interfaces. New action names do not change that gateway signature. A service-only set_staff_status(uuid,text) RPC replaces the Edge Function's direct table update.

## Existing test project only

The supplied inventory has 63 pairs. Removing one from each leaves 153 - 63 = 90, one above the 89 relationships in the fresh contract. Local installs create each once. On 21 December the hosted review identified the extra relationship as the composite laboratory specimen and order key. Each of the 13 NO ACTION copies also has a validated RESTRICT counterpart. Retain the composite relationship.

1. Run [002](maintenance/002_non_restrict_foreign_keys_review.sql) first and save all rows before changing anything. Run [the comparison](../docs/FOREIGN_KEY_REVIEW.sql) in the same SQL Editor. Both are read-only and require no rollback. Check for 13 action deviations and inspect additional, missing and changed definitions. Share both outputs for review. A non-RESTRICT delete action alone does not establish a duplicate.
2. The installed 153-key inventory requires no change for the current web build. The optional maintenance script below targets a different inventory. [001](maintenance/001_remove_duplicate_foreign_keys.sql) deliberately aborts on 153. It accepts exactly 152 keys with the 63 specified pairs. It takes exclusive locks, checks every pair before DDL, preserves RESTRICT and prefers the migration name on ties. Run during downtime with a snapshot and a client that captures NOTICE output. If notices are unavailable, save equivalent restore statements using the query below before running. Unexpected definitions, timeout or post-check failure abort the transaction. After commit, rollback by running the saved ADD CONSTRAINT statements for the dropped names only in one transaction. Do not recreate surviving constraints.
3. Recheck with 002, the comparison and [the summary](../docs/POST_MIGRATION_CHECK.sql). Any retained legacy name needs review even if the definition matches. Do not run maintenance on fresh projects.

```sql
-- Save before 001 for rollback. Filter to names actually dropped before replaying.
select format('alter table %s add constraint %I %s;',conrelid::regclass,conname,pg_get_constraintdef(oid)) as restore_sql
from pg_constraint where contype='f' and connamespace in
(select oid from pg_namespace where nspname in ('security','hospital','patient','clinical','laboratory','finance','common'));
-- Verify after 001. Expect 89, 89. Review 002 separately for delete actions.
select count(*), count(distinct (conrelid,conkey,confrelid,confkey))
from pg_constraint where contype='f' and connamespace in
(select oid from pg_namespace where nspname in ('security','hospital','patient','clinical','laboratory','finance','common'));
```

## 109_staff_onboarding.sql

Apply [109](migrations/109_staff_onboarding.sql) once after 108, before deploying the new handlers. This is independent of duplicate cleanup. It adds the username limit, restrictive access policies and a deferred Auth trigger. The trigger runs inside the Auth transaction and uses the existing provision_staff RPC. Failed profile, credential or audit writes abort the Auth change. The migration requires permission to install a trigger on auth.users and manage auth.sessions. Existing usernames over 30 characters block installation. Pending legacy accounts without an expiry need an administrator reset. Verify with the final SELECT in 109 and the staging checklist. Keep a pre-change snapshot. Restore it with matching client and functions before use if needed. After onboarding use a forward repair to preserve staff history.

```sql
select tgname,tgenabled from pg_trigger where tgrelid='auth.users'::regclass and tgname='hms_staff_event';
select count(*) from pg_policies where policyname='staff_ready' and permissive='RESTRICTIVE';
select has_function_privilege('authenticated','security.failed_setup(uuid)','execute');
-- Expect one enabled trigger, 33 restrictive policies and false.
```

## 110 through 113

- [110](migrations/110_align_existing_installation.sql) checks the existing business constraints before aligning legacy checks and receipt numbering. It stops if the receipt column is missing on a populated table. Review existing receipts before any backfill.
- [111](migrations/111_staff_session_lifecycle.sql) retires sessions on access changes and protects the last administrator. The triggers require Auth schema access.
- [112](migrations/112_workspace_read_models.sql) adds ten caller-scoped views for orders, laboratory work, payment history, documents and staff.
- [113](migrations/113_visit_choices.sql) adds five caller-scoped appointment, bed and nurse views. Keep the underlying grants and RLS policies in place.

## 114_input_validation.sql

On an existing installation through 113, start with [114](migrations/114_input_validation.sql). It checks new form submissions at the command dispatcher and new or changed staff fields during provisioning. Existing records are left in place. The migration preserves the public RPC signatures and revokes application access to the private functions. Run the [read-only catalog checks](../docs/POST_MIGRATION_CHECK.sql) after 116. The updated catalog checks require 116.

The matching staff function changes are in `create-staff`, `rename-staff`, `change-own-password` and `complete-first-login`, with the shared `_shared/admin_auth.ts` helper. Redeploy the staff functions together to use the same shared validation. The Flutter web build does not deploy SQL or functions.

Verify the installed catalog and orphan counts. Run `npm run test:workspaces` using the configured synthetic accounts. The optional maintenance scripts are separate from this installation path. No foreign key cleanup was performed on staging.


## 115_hospital_setup.sql

[115](migrations/115_hospital_setup.sql) introduces department types, room capacity, setup checks and a room lock for bed inserts and moves. Existing rooms start at the larger of four or their current bed count. Rooms over 50 cause the transaction to roll back for review. No beds are removed. Check inferred department types, existing room categories and local overrides before rollout. Device settings are not copied to the shared database. Once shared columns exist, they take precedence.

The local restore suite exercises the new migration in a disposable database. It makes no changes to staging.

## 116_workspace_validation.sql

[116](migrations/116_workspace_validation.sql) follows 115. It validates contact and component names, specimen types and consultation departments. The handover picker reads only eligible colleagues for the current nurse's admissions. The database checks eligibility again when saving and signing a handover. Existing records stay in place. The local Chrome suite uses synthetic responses and the restore suite exercises the database rules independently.

## 117_workflow_consistency.sql

Apply [117](migrations/117_workflow_consistency.sql) once after 116. It guards department changes, checks patient appointment conflicts across doctors and verifies consultation recipients at signing. It also checks paired blood pressure values, uses a 0 to 10 pain scale and requires the last dose to fall on the entered interval. For a single dose, enter the same first and last time.

Existing records remain unchanged. Run `npm run test:restore` to verify the migration locally. The practice server upgrades its local version 116 database on the next start. Rebuild the practice client with `npm run practice:build` for the updated form checks.
