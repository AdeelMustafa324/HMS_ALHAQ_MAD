-- F14. A head nurse may have the reservation open while a colleague assigns
-- a nurse, accepts a handover or discharges the patient on a different device.
begin;
set local lock_timeout='5s';
select security.command_lock();

create function patient.check_ward_assignment(body jsonb) returns void
language plpgsql set search_path='' as $$
declare current_nurse uuid;
begin
  perform security.require_role(array['head_nurse']);
  select e.nurse_id into current_nurse
    from patient.encounters e join patient.bed_allocations a on a.encounter_id=e.id
    join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id
    join hospital.wards w on w.id=r.ward_id
    where e.id=(body->>'id')::uuid and e.status='admitted' and w.head_nurse_id=auth.uid()
      and a.end_at is null and a.status in ('reserved','occupied')
    for update of e,a;
  if not found or current_nurse is distinct from (body->>'expected_nurse_id')::uuid
     or current_nurse=(body->>'nurse_id')::uuid then
    raise exception 'The ward assignment changed. Refresh Nurse Assignment and review the current stay.';
  end if;
end $$;
revoke all on function patient.check_ward_assignment(jsonb) from public,anon,authenticated;

create or replace function patient.hms_command(p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if p_action='assign_nurse' then
    perform security.command_lock();
    -- Successful retries still go through the original fingerprint check.
    if not exists(select from security.audit_logs where user_id=auth.uid()
         and action='command' and record_key=p_payload->>'request_id') then
      perform patient.check_ward_assignment(p_payload);
    end if;
  end if;
  return security.execute_command('patient',p_action,p_payload);
end $$;
revoke all on function patient.hms_command(text,jsonb) from public,anon;
grant execute on function patient.hms_command(text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
