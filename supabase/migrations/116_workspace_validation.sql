-- Apply only to new commands. Existing notes, bills and lab definitions stay intact.
begin;
set local lock_timeout='5s';
select security.command_lock();

alter function security.validate_input(text,text) rename to validate_input_v1;
create function security.validate_input(k text, v text) returns void
language plpgsql immutable strict set search_path='' as $$
begin
  perform security.validate_input_v1(k,v);
  if k in ('full_name','emergency_contact_name','name','code','specimen_type',
           'designation','specialization','qualification','employee_code','registration_number')
     and v ~* '([[:alpha:]])\1{3,}' then
    raise exception 'Check the repeated letters in %.', replace(k,'_',' ');
  end if;
  if k='specimen_type' and v !~ '[[:alpha:]]' then
    raise exception 'Include a letter in the specimen type.';
  end if;
end;
$$;
revoke all on function security.validate_input(text,text) from public,anon,authenticated;

-- A nurse can read their own roster memberships only. Expose eligible recipients
-- just for their current admissions without opening up the rest of the roster.
create function security.handover_candidates()
returns table(id uuid, encounter_id uuid, full_name text)
language sql stable security definer set search_path='' as $$
  select distinct p.id,e.id,p.full_name
  from patient.encounters e
  join patient.bed_allocations a on a.encounter_id=e.id
  join hospital.beds b on b.id=a.bed_id
  join hospital.rooms r on r.id=b.room_id
  join hospital.nurse_ward_memberships m on m.ward_id=r.ward_id
  join security.profiles p on p.id=m.nurse_id and p.department_id=e.department_id
  where security.is_ready() and security.has_role(array['nurse'])
    and e.nurse_id=auth.uid() and e.status='admitted'
    and a.end_at is null and a.status in ('reserved','occupied')
    and m.status='active' and p.status='active' and 'nurse'=any(p.roles)
    and p.id<>auth.uid()
$$;
revoke all on function security.handover_candidates() from public,anon;
grant execute on function security.handover_candidates() to authenticated;
create view patient.handover_choices with (security_invoker=true) as
  select * from security.handover_candidates();
revoke all on patient.handover_choices from public,anon,authenticated;
grant select on patient.handover_choices to authenticated;

create function clinical.check_handover_recipient() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.note_type='handover' and new.previous_note_id is null and not exists (
      select from security.handover_candidates() c
      where c.encounter_id=new.encounter_id and c.id=new.recipient_id
  ) then raise exception 'Choose another active nurse assigned to this ward.'; end if;
  return new;
end;
$$;
create trigger validate_handover before insert or update of recipient_id,note_type,signed_at
  on clinical.clinical_notes for each row execute function clinical.check_handover_recipient();

create function finance.check_consultation_department() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.order_item_id is null and new.bed_allocation_id is null and new.service_id is not null
    and not exists (
      select from finance.invoices i join patient.encounters e on e.id=i.encounter_id
      join hospital.services s on s.id=new.service_id and s.department_id=e.department_id
      where i.id=new.invoice_id and s.type='consultation' and s.status='active'
    ) then raise exception 'Choose an active consultation from the visit department.'; end if;
  return new;
end;
$$;
create trigger validate_consultation before insert on finance.invoice_items
  for each row execute function finance.check_consultation_department();
revoke all on function clinical.check_handover_recipient(),finance.check_consultation_department()
  from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
