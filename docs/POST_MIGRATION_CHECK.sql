-- READ ONLY: run once in the intended Supabase SQL Editor after migrations 100-116.
-- Returns check_name, expected, actual, passed. All rows should pass on a fresh baseline.
-- Counts are diagnostic: investigate differences; do not drop extra objects to force a pass.
-- Catalog/configuration only; no patient rows or secrets are read.
-- This does NOT test Data API exposure, real role sessions, Edge deployment or cron execution.
begin transaction read only;
with
schemas(name) as (
 values ('security'),('hospital'),('patient'),('clinical'),('laboratory'),('finance'),('common')
),
app_tables as (
 select c.oid,c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname in (select name from schemas) and c.relkind in ('r','p')
),
app_fks as (
 select c.* from pg_constraint c join app_tables t on t.oid=c.conrelid where c.contype='f'
),
app_views as (
 select c.reloptions from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname in (select name from schemas) and c.relkind='v'
),
gateways as (
 select to_regprocedure(name||'.hms_command(text,jsonb)') as oid from schemas
),
internal_functions as (
 select to_regprocedure(signature) as oid from (values
 ('security.execute_command(text,text,jsonb)'),
 ('security.execute_command_v1(text,text,jsonb)'),
 ('security.execute_command_v2(text,text,jsonb)'),
 ('security.execute_command_v3(text,text,jsonb)'),
 ('security.validate_input(text,text)'),
 ('security.validate_input_v1(text,text)'),
 ('clinical.check_handover_recipient()'),
 ('finance.check_consultation_department()'),
 ('security.validate_staff_input()'),
 ('hospital.guard_setup()'),
 ('hospital.infer_department_type(text,text)'),
 ('finance.charge_rows_internal()'),
 ('security.command_lock()')) f(signature)
),
staff_functions as (
 select to_regprocedure(signature) as oid from (values
 ('security.provision_staff(uuid,jsonb,jsonb)'),
 ('security.set_staff_status(uuid,text)'),
 ('security.remove_unused_staff(uuid)')) f(signature)
),
checks(check_name,expected,actual) as (
 select 'application_tables',33::bigint,count(*) from app_tables
 union all select 'tables_without_RLS',0,count(*) from app_tables where not relrowsecurity
 union all select 'application_foreign_keys',89,count(*) from app_fks
 union all select 'foreign_keys_without_RESTRICT_delete',0,count(*) from app_fks where confdeltype<>'r'
 union all select 'unvalidated_foreign_keys',0,count(*) from app_fks where not convalidated
 union all select 'views_without_security_invoker',0,count(*) from app_views where not coalesce(reloptions @> array['security_invoker=true'],false)
 union all select 'command_gateways_present',7,count(oid) from gateways
 union all select 'command_gateways_authenticated_execute',7,count(*) from gateways where coalesce(has_function_privilege('authenticated',oid,'execute'),false)
 union all select 'command_gateways_anon_execute',0,count(*) from gateways where coalesce(has_function_privilege('anon',oid,'execute'),false)
 union all select 'internal_functions_present',13,count(oid) from internal_functions
 union all select 'internal_functions_app_execute',0,count(*) from internal_functions where coalesce(has_function_privilege('authenticated',oid,'execute'),false) or coalesce(has_function_privilege('anon',oid,'execute'),false)
 union all select 'staff_functions_present',3,count(oid) from staff_functions
 union all select 'staff_functions_service_execute',3,count(*) from staff_functions where coalesce(has_function_privilege('service_role',oid,'execute'),false)
 union all select 'staff_functions_app_execute',0,count(*) from staff_functions where coalesce(has_function_privilege('authenticated',oid,'execute'),false) or coalesce(has_function_privilege('anon',oid,'execute'),false)
 union all select 'invoice_created_by_required_uuid',1,count(*) from information_schema.columns where table_schema='finance' and table_name='invoices' and column_name='created_by' and udt_name='uuid' and is_nullable='NO'
 union all select 'invoice_created_by_profile_fk',1,count(*) from app_fks c
   where c.conrelid=to_regclass('finance.invoices') and c.confrelid=to_regclass('security.profiles')
   and c.conkey=array[(select a.attnum from pg_attribute a where a.attrelid=c.conrelid and a.attname='created_by' and not a.attisdropped)]::smallint[]
   and c.confkey=array[(select a.attnum from pg_attribute a where a.attrelid=c.confrelid and a.attname='id' and not a.attisdropped)]::smallint[]
 union all select 'hardening_tables_present',2,count(*) from (values(to_regclass('clinical.encounter_history')),(to_regclass('patient.mr_counters'))) t(oid) where oid is not null
 union all select 'patient_document_bucket_configuration',1,count(*) from storage.buckets
   where id='patient-documents' and public=false and file_size_limit=10485760
   and allowed_mime_types @> array['application/pdf','image/jpeg','image/png']
   and allowed_mime_types <@ array['application/pdf','image/jpeg','image/png']
)
select check_name,expected,actual,actual=expected as passed from checks order by check_name;
commit;
