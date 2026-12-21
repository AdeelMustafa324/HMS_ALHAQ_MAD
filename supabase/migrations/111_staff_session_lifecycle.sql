-- Staff permissions and the sessions that can exercise them must change together.
begin;
set local lock_timeout='5s';
create function security.end_changed_staff_sessions()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  -- The restrictive policies installed by 109 check auth.sessions on every request.
  -- A ban alone leaves a session usable if the same account is later enabled.
  delete from auth.sessions where user_id=new.id;
  return new;
end;
$$;
revoke all on function security.end_changed_staff_sessions() from public, anon, authenticated;
create trigger hms_access_changed after update of status,roles,department_id on security.profiles
for each row when (old.status is distinct from new.status
  or old.roles is distinct from new.roles
  or old.department_id is distinct from new.department_id)
execute function security.end_changed_staff_sessions();
create trigger hms_password_changed after update of encrypted_password on auth.users
for each row when (old.encrypted_password is distinct from new.encrypted_password
  and old.raw_app_meta_data->>'hms_managed'='true')
execute function security.end_changed_staff_sessions();

-- Keep an administrator who has completed onboarding available for recovery.
create function security.guard_final_administrator()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.status='active' and 'admin'=any(old.roles) and
    (tg_op='DELETE' or new.status<>'active' or not ('admin'=any(new.roles))) then
  perform security.command_lock();
  if not exists(select from security.profiles p join auth.users u on u.id=p.id
    where p.id<>old.id and p.status='active' and 'admin'=any(p.roles)
      and coalesce(u.raw_app_meta_data->>'must_change_password','false')='false'
      and coalesce((u.raw_app_meta_data->>'one_time_password_expires_at')::timestamptz,'infinity')>now()) then
    raise exception 'Keep at least one active administrator with completed setup.';
  end if;
 end if;
 return coalesce(new,old);
end;
$$;
revoke all on function security.guard_final_administrator() from public,anon,authenticated;
create trigger hms_keep_administrator before update of status,roles or delete on security.profiles
for each row execute function security.guard_final_administrator();
commit;
