-- Read only. Run as the project owner after 123 or 126. This file recognizes
-- the installed generation. Check the exact target in POST_MIGRATION_CHECK.sql.
-- Keep POST_MIGRATION_CHECK.sql and FOREIGN_KEY_REVIEW.sql for baseline comparisons.
-- No staff names, identities, paths or patient values are returned.
with baseline as (
 select case when to_regclass('clinical.note_board') is null then 37 else 39 end as tables
), app as (
 select oid from pg_namespace where nspname in ('security','hospital','patient','clinical','laboratory','finance','common')
), links as (
 select conrelid,confrelid,conkey,confkey,bool_or(confdeltype='r' and convalidated) as protected
 from pg_constraint where contype='f' and connamespace in (select oid from app)
 group by conrelid,confrelid,conkey,confkey
), expected(name) as (
 values ('clinical.item_board'),('clinical.medication_history'),('laboratory.specimen_board'),
 ('laboratory.result_board'),('laboratory.component_board'),('finance.receipt_board'),('finance.line_board'),
 ('common.document_board'),('security.nurse_directory'),('security.head_nurse_directory'),
 ('patient.awaiting_bed'),('patient.bed_choices'),('patient.bed_history'),
 ('patient.appointment_board'),('patient.assignment_choices'),
 ('patient.encounter_board'),('patient.bed_board'),('patient.booking_impact'),('patient.follow_up_board'),
 ('clinical.consult_board'),('clinical.dose_review_board'),('clinical.nursing_tasks'),
 ('clinical.order_directory'),('clinical.draft_order_choices'),('clinical.transition_review'),
 ('laboratory.pending_orders'),('laboratory.review_snapshot'),
 ('common.result_owner_choices'),('common.result_worklist'),('common.repeat_order_choices'),
 ('common.result_inbox'),('common.report_details'),('common.notification_board'),('common.notification_summary')
 union all select name from (values
 ('clinical.note_board'),('clinical.observation_board'),('clinical.procedure_board'),('patient.checkout_bed'),
 ('finance.invoice_review'),('finance.receipt_review'),('finance.allocation_board'),('finance.approval_board'),
 ('finance.bed_reconciliation'),('finance.unbilled_charges'),('finance.fee_choices')
 ) additions(name) where (select tables from baseline)=39
), checks(name,expected,actual) as (
 select 'table RLS enabled',(select tables from baseline),count(*) from pg_class where relnamespace in (select oid from app) and relkind='r' and relrowsecurity
 union all select 'restrictive setup policies',(select tables from baseline),count(*) from pg_policies join pg_namespace n on n.nspname=schemaname
 where policyname='staff_ready' and permissive='RESTRICTIVE' and n.oid in (select oid from app)
 union all select 'enabled Auth and access triggers',4,count(*) from pg_trigger
 where tgname in ('hms_staff_event','hms_access_changed','hms_password_changed','hms_verify_alias') and tgenabled='O'
 and tgrelid in ('auth.users'::regclass,'security.profiles'::regclass)
 union all select 'relationships without validated RESTRICT',0,count(*) from links where protected is not true
 union all select 'staff direct writes',0,count(*) from pg_class where relkind in ('r','v','p') and relnamespace in (select oid from app)
 and (has_table_privilege('authenticated',oid,'INSERT,UPDATE,DELETE,TRUNCATE') or has_table_privilege('anon',oid,'INSERT,UPDATE,DELETE,TRUNCATE'))
 union all select 'caller-scoped workspace views',(select count(*) from expected),count(*) from expected e join pg_class c on c.oid=to_regclass(e.name)
 where c.relkind='v' and c.reloptions @> array['security_invoker=true'] and has_table_privilege('authenticated',c.oid,'SELECT')
 and not has_table_privilege('anon',c.oid,'SELECT')
 union all select 'missing uploaded files',0,count(*) from common.patient_documents d
 where not exists(select from storage.objects o where o.bucket_id='patient-documents' and o.name=d.file_path)
 union all select 'unattached files',0,count(*) from storage.objects o
 where o.bucket_id='patient-documents' and not exists(select from common.patient_documents d where d.file_path=o.name)
 union all select 'duplicate active bed occupancies',0,count(*) from
 (select bed_id from patient.bed_allocations where end_at is null and status in ('reserved','occupied') group by bed_id having count(*)>1) dup
 union all select 'overallocated receipts',0,count(*) from finance.receipt_board where advance<0
 union all select 'release without independent verification',0,count(*) from laboratory.lab_results r
 where r.status in ('released','amended') and (r.verified_by is null or r.verified_by=r.entered_by)
 union all select 'audit entries with secret fields',0,count(*) from security.audit_logs
 where changes::text ~* '"(password|access_token|refresh_token|secret|one_time_password)"\s*:'
 union all select 'active minute escalation jobs',1,count(*) from cron.job where command ilike '%escalate_critical_results%' and active and schedule='* * * * *'
)
select name,expected,actual,actual=expected as passed from checks order by name;
