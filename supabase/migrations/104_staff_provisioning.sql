begin;
-- Service-only transaction: Auth creation is external, profile + doctor are atomic here.
create or replace function security.provision_staff(p_id uuid,p_profile jsonb,p_doctor jsonb default null) returns uuid language plpgsql security definer set search_path='' as $$
 begin
  perform security.command_lock();
  insert into security.profiles(id,username,full_name,phone,roles,department_id,employee_code,designation,status)
  values(p_id,p_profile->>'username',p_profile->>'full_name',p_profile->>'phone',array(select jsonb_array_elements_text(p_profile->'roles')),nullif(p_profile->>'department_id','')::uuid,nullif(p_profile->>'employee_code',''),p_profile->>'designation','active');
  if p_profile->'roles' ? 'doctor' then
   insert into security.doctors(id,specialization,qualification,registration_number,availability_status) values(p_id,security.required_text(p_doctor,'specialization'),p_doctor->>'qualification',security.required_text(p_doctor,'registration_number'),'available');
  end if;
  return p_id;
 end;
$$;
-- RESTRICT foreign keys roll back both deletions if clinical or administrative history exists.
create or replace function security.remove_unused_staff(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
 begin delete from security.doctors where id=p_id;delete from security.profiles where id=p_id;end;
$$;
revoke all on function security.provision_staff(uuid,jsonb,jsonb),security.remove_unused_staff(uuid) from public,anon,authenticated;
grant execute on function security.provision_staff(uuid,jsonb,jsonb),security.remove_unused_staff(uuid) to service_role;
commit;
