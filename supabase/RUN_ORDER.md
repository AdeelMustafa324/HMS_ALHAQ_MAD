# SQL Editor run order — fresh staff-only database

For a fresh project, use migration files 100 through 127 in numeric order. The [designated staging project](../Documents/findings%20solutions/Done%20work/Deployment.md) reached 123 on 23 December 2026 and [126 on 24 December](../Documents/findings%20solutions/Done%20work/Deployment-126.md). [Revision 127](../docs/ROOM_AND_TYPE_REVIEW.md) is installed there too. Do not replay earlier migrations on that project. Check [installed objects](../docs/POST_MIGRATION_CHECK.sql) and [staging access](../docs/WEB_STAGING_CHECK.sql) before any further upgrade.

At 127, the [schema contract](../docs/schema_contract.json) covers **39 application tables** and **119 foreign keys**. [SCHEMA_CONSTRAINTS.json](../docs/SCHEMA_CONSTRAINTS.json) records the locally installed constraints. For a comparison at 123, set the target in the catalog check to 123 and stop at the 123 boundary in the orphan check. The foreign key reference includes nine relationships introduced after 123.

For a new installation, wait for all 24 transactions to commit before provisioning staff or exposing schemas. Earlier files call helpers installed by 108. For an existing project, check the installed versions and run only the missing migrations. The [orphan diagnostics](../docs/DATABASE_ORPHAN_CHECK.sql) are read-only.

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

On an existing installation through 113, start with [114](migrations/114_input_validation.sql). It checks new form submissions at the command dispatcher and new or changed staff fields during provisioning. Existing records are left in place. The migration preserves the public RPC signatures and revokes application access to the private functions. Run the current [read-only catalog checks](../docs/POST_MIGRATION_CHECK.sql) after 123.

The matching staff function changes are in `create-staff`, `rename-staff`, `change-own-password` and `complete-first-login`, with the shared `_shared/admin_auth.ts` helper. Redeploy the staff functions together to use the same shared validation. The Flutter web build does not deploy SQL or functions.

Verify the installed catalog and orphan counts. Run `npm run test:workspaces` using the configured synthetic accounts. The optional maintenance scripts are separate from this installation path. No foreign key cleanup was performed on staging.


## 115_hospital_setup.sql

[115](migrations/115_hospital_setup.sql) introduces department types, room capacity, setup checks and a room lock for bed inserts and moves. Existing rooms start at the larger of four or their current bed count. Rooms over 50 cause the transaction to roll back for review. No beds are removed. Check inferred department types, existing room categories and local overrides before rollout. Device settings are not copied to the shared database. Once shared columns exist, they take precedence.

The local restore suite exercises the new migration in a disposable database. It makes no changes to staging.

## 116_workspace_validation.sql

[116](migrations/116_workspace_validation.sql) follows 115. It validates contact and component names, specimen types and consultation departments. The handover picker reads only eligible colleagues for the current nurse's admissions. The database checks eligibility again when saving and signing a handover. Existing records stay in place. The local Chrome suite uses synthetic responses and the restore suite exercises the database rules independently.

## 117_workflow_consistency.sql

Apply [117](migrations/117_workflow_consistency.sql) once after 116. It guards department changes, checks patient appointment conflicts across doctors and verifies consultation recipients at signing. It also checks paired blood pressure values, uses a 0 to 10 pain scale and requires the last dose to fall on the entered interval. For a single dose, enter the same first and last time.

Existing records remain unchanged by 117. The practice server upgrades an existing 116 database in sequence on startup.

## 118 and 119 · Reception, care transitions, placement and nursing

1. On an installation through 117, take a restorable backup and rehearse on a copy. Run the [read-only conflict and historical work report](../docs/CARE_UPGRADE_CHECK.sql). Resolve duplicate tickets, admissions or active bed claims with the responsible staff before proceeding. The migration stops on these three conflicts. It never chooses which record to keep.
2. Review existing work with clinical owners. Historical signed consultation requests become requested or accepted based on their recorded acceptance. A withdrawn latest triage assessment on a current visit is flagged for review. Corrected medication outcomes will appear for retrospective review. Cancel and rebuild any old draft nursing amendment that lost a planned time. Review historical follow-up dispositions separately because they contain no reliable requested date. Existing closed visits are preserved.
3. During the upgrade, pause old clients and apply [118](migrations/118_care_transitions.sql) then [119](migrations/119_care_worklists.sql). An interrupted run after 118 should resume from 119 after checking the installed objects. Each migration commits separately.
4. Continue through 120 before running the laboratory and notification checks. Keep older clients paused until the matching database and Flutter revisions are ready.

For local verification use `npm run test:db` and `npm run test:restore`. The separate local practice client uses `npm run practice:build`. Its server upgrades stored practice records on the next start. To test only disposable records, run `npm run care:build` followed by `npm run test:workflows:web`. The test runner starts and stops a temporary server on port 5244 for each suite.

## 120 · Ward assignment

Apply [120](migrations/120_ward_assignment.sql) after 119. The matching head nurse form sends the previous nurse in `expected_nurse_id`. An empty value means the placement was unassigned when opened. A stale form must refresh before replacing a nurse. The existing ward membership and outgoing draft checks still apply.

## 121–123 · Laboratory and notifications

1. On a restorable copy at revision 120, run the [read-only upgrade report](../docs/RESULT_UPGRADE_CHECK.sql). Its nine counts can overlap. Review verified reports awaiting release, incomplete definitions, previous rejections, existing follow-up decisions, outstanding critical alerts and older notices with no unique source.
2. Apply [121](migrations/121_result_verification.sql) for revision checks and replacement specimens, [122](migrations/122_result_followup.sql) for report history and assigned work, then [123](migrations/123_notification_work.sql) for task links and critical warnings. Check the installed revision after any interruption. Each migration commits separately.
3. Review historical repeat and follow-up decisions in **Result follow-up**. Assign an eligible doctor and due time. Check the laboratory pending list for earlier rejections. Confirm that critical alerts reach current staff and that older ambiguous notices offer no direct action. Verify the escalation schedule separately.
4. Run the [post-migration checks](../docs/POST_MIGRATION_CHECK.sql) with target 123. Check all 19 results and rehearse the [laboratory](../Documents/findings%20solutions/Done%20work/05-laboratory.md) and [notification](../Documents/findings%20solutions/Done%20work/06-notifications.md) workflows with the matching Flutter build and test accounts. If rehearsal fails, restore the copy and its matching client before retrying.

## 124–126 · Identity, procedures and billing

1. Rehearse on a restorable copy at 123. Run the [upgrade inventory](../docs/BILLING_UPGRADE_CHECK.sql) as the owner. Review exceptions, retain historical references and compare issued totals, payments and allocations before and after. Two eligible Billing accounts are needed to complete approvals. Confirm the [proposed billing rules](../Documents/findings%20solutions/Done%20work/07-billing.md) and procedure scope with service owners.
2. Pause writes. Apply [124](migrations/124_patient_identity.sql) for staff search, identity and document lists, [125](migrations/125_doctor_procedures.sql) for order checks and procedures, then [126](migrations/126_billing_workflows.sql) for numbering, tariffs, settlement and reviews. Each file commits separately. Inspect installed objects after any interruption. Do not replay committed steps.
3. Run the [catalog check](../docs/POST_MIGRATION_CHECK.sql) with target 126, the [orphan check](../docs/DATABASE_ORPHAN_CHECK.sql), [billing reconciliation](../docs/BILLING_RECONCILIATION.sql) and [web checks](../docs/WEB_STAGING_CHECK.sql). Compare inherited constraints separately. Review any older multiple visit fees before issuing drafts. Preserve historical prices and names of original printed references.
4. Test the matching client with separate staff sessions. Check a patient correction during order signing, an expired document link, an edited draft during issue, a second-person refund and the resulting PDFs. Older builds lack the required invoice revision and total. Keep old clients offline during cutover. On failure, restore the rehearsed backup and its matching client together.

## 127 Room numbers and quantities

Pause writes and back up the database before applying [127](migrations/127_room_numbers_and_quantities.sql) on a separate revision 126 installation. Review this query with ward administrators first.

```sql
select ward_id, id, room_number from hospital.rooms
where room_number !~ '^[1-9][0-9]{0,3}$'
order by ward_id, room_number;
```

Resolve each flagged label with a unique number in its ward. Preserve IDs and bed links. The migration stops on unresolved labels and quantities that would lose precision. It recreates dependent views in one transaction and requires their owner to run the migration. Review any extra dependencies or nonstandard permissions before retrying. Run [the type checks](../docs/ROOM_AND_TYPE_CHECK.sql), the orphan checks and billing reconciliation after committing. Deploy the matching web client.
