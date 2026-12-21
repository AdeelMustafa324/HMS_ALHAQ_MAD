-- READ ONLY: run in the intended NEW project's SQL Editor.
-- No application/patient rows are read. Review catalog results before drafting changes.
begin transaction read only;

select n.nspname as schema_name,c.relname as table_name,c.relrowsecurity as rls_enabled,
 c.relforcerowsecurity as force_rls,c.relowner::regrole as owner
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
 and c.relkind in ('r','p') order by 1,2;

select table_schema,table_name,column_name,data_type,udt_name,is_nullable,column_default
from information_schema.columns
where table_schema=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
order by table_schema,table_name,ordinal_position;

select n.nspname as schema_name,t.relname as table_name,c.conname,c.contype,c.convalidated,
 pg_get_constraintdef(c.oid) as definition
from pg_constraint c join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
where n.nspname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
order by 1,2,3;

select schemaname,tablename,indexname,indexdef from pg_indexes
where schemaname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
order by 1,2,3;

-- Existing permissive policies combine with OR: inspect all, not just HMS policies.
select schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check from pg_policies
where schemaname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
 or (schemaname='storage' and tablename='objects') order by 1,2,3;

select n.nspname,p.proname,pg_get_function_identity_arguments(p.oid) as args,
 p.prosecdef as security_definer,p.proconfig,
 has_function_privilege('anon',p.oid,'execute') as anon_execute,
 has_function_privilege('authenticated',p.oid,'execute') as authenticated_execute,
 has_function_privilege('service_role',p.oid,'execute') as service_execute
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
order by 1,2,3;

select table_schema,table_name,grantee,privilege_type from information_schema.role_table_grants
where table_schema=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
and grantee in ('anon','authenticated','service_role','PUBLIC') order by 1,2,3,4;
select nspname,has_schema_privilege('anon',oid,'usage') as anon_usage,
 has_schema_privilege('authenticated',oid,'usage') as authenticated_usage
from pg_namespace where nspname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
order by 1;

select n.nspname,t.relname,tr.tgname,tr.tgenabled,pg_get_triggerdef(tr.oid) as definition
from pg_trigger tr join pg_class t on t.oid=tr.tgrelid join pg_namespace n on n.oid=t.relnamespace
where not tr.tgisinternal and n.nspname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
order by 1,2,3;
select n.nspname,c.relname,c.reloptions from pg_class c join pg_namespace n on n.oid=c.relnamespace
where c.relkind='v' and n.nspname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])
order by 1,2;

-- Presence alone does not prove that critical escalation is scheduled or succeeds.
select extname,extversion from pg_extension where extname in ('pg_cron','btree_gist','pg_stat_statements');
select to_regclass('cron.job') as cron_job_catalog,
 to_regclass('supabase_migrations.schema_migrations') as migration_catalog;
-- Check API exposure in Supabase API settings as well: SQL Editor session settings
-- do not necessarily reflect PostgREST's settings.
commit;