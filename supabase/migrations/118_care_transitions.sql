-- Care transitions for workflow audit 01-04. Apply after 117.
-- Refuse conflicting legacy rows. Never pick a patient's "winning" stay or ticket.
begin;
set local lock_timeout='5s';
select security.command_lock();

do $$
begin
  if exists (select from patient.encounters where type='ipd' and status='admitted'
             group by patient_id having count(*)>1)
     or exists (select from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id
                where a.end_at is null and a.status in ('reserved','occupied')
                group by e.patient_id having count(*)>1) then
    raise exception 'Reconcile duplicate inpatient stays or open bed claims before installing 118.';
  end if;
  if exists (select from patient.encounters where type='opd' and status='open'
             and queue_status in ('waiting','called','in_consultation')
             group by patient_id,doctor_id,queue_date having count(*)>1) then
    raise exception 'Reconcile duplicate active outpatient tickets before installing 118.';
  end if;
end $$;
create unique index one_current_stay on patient.encounters(patient_id)
  where type='ipd' and status='admitted';
create unique index one_current_ticket on patient.encounters(patient_id,doctor_id,queue_date)
  where type='opd' and status='open' and queue_status in ('waiting','called','in_consultation');

alter table patient.encounters
  add column intake_priority text check(intake_priority in ('routine','urgent','emergency')),
  add column triage_review boolean not null default false,
  add column closure_reason text;
-- now() can be identical for multiple assessments in one transaction.
alter table clinical.vital_signs add column entry_sequence bigint generated always as identity;
create index latest_assessment on clinical.vital_signs(encounter_id,recorded_at desc,entry_sequence desc)
  where entered_in_error_at is null and triage_priority is not null;
-- The intake priority is unknown for historical visits. Surface a withdrawn latest
-- assessment for review without inventing a past value or changing the clinical record.
update patient.encounters e set triage_review=true
  where e.status in ('open','admitted') and exists(
    select from clinical.vital_signs bad where bad.encounter_id=e.id and bad.triage_priority is not null
      and bad.entered_in_error_at is not null and not exists(
        select from clinical.vital_signs valid where valid.encounter_id=e.id and valid.triage_priority is not null
        and valid.entered_in_error_at is null and valid.recorded_at>bad.recorded_at));
alter table patient.bed_allocations add column placement_reason text;
alter table patient.appointments add column change_reason text, add column revision integer not null default 0;
alter table clinical.clinical_order_items add column previous_item_id uuid
  references clinical.clinical_order_items(id) on delete restrict;
create index order_item_previous on clinical.clinical_order_items(previous_item_id);

alter table common.notifications drop constraint notification_kind;
alter table common.notifications add constraint notification_kind check(type in (
  'result_released','critical_result','consult_request','handover','admission_approved',
  'critical_escalated','staff_message','nurse_assignment','follow_up','dose_review'));

create table patient.follow_up_requests(
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null unique references patient.encounters(id) on delete restrict,
  requested_for date not null,
  status text not null default 'pending' check(status in ('pending','booked','deferred','declined','external')),
  appointment_id uuid unique references patient.appointments(id) on delete restrict,
  reason text, updated_by uuid not null references security.profiles(id) on delete restrict,
  updated_at timestamptz not null default now(),
  check((status='booked')=(appointment_id is not null))
);
create index follow_up_owner on patient.follow_up_requests(updated_by);
create index follow_up_due on patient.follow_up_requests(status,requested_for);

-- One immutable signed request per recipient. Reassignment creates a new request.
create table clinical.consultations(
  id uuid primary key references clinical.clinical_notes(id) on delete restrict,
  status text not null default 'requested'
    check(status in ('requested','accepted','declined','replied','closed','reassigned')),
  due_at timestamptz,
  reply_id uuid unique references clinical.clinical_notes(id) on delete restrict,
  replacement_id uuid unique references clinical.clinical_notes(id) on delete restrict,
  reason text, updated_at timestamptz not null default now()
);
insert into clinical.consultations(id,status,updated_at)
  select id,case when accepted_at is null then 'requested' else 'accepted' end,signed_at
  from clinical.clinical_notes where note_type='consult_request' and signed_at is not null
    and previous_note_id is null and recipient_id is not null;

-- The original administration always consumes the scheduled occurrence. Corrections
-- are retrospective documentation, never another entry on the administration round.
create table clinical.dose_resolutions(
  id uuid primary key references clinical.medication_administrations(id) on delete restrict,
  reviewed_by uuid not null references security.profiles(id) on delete restrict,
  reviewed_at timestamptz not null default now(),
  outcome text not null check(outcome in ('given','held','refused','missed')),
  dose text, administered_at timestamptz, reason text not null check(btrim(reason)<>''),
  check(case when outcome='given' then nullif(btrim(dose),'') is not null and administered_at is not null
              and isfinite(administered_at) and administered_at<=reviewed_at
             else dose is null and administered_at is null end)
);
create index dose_reviewer on clinical.dose_resolutions(reviewed_by);
create trigger resolution_lock before update or delete on clinical.dose_resolutions
  for each row execute function clinical.history_immutable();

do $$ declare t regclass;
begin
  foreach t in array array['patient.follow_up_requests','clinical.consultations','clinical.dose_resolutions']::regclass[] loop
    execute format('alter table %s enable row level security',t);
    execute format('revoke all on %s from public,anon,authenticated',t);
    execute format('grant select on %s to authenticated',t);
    execute format('grant all on %s to service_role',t);
    execute format('create policy staff_ready on %s as restrictive for all to authenticated
      using (security.is_ready()) with check (security.is_ready())',t);
    execute format('create trigger hms_audit after insert or update or delete on %s for each row execute function security.audit_change()',t);
  end loop;
end $$;
create policy follow_up_read on patient.follow_up_requests for select to authenticated using(
  security.has_role(array['receptionist']) or (security.has_role(array['doctor']) and exists(
    select from patient.encounters e where e.id=encounter_id and e.doctor_id=auth.uid())));
create policy consultation_read on clinical.consultations for select to authenticated using(
  security.has_role(array['doctor']) and exists(select from clinical.clinical_notes n
    where n.id=consultations.id and auth.uid() in (n.author_id,n.recipient_id)));
create policy resolution_read on clinical.dose_resolutions for select to authenticated using(
  exists(select from clinical.medication_administrations m where m.id=dose_resolutions.id));

-- Keep the original ward, laboratory, nursing and critical-result access rules.
-- A rejected or replaced request cannot grant ongoing access to the chart.
create or replace function security.can_encounter(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select security.is_ready() and exists(select 1 from patient.encounters e where e.id=p_id and (
  security.has_role(array['receptionist','billing']) or
  (security.has_role(array['doctor']) and (e.doctor_id=auth.uid() or exists(select 1 from common.notifications n where n.encounter_id=e.id and n.user_id=auth.uid() and n.type='critical_result') or exists(select 1 from clinical.clinical_notes n
      join clinical.consultations c on c.id=n.id and c.status in ('requested','accepted','replied')
      where n.encounter_id=e.id and n.note_type='consult_request' and n.signed_at is not null and n.recipient_id=auth.uid()))) or
  (security.has_role(array['nurse']) and (e.nurse_id=auth.uid() or exists(select 1 from clinical.clinical_notes n where n.encounter_id=e.id and n.note_type='handover' and n.signed_at is not null and n.accepted_at is null and n.author_id=e.nurse_id and n.recipient_id=auth.uid()) or (e.type in ('opd','emergency') and e.nurse_id is null and e.status='open' and e.department_id=(select department_id from security.profiles where id=auth.uid())))) or
  (security.has_role(array['head_nurse']) and exists(select 1 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id where a.encounter_id=e.id and a.end_at is null and w.head_nurse_id=auth.uid())) or
  (security.has_role(array['lab']) and exists(select 1 from clinical.clinical_orders o where o.encounter_id=e.id and o.order_type='lab' and o.status in ('signed','in_progress','completed')))
 ));
$$;
create or replace function security.can_clinical(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select security.is_ready() and exists(select 1 from patient.encounters e where e.id=p_id and ((security.has_role(array['doctor']) and (e.doctor_id=auth.uid() or exists(select 1 from common.notifications n where n.encounter_id=e.id and n.user_id=auth.uid() and n.type='critical_result') or exists(select 1 from clinical.clinical_notes n
      join clinical.consultations c on c.id=n.id and c.status in ('requested','accepted','replied')
      where n.encounter_id=e.id and n.note_type='consult_request' and n.signed_at is not null and n.recipient_id=auth.uid()))) or (security.has_role(array['nurse']) and (e.nurse_id=auth.uid() or exists(select 1 from clinical.clinical_notes n where n.encounter_id=e.id and n.note_type='handover' and n.signed_at is not null and n.accepted_at is null and n.author_id=e.nurse_id and n.recipient_id=auth.uid()) or (e.type='emergency' and e.status='open' and e.department_id=(select department_id from security.profiles where id=auth.uid()))))));
$$;

-- Staff status must follow the current request, including an accepted but unanswered
-- consult. An old signed note no longer blocks a doctor after reassignment.
create or replace function security.staff_blockers(p_id uuid) returns text language sql stable security definer set search_path='' as $$
 select concat_ws('; ',
 (select case when count(*)>0 then count(*)||' active patient assignments' end from patient.encounters where status in ('open','admitted') and p_id in (doctor_id,nurse_id)),
 (select case when count(*)>0 then count(*)||' pending tasks/orders' end from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.status in ('pending','in_progress') and o.status in ('signed','in_progress') and (i.assigned_to=p_id or o.reviewer_id=p_id or o.ordered_by=p_id)),
 (select case when count(*)>0 then count(*)||' critical alerts' end from common.notifications where user_id=p_id and type in ('critical_result','critical_escalated') and acknowledged_at is null),
 (select case when count(*)>0 then count(*)||' active ward leadership assignments' end from hospital.wards where head_nurse_id=p_id and status='active'),
 (select case when count(*)>0 then count(*)||' pending handovers' end
    from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id
    where n.recipient_id=p_id and n.signed_at is not null and n.accepted_at is null
      and n.note_type='handover' and n.author_id=e.nurse_id and e.status in ('open','admitted')),
 (select case when count(*)>0 then count(*)||' open consultation requests' end
    from clinical.consultations c join clinical.clinical_notes n on n.id=c.id
    where (n.recipient_id=p_id and c.status in ('requested','accepted'))
       or (n.author_id=p_id and c.status not in ('closed','reassigned'))),
 (select case when count(*)>0 then count(*)||' scheduled appointments' end from patient.appointments where doctor_id=p_id and status in ('scheduled','checked_in')));
$$;

-- Restore the last valid assessment, preserve a separately changed priority and
-- flag a withdrawal that would lower urgency or leave no assessment.
create function clinical.reconcile_triage() returns trigger
language plpgsql set search_path='' as $$
declare e patient.encounters; latest clinical.vital_signs; replacement text; review boolean;
begin
  if new.triage_priority is null then return new; end if;
  select * into e from patient.encounters where id=new.encounter_id for update;
  if e.status not in ('open','admitted') then return new; end if;
  if tg_op='INSERT' then
    update patient.encounters set intake_priority=coalesce(intake_priority,priority),
      triage_review=false where id=e.id;
    return new; -- The existing command applies the new triage priority.
  end if;
  select * into latest from clinical.vital_signs
    where encounter_id=e.id and triage_priority is not null and entered_in_error_at is null
    order by recorded_at desc,entry_sequence desc limit 1;
  if (latest.recorded_at,latest.entry_sequence)>(new.recorded_at,new.entry_sequence) then
    return new;
  end if;
  replacement:=coalesce(clinical.triage_priority(latest.triage_priority),e.intake_priority,
                        case when e.type='emergency' then 'emergency' else e.priority end);
  review:=latest.id is null or (e.priority='emergency' and replacement<>'emergency')
          or (e.priority='urgent' and replacement='routine');
  if e.priority is distinct from clinical.triage_priority(new.triage_priority) then
    -- An independent higher priority must not be overwritten by a correction.
    review:=true;
    if e.priority='emergency' or (e.priority='urgent' and replacement='routine') then
      replacement:=e.priority;
    end if;
  end if;
  update patient.encounters set priority=replacement,triage_review=coalesce(review,true) where id=e.id;
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,before_ids,after_ids)
    values(e.id,auth.uid(),'triage_reconciled',new.correction_reason,
      jsonb_build_object('priority',e.priority,'assessment',new.id),
      jsonb_build_object('priority',replacement,'assessment',latest.id,'review',review));
  return new;
end $$;
create trigger reconcile_triage after insert or update of entered_in_error_at on clinical.vital_signs
  for each row execute function clinical.reconcile_triage();

-- Losing chart access with a pending ordinary note would make the visit impossible to close.
-- This applies equally to a roster change, accepted handover and a transfer to another ward.
create function clinical.check_outgoing_nurse() returns trigger
language plpgsql set search_path='' as $$
begin
  if old.nurse_id is not null and new.nurse_id is distinct from old.nurse_id
     and old.status in ('open','admitted') and exists(
       select from clinical.clinical_notes n where n.encounter_id=old.id and n.author_id=old.nurse_id
         and n.signed_at is null and n.previous_note_id is null) then
    raise exception 'Ask the outgoing nurse to finish their draft notes before changing the assignment.';
  end if;
  return new;
end $$;
create trigger guard_nurse_drafts before update of nurse_id on patient.encounters
  for each row execute function clinical.check_outgoing_nurse();

create function patient.guard_active_locations() returns trigger
language plpgsql set search_path='' as $$
begin
  if old.status='active' and new.status<>'active' and exists(
    select from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id
    join hospital.rooms r on r.id=b.room_id where a.end_at is null and a.status in ('reserved','occupied')
      and case when tg_table_name='rooms' then r.id=old.id else r.ward_id=old.id end
  ) then raise exception 'Transfer or release all reservations and occupied beds before deactivating this location.'; end if;
  return new;
end $$;
create trigger room_occupants before update of status on hospital.rooms
  for each row execute function patient.guard_active_locations();
create trigger ward_occupants before update of status on hospital.wards
  for each row execute function patient.guard_active_locations();

create function patient.guard_bed_claim() returns trigger
language plpgsql set search_path='' as $$
declare stay patient.encounters;
begin
  if new.end_at is not null or new.status not in ('reserved','occupied') then return new; end if;
  select * into stay from patient.encounters where id=new.encounter_id for update;
  if stay.status is distinct from 'admitted' then raise exception 'Select a current admission.'; end if;
  perform 1 from patient.patients where id=stay.patient_id for update;
  if exists(select from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id
            where e.patient_id=stay.patient_id and a.id<>new.id and a.end_at is null
              and a.status in ('reserved','occupied')) then
    raise exception 'This patient already has an active bed. Transfer or release that bed first.';
  end if;
  if not exists(select from hospital.beds b join hospital.rooms r on r.id=b.room_id
      join hospital.wards w on w.id=r.ward_id
      where b.id=new.bed_id and b.operational_status='available' and r.status='active' and w.status='active'
      for share of b,r,w) then raise exception 'Choose an available bed in an active room and ward.'; end if;
  return new;
end $$;
create trigger check_bed_claim before insert or update of status,bed_id,encounter_id on patient.bed_allocations
  for each row execute function patient.guard_bed_claim();

create function patient.check_slot(doctor uuid, service uuid, starts timestamptz, ends timestamptz, omit uuid)
returns void language plpgsql set search_path='' as $$
begin
  if starts is null or ends is null or not isfinite(starts) or not isfinite(ends) or ends<=starts then
    raise exception 'Choose a valid appointment start and end time.';
  end if;
  if not exists(select from security.doctors d join security.profiles p on p.id=d.id
    join hospital.departments h on h.id=p.department_id join hospital.services s on s.department_id=h.id
    where d.id=doctor and p.status='active' and 'doctor'=any(p.roles) and d.availability_status='available'
      and s.id=service and s.type='consultation' and s.status='active' and h.status='active'
      and h.department_type='clinical') then
    raise exception 'The doctor or service is unavailable. Choose a matching active service and available doctor.';
  end if;
  if exists(select from patient.appointments a where a.id is distinct from omit and a.doctor_id=doctor
    and a.status in ('scheduled','checked_in') and a.scheduled_at<ends and a.end_at>starts) then
    raise exception 'This doctor already has an overlapping appointment.';
  end if;
end $$;

-- Return a matching ticket to the desk without consuming the booking or renumbering the queue.
create function patient.queue_guard(action text, body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare rid uuid:=(body->>'id')::uuid; e patient.encounters; booking patient.appointments;
  today date:=(now() at time zone 'Asia/Karachi')::date;
  person uuid; clinician uuid; ticket uuid; department uuid; kind text;
begin
  if action='create_encounter' then
    perform security.require_role(array['receptionist','nurse']);
    if body->>'type' is distinct from 'opd' or not security.has_role(array['receptionist']) then return null; end if;
    person:=(body->>'patient_id')::uuid;
    clinician:=nullif(body->>'doctor_id','')::uuid;
    kind:='opd';
  elsif action='check_in' then
    perform security.require_role(array['receptionist']);
    select * into booking from patient.appointments where id=rid and status='scheduled' for update;
    if not found then raise exception 'This appointment was already checked in or cancelled.'; end if;
    if (booking.scheduled_at at time zone 'Asia/Karachi')::date<>today then
      raise exception 'Only today’s appointments can check in. Reschedule this appointment or start a separate walk-in.';
    end if;
    if booking.revision<>coalesce((body->>'revision')::integer,0) then
      raise exception 'This booking changed. Refresh and confirm the new slot.';
    end if;
    perform patient.check_slot(booking.doctor_id,booking.service_id,booking.scheduled_at,booking.end_at,rid);
    person:=booking.patient_id; clinician:=booking.doctor_id; kind:='opd';
  else
    perform security.require_role(array['receptionist','doctor']);
    select * into e from patient.encounters where id=rid and status='open' for update;
    if not found or not security.can_encounter(rid) then raise exception 'This visit is unavailable to your account.'; end if;
    if not security.has_role(array['receptionist']) and e.doctor_id is distinct from auth.uid() then
      raise exception 'Only reception or the assigned doctor can change this queue ticket.';
    end if;
    person:=e.patient_id; clinician:=e.doctor_id; kind:=e.type;
    if action='reassign' then
      if e.queue_status='no_show' then raise exception 'Recall this no-show before redirecting it.'; end if;
      if e.queue_status not in ('waiting','called') then raise exception 'Only queued visits can be redirected.'; end if;
      clinician:=(body->>'doctor_id')::uuid;
      select department_id into department from security.profiles where id=clinician;
      if clinician=e.doctor_id then raise exception 'This doctor is already assigned.'; end if;
      if body->>'assignment_only'='true' and e.doctor_id is not null then
        raise exception 'This emergency has already been assigned. Refresh the queue.';
      end if;
    elsif action='recall' then
      if e.queue_status<>'no_show' then raise exception 'Only no-show visits can be recalled.'; end if;
      if e.queue_date<>today then raise exception 'Close the previous day’s no-show and start a new visit.'; end if;
    elsif action='call' and e.doctor_id is null then
      raise exception 'Assign a doctor before calling this patient.';
    end if;
    -- A first same-department emergency assignment preserves the original triage and nurse.
    if action in ('cancel_encounter','reassign','no_show','close_no_show') and
       not (action='reassign' and e.type='emergency' and e.doctor_id is null
            and department is not distinct from e.department_id) and (
       e.triage_review
       or exists(select from clinical.vital_signs where encounter_id=rid and entered_in_error_at is null)
       or exists(select from clinical.clinical_notes where encounter_id=rid)
       or exists(select from clinical.clinical_orders where encounter_id=rid and (status<>'cancelled' or signed_at is not null))
       or exists(select from patient.patient_allergies where encounter_id=rid and status='active')
       or exists(select from patient.bed_allocations where encounter_id=rid)
       or exists(select from common.patient_documents where encounter_id=rid)
    ) then
      raise exception 'Care has started. Keep this visit with the treating team for clinical review.';
    end if;
    if action not in ('recall','reassign') then return null; end if;
  end if;
  if kind='opd' and clinician is not null then
    select id into ticket from patient.encounters where patient_id=person and doctor_id=clinician
      and queue_date=today and status='open' and type='opd'
      and queue_status in ('waiting','called','in_consultation') and id is distinct from rid;
    if ticket is not null and not security.can_encounter(ticket) then
      raise exception 'An active ticket already exists. Contact reception.';
    end if;
  end if;
  return ticket;
end $$;

create function patient.manage_booking(action text, body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare slot patient.appointments; starts timestamptz; ends timestamptz; doctor uuid; service uuid;
  why text:=security.required_text(body,'reason');
begin
  perform security.require_role(array['receptionist']);
  select * into slot from patient.appointments where id=(body->>'id')::uuid and status='scheduled' for update;
  if not found or slot.revision<>coalesce((body->>'revision')::int,0) then
    raise exception 'This booking changed. Refresh the appointments list.';
  end if;
  if action='missed_appointment' then
    if slot.end_at>now() then raise exception 'Wait until this appointment has ended before recording a missed visit.'; end if;
    update patient.appointments set status='no_show',change_reason=why where id=slot.id;
  else
    starts:=(body->>'scheduled_at')::timestamptz; ends:=(body->>'end_at')::timestamptz;
    doctor:=(body->>'doctor_id')::uuid; service:=(body->>'service_id')::uuid;
    if starts<=now() then raise exception 'Choose a future appointment time.'; end if;
    perform patient.check_slot(doctor,service,starts,ends,slot.id);
    update patient.appointments set scheduled_at=starts,end_at=ends,doctor_id=doctor,service_id=service,
      revision=revision+1,change_reason=why where id=slot.id;
  end if;
  return slot.id;
end $$;

-- An outpatient can have a signed nursing order before any observations have been
-- entered. Expose only the need for an assignment to the eligible department.
create function patient.outpatient_work_pending(visit uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select security.is_ready() and exists(
    select from patient.encounters e where e.id=visit and e.status='open' and e.type='opd'
      and e.queue_status in ('waiting','called','in_consultation') and e.nurse_id is null
      and ((security.has_role(array['doctor']) and e.doctor_id=auth.uid())
        or (security.has_role(array['nurse']) and e.department_id=(
          select p.department_id from security.profiles p where p.id=auth.uid())))
      and exists(select from clinical.clinical_orders o join clinical.clinical_order_items i on i.order_id=o.id
        where o.encounter_id=e.id and o.order_type in ('nursing_task','medication')
          and o.status in ('signed','in_progress') and i.status in ('pending','in_progress')))
$$;
revoke all on function patient.outpatient_work_pending(uuid) from public,anon;
grant execute on function patient.outpatient_work_pending(uuid) to authenticated;

-- A cancellation or a missed return reopens the linked request for direct review.
create function patient.reopen_follow_up() returns trigger language plpgsql set search_path='' as $$
begin
  if new.status in ('cancelled','no_show') and old.status is distinct from new.status
     and not exists(select from patient.encounters e where e.appointment_id=new.id and e.status='open') then
    update patient.follow_up_requests set status='pending',appointment_id=null,updated_at=now(),
      updated_by=auth.uid(),reason='Return appointment '||replace(new.status,'_',' ')||'. Review with patient.'
      where appointment_id=new.id;
  end if;
  return new;
end $$;
create trigger follow_up_recovery after update of status on patient.appointments
  for each row execute function patient.reopen_follow_up();

create function patient.manage_follow_up(action text, body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare f patient.follow_up_requests; e patient.encounters; outcome text; booking uuid;
  when_due date; why text;
begin
  perform security.require_role(array['receptionist','doctor']);
  select * into f from patient.follow_up_requests where id=(body->>'id')::uuid and status in ('pending','deferred') for update;
  if not found then raise exception 'This follow-up is already resolved. Refresh the list.'; end if;
  select * into e from patient.encounters where id=f.encounter_id;
  if not security.has_role(array['receptionist']) and e.doctor_id is distinct from auth.uid() then
    raise exception 'Choose a follow-up for your own patient.';
  end if;
  if action='book_follow_up' then
    -- Derive the patient from the original consultation. Use the ordinary validated booking command.
    booking:=(security.execute_command('patient','book_appointment',
      (body-'id')||jsonb_build_object('patient_id',e.patient_id,'request_id',(body->>'request_id')||':booking'))->>'id')::uuid;
    outcome:='booked';
  else
    outcome:=security.required_text(body,'status');
    if outcome not in ('declined','external','deferred') then raise exception 'Choose a valid follow-up outcome.'; end if;
    why:=security.required_text(body,'reason');
    if outcome='deferred' then
      when_due:=security.required_text(body,'requested_for')::date;
      if not isfinite(when_due) or when_due<=(now() at time zone 'Asia/Karachi')::date then
        raise exception 'Choose a future date for the next contact.';
      end if;
    end if;
  end if;
  update patient.follow_up_requests set status=outcome,appointment_id=booking,reason=why,
    requested_for=coalesce(when_due,requested_for),updated_at=now(),updated_by=auth.uid() where id=f.id;
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,after_ids)
    values(e.id,auth.uid(),action,coalesce(why,'Follow-up booked'),
      jsonb_build_object('request',f.id,'outcome',outcome,'appointment',booking));
  return f.id;
end $$;

create function clinical.manage_consult(action text, body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare c clinical.consultations; n clinical.clinical_notes; actor uuid:=auth.uid();
  recipient uuid; response uuid; why text; message text; due timestamptz;
begin
  perform security.require_role(array['doctor']);
  select * into c from clinical.consultations where id=(body->>'id')::uuid for update;
  select * into n from clinical.clinical_notes where id=c.id;
  if n.id is null or not security.can_clinical(n.encounter_id) then
    raise exception 'This consultation request is unavailable to your account.';
  end if;
  recipient:=n.author_id;
  if action='accept_consult' and actor=n.recipient_id and c.status='requested' then
    update clinical.clinical_notes set accepted_at=now() where id=n.id;
    update clinical.consultations set status='accepted',updated_at=now() where id=n.id;
    message:='Consultation accepted.';
  elsif action='decline_consult' and actor=n.recipient_id and c.status in ('requested','accepted') then
    why:=security.required_text(body,'reason');
    update clinical.consultations set status='declined',reason=why,updated_at=now() where id=n.id;
    message:='Consultation declined. Review and reassign or close the request.';
  elsif action='reply_consult' and actor=n.recipient_id and c.status='accepted' then
    insert into clinical.clinical_notes(encounter_id,author_id,note_type,content,signed_at)
      values(n.encounter_id,actor,'progress',security.required_text(body,'content'),now()) returning id into response;
    update clinical.consultations set status='replied',reply_id=response,updated_at=now() where id=n.id;
    message:='Signed consultation reply ready for review.';
  elsif action='close_consult' and actor=n.author_id and c.status in ('replied','declined','requested','accepted') then
    why:=security.required_text(body,'reason');
    update clinical.consultations set status='closed',updated_at=now() where id=n.id;
    recipient:=n.recipient_id; message:='Consultation request closed by the referring doctor.';
  elsif action='reassign_consult' and actor=n.author_id and c.status in ('declined','requested','accepted') then
    why:=security.required_text(body,'reason');
    recipient:=(body->>'recipient_id')::uuid;
    due:=nullif(body->>'due_at','')::timestamptz;
    if due is not null and (not isfinite(due) or due<=now()) then raise exception 'Choose a future reply time.'; end if;
    if recipient=n.recipient_id then raise exception 'Choose a different doctor.'; end if;
    insert into clinical.clinical_notes(encounter_id,author_id,note_type,content,recipient_id,signed_at)
      values(n.encounter_id,actor,'consult_request',n.content,recipient,now()) returning id into response;
    insert into clinical.consultations(id,due_at) values(response,due);
    update clinical.consultations set status='reassigned',replacement_id=response,updated_at=now() where id=n.id;
    message:='A consultation request has been assigned to you.';
  else
    raise exception 'Only the responsible doctor can take this step. Refresh the consultation list.';
  end if;
  if action in ('close_consult','reassign_consult','decline_consult')
     and not exists(select from patient.encounters e where e.id=n.encounter_id and e.doctor_id=n.recipient_id)
     and exists(
    select from clinical.clinical_notes draft where draft.encounter_id=n.encounter_id
      and draft.author_id=n.recipient_id and draft.signed_at is null and draft.previous_note_id is null
    union all
    select from clinical.consultations other join clinical.clinical_notes child on child.id=other.id
      where child.encounter_id=n.encounter_id and child.author_id=n.recipient_id
        and other.status not in ('closed','reassigned')
    union all
    select from clinical.clinical_orders o where o.encounter_id=n.encounter_id and o.ordered_by=n.recipient_id
      and o.status in ('draft','signed','in_progress')
  ) then raise exception 'Resolve the consultant’s unfinished notes, consultations and orders before ending their assignment.'; end if;
  insert into common.notifications(user_id,encounter_id,type,message,created_at)
    values(recipient,n.encounter_id,'consult_request',message,now());
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,before_ids,after_ids)
    values(n.encounter_id,actor,action,coalesce(why,message),jsonb_build_object('request',n.id),
           jsonb_build_object('linked_note',response));
  return n.id;
end $$;

-- Check the complete order, including occurrences beyond the round's 24-hour window.
create function patient.review_transition(action text, body jsonb) returns void
language plpgsql set search_path='' as $$
declare e patient.encounters; exception_reason text:=nullif(btrim(body->>'documentation_reason'),'');
begin
  perform security.require_role(array['doctor']);
  select * into e from patient.encounters where id=(body->>'id')::uuid for update;
  if not found or e.doctor_id is distinct from auth.uid() then raise exception 'Select your assigned patient.'; end if;
  if action='approve_admission' then
    perform 1 from patient.patients where id=e.patient_id for update;
    if exists(select from patient.encounters where patient_id=e.patient_id and type='ipd' and status='admitted')
       or exists(select from patient.bed_allocations a join patient.encounters s on s.id=a.encounter_id
                 where s.patient_id=e.patient_id and a.end_at is null and a.status in ('reserved','occupied')) then
      raise exception 'An admission or bed claim already exists. Review the current stay or arrange transfer or release.';
    end if;
  end if;
  if exists(select from clinical.medication_administrations m join clinical.clinical_order_items i on i.id=m.order_item_id
            join clinical.clinical_orders o on o.id=i.order_id where o.encounter_id=e.id and m.entered_in_error_at is not null
            and not exists(select from clinical.dose_resolutions r where r.id=m.id)) then
    raise exception 'Resolve the medication history review before closing this visit.';
  end if;
  if exists(select from clinical.clinical_orders o where o.encounter_id=e.id and
            (o.status='draft' or (o.order_type in ('medication','nursing_task') and o.status in ('signed','in_progress')))) then
    raise exception 'Unfinished orders remain. Review drafts and complete or explicitly stop active nursing and medication orders.';
  end if;
  if exists(select from clinical.clinical_notes where encounter_id=e.id and signed_at is null and previous_note_id is null) then
    raise exception 'Unsigned notes remain. Ask each author to review and sign before closing the visit.';
  end if;
  if exists(select from clinical.consultations c join clinical.clinical_notes n on n.id=c.id
            where n.encounter_id=e.id and c.status not in ('closed','reassigned')) then
    raise exception 'Review and close outstanding consultation requests first.';
  end if;
  if action<>'discharge' and not exists(select from clinical.clinical_notes where encounter_id=e.id and
      note_type in ('consultation','progress') and author_id=auth.uid() and signed_at is not null) then
    if exception_reason is null then
      raise exception 'Sign your consultation note or document why the visit must proceed without it.';
    end if;
    perform security.validate_input('reason',exception_reason);
    insert into clinical.encounter_history(encounter_id,actor_id,action,reason)
      values(e.id,auth.uid(),'documentation_exception',exception_reason);
  end if;
end $$;

create function clinical.recompute_dose_item(item uuid) returns void
language plpgsql set search_path='' as $$
declare done boolean;
begin
  select not exists(
    select from clinical.medication_schedules s
    cross join lateral generate_series(s.starts_at,s.ends_at,s.interval_minutes*interval '1 minute') due(at)
    where s.order_item_id=item and not exists(
      select from clinical.medication_administrations m left join clinical.dose_resolutions r on r.id=m.id
      where m.order_item_id=item and m.scheduled_at=due.at and (m.entered_in_error_at is null or r.id is not null))
  ) into done;
  update clinical.clinical_order_items set status=case when done then 'completed' else 'in_progress' end
    where id=item and status<>'cancelled';
end $$;
create or replace function clinical.sync_medication_item() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform clinical.recompute_dose_item(new.order_item_id);
  if new.entered_in_error_at is not null then
    insert into common.notifications(user_id,encounter_id,type,message,created_at)
      select e.doctor_id,e.id,'dose_review','A medication record requires reconciliation. Review the history before taking action.',now()
      from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
      join patient.encounters e on e.id=o.encounter_id where i.id=new.order_item_id and e.doctor_id is not null;
  end if;
  return new;
end $$;

create function clinical.reconcile_dose(body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare m clinical.medication_administrations; visit uuid; outcome text:=security.required_text(body,'outcome');
  why text:=security.required_text(body,'reason'); actual timestamptz; amount text;
begin
  perform security.require_role(array['doctor']);
  select * into m from clinical.medication_administrations where id=(body->>'id')::uuid
    and entered_in_error_at is not null for update;
  select e.id into visit from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
    join patient.encounters e on e.id=o.encounter_id where i.id=m.order_item_id and e.doctor_id=auth.uid();
  if not found or exists(select from clinical.dose_resolutions where id=m.id) then
    raise exception 'Choose a pending medication review for your assigned patient.';
  end if;
  if outcome='given' then
    actual:=security.required_text(body,'administered_at')::timestamptz;
    amount:=security.required_text(body,'dose');
    if not isfinite(actual) or actual>now() then raise exception 'Enter the actual past administration time.'; end if;
  elsif outcome not in ('held','refused','missed') then raise exception 'Choose the verified outcome.'; end if;
  insert into clinical.dose_resolutions(id,reviewed_by,outcome,dose,administered_at,reason)
    values(m.id,auth.uid(),outcome,amount,actual,why);
  perform clinical.recompute_dose_item(m.order_item_id);
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,after_ids)
    values(visit,auth.uid(),'reconcile_dose',why,jsonb_build_object('administration',m.id,'outcome',outcome));
  return m.id;
end $$;

-- Copy each nursing item directly. Matching by description or position is unsafe
-- when two tasks have the same instructions but different planned times.
create function clinical.amend_nursing_order(body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare o clinical.clinical_orders; replacement uuid;
begin
  perform security.require_role(array['doctor']);
  select * into o from clinical.clinical_orders where id=(body->>'id')::uuid and ordered_by=auth.uid()
    and order_type='nursing_task' and status in ('signed','in_progress') for update;
  if not found or not security.can_clinical(o.encounter_id) or not exists(
     select from patient.encounters where id=o.encounter_id and status in ('open','admitted')) then
    raise exception 'Select your own active signed nursing order.';
  end if;
  if exists(select from clinical.clinical_order_items where order_id=o.id and performed_at is not null) then
    raise exception 'This order has work in progress. Record a new order instead.';
  end if;
  insert into clinical.clinical_orders(encounter_id,ordered_by,order_type,priority,status,previous_order_id,amendment_reason)
    values(o.encounter_id,auth.uid(),o.order_type,o.priority,'draft',o.id,security.required_text(body,'reason'))
    returning id into replacement;
  insert into clinical.clinical_order_items(order_id,service_id,instructions,quantity,scheduled_at,status,previous_item_id)
    select replacement,service_id,instructions,quantity,scheduled_at,'pending',id
    from clinical.clinical_order_items where order_id=o.id and status<>'cancelled';
  return replacement;
end $$;

-- Extend the dispatcher immediately below 114's form validators, preserving its
-- schema gateways, transaction lock, retry fingerprint and legacy command checks.
alter function security.execute_command_v3(text,text,jsonb) rename to execute_command_pre118;
create function security.execute_command_v3(p_schema text,p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); rid uuid:=nullif(p_payload->>'id','')::uuid; req text; fp text;
  prior jsonb; result jsonb; target uuid; related uuid; why text; due date; at_time timestamptz;
  appt uuid; f_id uuid; assignment record; item record; duplicate uuid;
begin
  perform security.command_lock();
  if not security.is_ready() then raise exception 'An active staff session is required.' using errcode='42501'; end if;
  req:=security.required_text(p_payload,'request_id');
  fp:=md5(p_schema||p_action||p_payload::text);
  select changes into prior from security.audit_logs where user_id=actor and action='command' and record_key=req;
  if found then
    if prior->>'fingerprint' is distinct from fp then raise exception 'This retry differs from the saved request.'; end if;
    return prior->'result';
  end if;

  -- A phone can have a form open when another desk marks the patient absent.
  -- Require recall before a first clinical entry can attach to the absent ticket.
  if ((p_schema='clinical' and p_action in ('save_note','record_vitals','create_order','record_allergy','set_allergy_status'))
      or (p_schema='common' and p_action='attach_document'))
     and exists(select from patient.encounters where id=(p_payload->>'encounter_id')::uuid
       and status='open' and queue_status='no_show' and security.can_encounter(id)) then
    raise exception 'This patient was marked absent. Recall the ticket before recording care.';
  end if;

  if p_schema='patient' then
    if p_action in ('create_encounter','check_in','reassign','cancel_encounter','recall','call','no_show','close_no_show') then
      duplicate:=patient.queue_guard(p_action,p_payload);
      if duplicate is not null then
        target:=duplicate;
        result:=jsonb_build_object('id',duplicate,'existing_ticket',true);
      elsif p_action='close_no_show' then
        why:=security.required_text(p_payload,'reason');
        update patient.encounters set status='cancelled',ended_at=now(),closure_reason=why
          where id=rid and queue_status='no_show' and status='open' returning id,appointment_id into target,appt;
        if not found then raise exception 'Only open no-shows can be closed.'; end if;
        update patient.follow_up_requests set status='pending',appointment_id=null,updated_at=now(),updated_by=actor,
          reason='Missed return visit. Contact the patient.' where appointment_id=appt;
        insert into clinical.encounter_history(encounter_id,actor_id,action,reason) values(rid,actor,p_action,why);
      end if;
    elsif p_action='accept_nursing_work' then
      perform security.require_role(array['nurse']);
      update patient.encounters set nurse_id=actor where id=rid and nurse_id is null
        and department_id=(select department_id from security.profiles where id=actor)
        and patient.outpatient_work_pending(rid) returning id into target;
      if not found then raise exception 'This outpatient work is no longer available to you. Refresh the list.'; end if;
      insert into clinical.encounter_history(encounter_id,actor_id,action,reason,after_ids)
        values(rid,actor,p_action,'Nurse accepted outstanding outpatient work',jsonb_build_object('nurse',actor));
    elsif p_action in ('reschedule_appointment','missed_appointment') then
      target:=patient.manage_booking(p_action,p_payload);
    elsif p_action='cancel_appointment' then
      perform security.require_role(array['receptionist']);
      if exists(select from patient.appointments where id=rid and revision<>coalesce((p_payload->>'revision')::int,0)) then
        raise exception 'This booking changed. Refresh before cancelling.';
      end if;
    elsif p_action in ('book_follow_up','resolve_follow_up') then
      target:=patient.manage_follow_up(p_action,p_payload);
    elsif p_action in ('complete_visit','approve_admission','discharge') then
      perform patient.review_transition(p_action,p_payload);
      if p_action='complete_visit' and p_payload->>'disposition'='follow_up' then
        due:=security.required_text(p_payload,'requested_for')::date;
        if not isfinite(due) or due<(now() at time zone 'Asia/Karachi')::date then
          raise exception 'Choose today or a future date for follow-up.';
        end if;
      end if;
    elsif p_action='update_patient' and p_payload->>'allergy_status' is distinct from 'known' then
      perform security.require_role(array['receptionist']);
      if exists(select from patient.patients where id=rid and allergy_status='known') then
        raise exception 'A reported allergy needs clinical review. Keep the allergy warning on this registration.';
      end if;
      if p_payload->>'allergy_status'='none_known'
          and exists(select from patient.patients where id=rid and allergy_status='unknown')
          and exists(select from patient.patient_allergies where patient_id=rid and entered_in_error_at is not null) then
        raise exception 'The corrected allergy history needs clinical review before confirming no known allergies.';
      end if;
    end if;
  elsif p_schema='clinical' then
    if p_action in ('accept_consult','reply_consult','decline_consult','close_consult','reassign_consult') then
      target:=clinical.manage_consult(p_action,p_payload);
    elsif p_action='reconcile_dose' then
      target:=clinical.reconcile_dose(p_payload);
    elsif p_action='amend_order' and exists(select from clinical.clinical_orders where id=rid and order_type='nursing_task') then
      target:=clinical.amend_nursing_order(p_payload);
    elsif p_action='sign_order' and exists(
      select from clinical.clinical_orders o join clinical.clinical_order_items original on original.order_id=o.previous_order_id
        where o.id=rid and o.status='draft' and o.order_type='nursing_task' and o.ordered_by=actor
          and original.scheduled_at is not null and original.status<>'cancelled'
          and not exists(select from clinical.clinical_order_items copy where copy.order_id=o.id and copy.previous_item_id=original.id)
    ) then
      raise exception 'This older draft lost the original task times. Cancel this draft and amend the signed order again.';
    elsif p_action='complete_task' then
      perform security.require_role(array['nurse']);
      select i.scheduled_at,o.encounter_id into item from clinical.clinical_order_items i
        join clinical.clinical_orders o on o.id=i.order_id where i.id=rid and o.order_type='nursing_task'
          and o.status in ('signed','in_progress') and security.can_clinical(o.encounter_id);
      if found and item.scheduled_at>now() then
        why:=nullif(btrim(p_payload->>'reason'),'');
        if why is null then raise exception 'This task is scheduled for later. Record the reason for early completion.'; end if;
        insert into clinical.encounter_history(encounter_id,actor_id,action,reason,after_ids)
          values(item.encounter_id,actor,'early_task_completion',why,jsonb_build_object('item',rid,'scheduled_at',item.scheduled_at));
      end if;
    end if;
  end if;

  if target is not null then
    result:=coalesce(result,jsonb_build_object('id',target));
    insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
      values(actor,'command',p_schema,req,jsonb_build_object('fingerprint',fp,'action',p_action,'result',result),now());
    return result;
  end if;

  result:=security.execute_command_pre118(p_schema,p_action,p_payload);
  target:=(result->>'id')::uuid;
  if p_schema='patient' and due is not null then
    insert into patient.follow_up_requests(encounter_id,requested_for,updated_by)
      values(rid,due,actor) returning id into f_id;
    insert into common.notifications(user_id,encounter_id,type,message,created_at)
      select id,rid,'follow_up','A follow-up needs booking. Check Follow-up requests.',now()
      from security.profiles where status='active' and 'receptionist'=any(roles);
  elsif p_schema='patient' and p_action in ('allocate_bed','transfer_bed','occupy_bed') then
    select e.id,e.expected_ward_type,e.nurse_id,r.category,w.head_nurse_id,w.name as ward,a.status into assignment
      from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id
      join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id
      join hospital.wards w on w.id=r.ward_id where a.id=target;
    if p_action<>'occupy_bed' and lower(trim(assignment.category))<>lower(trim(assignment.expected_ward_type)) then
      why:=nullif(btrim(p_payload->>'placement_reason'),'');
      if why is null then raise exception 'This bed differs from the requested category. Record the placement exception.'; end if;
      perform security.validate_input('reason',why);
      update patient.bed_allocations set placement_reason=why where id=target;
      insert into clinical.encounter_history(encounter_id,actor_id,action,reason,after_ids)
        values(assignment.id,actor,'placement_exception',why,jsonb_build_object('allocation',target));
    end if;
    if assignment.nurse_id is null and assignment.head_nurse_id is not null then
      insert into common.notifications(user_id,encounter_id,type,message,created_at)
        values(assignment.head_nurse_id,assignment.id,'nurse_assignment',
          case when assignment.status='occupied' then 'Occupied bed' else 'Reservation' end||' needs a nurse. Open Nurse Assignment.',now());
    elsif assignment.nurse_id is null then
      -- Setup staff receive only a ward name and no patient or encounter reference.
      insert into common.notifications(user_id,type,message,created_at)
        select id,'nurse_assignment','Assign a head nurse to '||assignment.ward||'. A bed needs nursing coverage.',now()
          from security.profiles where status='active' and 'admin'=any(roles);
    end if;
  elsif p_schema='clinical' and p_action='sign_note' and exists(
      select from clinical.clinical_notes where id=target and note_type='consult_request' and previous_note_id is null) then
    at_time:=nullif(p_payload->>'due_at','')::timestamptz;
    if at_time is not null and (not isfinite(at_time) or at_time<=now()) then raise exception 'Choose a future reply time.'; end if;
    insert into clinical.consultations(id,due_at) values(target,at_time);
  elsif p_schema='clinical' and p_action='edit_order_item' and p_payload ? 'scheduled_at' then
    update clinical.clinical_order_items i set scheduled_at=nullif(p_payload->>'scheduled_at','')::timestamptz
      from clinical.clinical_orders o where i.id=target and o.id=i.order_id and o.order_type='nursing_task' and o.status='draft';
  end if;
  return result;
end $$;
revoke all on function
  clinical.reconcile_triage(),clinical.check_outgoing_nurse(),patient.guard_active_locations(),patient.guard_bed_claim(),
  patient.check_slot(uuid,uuid,timestamptz,timestamptz,uuid),patient.queue_guard(text,jsonb),
  patient.manage_booking(text,jsonb),patient.reopen_follow_up(),patient.manage_follow_up(text,jsonb),
  clinical.manage_consult(text,jsonb),patient.review_transition(text,jsonb),
  clinical.recompute_dose_item(uuid),clinical.reconcile_dose(jsonb),clinical.amend_nursing_order(jsonb),
  security.execute_command_pre118(text,text,jsonb),security.execute_command_v3(text,text,jsonb)
from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
