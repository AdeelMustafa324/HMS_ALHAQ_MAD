-- Apply after 108. Auth Admin writes and the profile changes commit together.
begin;
alter table security.profiles add constraint staff_username_format check(username ~ '^[a-z0-9._-]{3,30}$');
create function security.live_staff_session(p_id uuid,p_session uuid) returns boolean
 language sql stable security definer set search_path='' as $$
 select exists(select from auth.sessions where id=p_session and user_id=p_id);
$$;
create or replace function security.is_active() returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from security.profiles p join auth.users u on u.id=p.id
 where p.id=auth.uid() and p.status='active'
 and coalesce(u.raw_app_meta_data->>'must_change_password','false')='false'
 and (u.raw_app_meta_data->>'one_time_password_expires_at' is null
      or (u.raw_app_meta_data->>'one_time_password_expires_at')::timestamptz>now())
 and (u.raw_app_meta_data->>'hms_managed' is distinct from 'true'
      or security.live_staff_session(p.id,(nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'session_id')::uuid)));
$$;
-- Restrictive policies also cover pre-existing permissive policies.
do $$declare t record;begin
 for t in select schemaname,tablename from pg_tables where schemaname in
 ('security','hospital','patient','clinical','laboratory','finance','common') loop
 execute format('create policy staff_ready on %I.%I as restrictive for all to authenticated using (security.is_ready()) with check (security.is_ready())',t.schemaname,t.tablename);
 end loop;
end$$;
create policy hms_ready on storage.objects as restrictive for all to authenticated
 using(bucket_id<>'patient-documents' or security.is_ready())
 with check(bucket_id<>'patient-documents' or security.is_ready());

create function security.failed_setup(p_id uuid) returns void language sql security definer set search_path='' as $$
 insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
 values(p_id,'first_login_failed','security.profiles',p_id::text,'{}',now());
$$;
revoke all on function security.live_staff_session(uuid,uuid),security.failed_setup(uuid) from public,anon,authenticated;
grant execute on function security.live_staff_session(uuid,uuid),security.failed_setup(uuid) to service_role;

-- Only Auth Admin can write raw_app_meta_data. Never use raw_user_meta_data for this.
-- Deferred execution sees the final Auth alias even if Auth issues multiple UPDATEs.
create function security.apply_staff_event() returns trigger language plpgsql security definer set search_path='' as $$
declare
 ev jsonb:=new.raw_app_meta_data->'hms_event';
 op text:=ev->>'action'; actor uuid:=(ev->>'actor')::uuid;
 uname text:=ev->>'username'; prev text; meta jsonb; alias_email text;
begin
 if ev is null or (tg_op='UPDATE' and old.raw_app_meta_data->'hms_event' is not distinct from ev) then return null; end if;
 perform security.command_lock();
 select raw_app_meta_data,email into meta,alias_email from auth.users where id=new.id;
 if meta->'hms_event' is distinct from ev or uname is null or uname !~ '^[a-z0-9._-]{3,30}$'
 or alias_email is distinct from uname||'@hms.local' then raise exception 'Invalid account transition';end if;
 if op='bootstrap' then
  if uname<>'admin' or ev->'profile'->'roles' is distinct from '["admin"]'::jsonb then raise exception 'Invalid bootstrap'; end if;
  actor:=new.id;
 elsif op='complete' then
  -- The handler verified the live session before calling Auth Admin. Auth may
  -- revoke it during the password update. Bind this event to that exact issue.
  if actor is distinct from new.id or (ev->>'issued_until') is distinct from (old.raw_app_meta_data->>'one_time_password_expires_at')
   or old.raw_app_meta_data->>'must_change_password' is distinct from 'true'
   or coalesce((old.raw_app_meta_data->>'one_time_password_expires_at')::timestamptz,'-infinity')<=clock_timestamp()
   or not exists(select from security.profiles where id=actor and status='active')
   or uname in ('admin','root','system','support') then raise exception 'First login unavailable';end if;
 elsif op in ('create','reset','rename') then
  if not exists(select from security.profiles p join auth.users u on u.id=p.id where p.id=actor and p.status='active'
   and 'admin'=any(p.roles) and coalesce(u.raw_app_meta_data->>'must_change_password','false')='false'
   and coalesce((u.raw_app_meta_data->>'one_time_password_expires_at')::timestamptz,'infinity')>now())
   then raise exception 'Active administrator required';end if;
 else raise exception 'Unsupported account event';end if;
 if op in ('create','bootstrap') then
  if ev->'profile'->>'username' is distinct from uname then raise exception 'Profile alias mismatch';end if;
  perform security.provision_staff(new.id,ev->'profile',ev->'doctor');
 else
  select username into strict prev from security.profiles where id=new.id for update;
  if prev is distinct from ev->>'previous' or (op='reset' and uname<>prev) then raise exception 'Staff record changed';end if;
  if op='rename' and old.raw_app_meta_data->>'must_change_password'='true' then raise exception 'Finish setup before rename';end if;
  if op<>'reset' then update security.profiles set username=uname where id=new.id;end if;
  delete from auth.sessions where user_id=new.id;
 end if;
 update auth.users set raw_app_meta_data=(case when op='complete' then meta-'one_time_password_expires_at' else meta end)-'hms_event' where id=new.id;
 insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
 values(actor,case op when 'complete' then 'first_login_completed' when 'rename' then 'username_renamed'
 when 'reset' then 'one_time_password_reset' else 'staff_created' end,'security.profiles',new.id::text,
 jsonb_build_object('old_username',prev,'new_username',uname),now());
 if op in ('create','bootstrap') and meta->>'must_change_password'='true' then
 insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
 values(actor,'one_time_password_issued','security.profiles',new.id::text,'{}',now());
 end if;
 return null;
end$$;
revoke all on function security.apply_staff_event() from public,anon,authenticated;
create constraint trigger hms_staff_event after insert or update on auth.users
 deferrable initially deferred for each row execute function security.apply_staff_event();
-- A direct Auth email update must never leave the hidden alias out of sync.
create function security.check_staff_alias() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select from security.profiles p join auth.users u on u.id=p.id
  where p.id=new.id and u.email is distinct from coalesce(u.raw_app_meta_data->'hms_event'->>'username',p.username)||'@hms.local') then
  raise exception 'Use staff setup or administrator rename to change a username';
 end if;
 return null;
end$$;
revoke all on function security.check_staff_alias() from public,anon,authenticated;
create constraint trigger hms_verify_alias after update on auth.users
 deferrable initially deferred for each row when (old.email is distinct from new.email)
 execute function security.check_staff_alias();
commit;
-- Verify read-only. Expect true, 33, false.
select exists(select from pg_trigger where tgrelid='auth.users'::regclass and tgname='hms_staff_event' and tgenabled='O'),
 (select count(*) from pg_policies where policyname='staff_ready' and permissive='RESTRICTIVE' and schemaname in ('security','hospital','patient','clinical','laboratory','finance','common')),
 has_function_privilege('authenticated','security.failed_setup(uuid)','execute');
-- Rollback before use: restore the pre-109 snapshot and matching clients/functions.
-- After onboarding, preserve accounts and history and use a reviewed forward repair.
