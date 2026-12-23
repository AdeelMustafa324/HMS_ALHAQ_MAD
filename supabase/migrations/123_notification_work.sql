-- F16 and F30. Read receipts, acknowledgment and the source task are independent.
-- Use typed links. Never infer a patient from the wording or ordering of notices.
begin;
set local lock_timeout='5s';
select security.command_lock();
alter table common.notifications
  add column note_id uuid references clinical.clinical_notes(id) on delete restrict,
  add column allocation_id uuid references patient.bed_allocations(id) on delete restrict,
  add column ward_id uuid references hospital.wards(id) on delete restrict,
  add column message_id uuid references common.staff_messages(id) on delete restrict,
  add column follow_up_id uuid references patient.follow_up_requests(id) on delete restrict,
  add column dose_id uuid references clinical.medication_administrations(id) on delete restrict,
  add column source_action text;
create index notice_note on common.notifications(note_id) where note_id is not null;
create index notice_event_time on common.notifications(created_at);

-- Legacy handovers and staff messages can only be linked if exactly one
-- event matches the visit, recipient and timestamp. Ambiguous alerts stay inert.
with matches as (
  select a.id,(array_agg(n.id))[1] source from common.notifications a
  join clinical.clinical_notes n on n.encounter_id=a.encounter_id and n.note_type=a.type
    and n.signed_at=a.created_at and n.recipient_id=a.user_id
  where a.type in ('handover','consult_request') group by a.id having count(*)=1
) update common.notifications n set note_id=m.source from matches m where m.id=n.id;
with matches as (
  select a.id,(array_agg(m.id))[1] source from common.notifications a
  join common.staff_messages m on m.recipient_id=a.user_id and m.created_at=a.created_at
  where a.type='staff_message' group by a.id having count(*)=1
) update common.notifications n set message_id=m.source from matches m where m.id=n.id;
with matches as (
  select a.id,(array_agg(b.id))[1] source from common.notifications a
  join patient.bed_allocations b on b.encounter_id=a.encounter_id and a.created_at in (b.start_at,b.occupied_at)
  where a.type='nurse_assignment' group by a.id having count(*)=1
) update common.notifications n set allocation_id=m.source from matches m where m.id=n.id;
with matches as (
  select n.id,(array_agg(m.id))[1] source from common.notifications n
  join clinical.clinical_orders o on o.encounter_id=n.encounter_id
  join clinical.clinical_order_items i on i.order_id=o.id
  join clinical.medication_administrations m on m.order_item_id=i.id and m.entered_in_error_at=n.created_at
  where n.type='dose_review' group by n.id having count(*)=1
) update common.notifications n set dose_id=m.source from matches m where m.id=n.id;
update common.notifications n set follow_up_id=f.id from patient.follow_up_requests f
  where n.type='follow_up' and f.encounter_id=n.encounter_id;

-- Link only rows inserted by this command, even for multiple commands in one
-- transaction with identical now(). Capture the command result/recipient, not
-- the most recent task for the patient. Existing retries do not create notices.
alter function security.execute_command_v3(text,text,jsonb) rename to execute_command_pre123;
create function security.execute_command_v3(p_schema text,p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare key text; prior jsonb; fp text; response jsonb; actor uuid:=auth.uid();
  target uuid; before_ids uuid[]; note uuid; ward uuid; event boolean;
begin
  event:=(p_schema='clinical' and p_action in ('sign_note','accept_consult','decline_consult',
      'reply_consult','close_consult','reassign_consult','correct_medication_outcome'))
    or (p_schema='patient' and p_action in ('complete_visit','allocate_bed','transfer_bed','occupy_bed'))
    or (p_schema='common' and p_action='send_staff_message');
  if not event and not (p_schema='common' and p_action in ('mark_all_notifications_read','acknowledge_notification')) and
      not (p_schema='clinical' and p_action='accept_handover') then
    return security.execute_command_pre123(p_schema,p_action,p_payload);
  end if;
  perform security.command_lock();
  if not security.is_ready() then raise exception 'An active staff session is required.' using errcode='42501'; end if;
  key:=security.required_text(p_payload,'request_id');
  select changes into prior from security.audit_logs where user_id=actor and action='command' and record_key=key;
  if found then return security.execute_command_pre123(p_schema,p_action,p_payload); end if;
  if p_schema='common' and p_action='acknowledge_notification' then
    if exists(select from common.notifications where id=(p_payload->>'id')::uuid
        and user_id=actor and superseded_at is not null) then
      raise exception 'This alert is no longer assigned to you. Refresh Notifications.';
    end if;
    return security.execute_command_pre123(p_schema,p_action,p_payload);
  end if;
  if p_schema='common' and p_action='mark_all_notifications_read' then
    update common.notifications set read_at=now() where user_id=actor and read_at is null;
    response:=jsonb_build_object('id',actor);
    fp:=md5(p_schema||p_action||p_payload::text);
    insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
      values(actor,'command','common',key,jsonb_build_object('fingerprint',fp,'action',p_action,'result',response),now());
    return response;
  end if;
  if p_schema='clinical' and p_action='accept_handover' and exists(
    select from common.notifications where type='handover' and user_id=actor
      and note_id=(p_payload->>'id')::uuid and superseded_at is not null
  ) then raise exception 'The nursing assignment changed. Request a new handover.'; end if;
  select coalesce(array_agg(id),'{}') into before_ids from common.notifications where created_at=now();
  response:=security.execute_command_pre123(p_schema,p_action,p_payload);
  target:=(response->>'id')::uuid;
  if p_action='reassign_consult' then
    select replacement_id into note from clinical.consultations where id=target;
  else note:=target; end if;
  if p_action in ('allocate_bed','transfer_bed','occupy_bed') then
    select r.ward_id into ward from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id
      join hospital.rooms r on r.id=b.room_id where a.id=target;
  end if;
  update common.notifications n set source_action=p_action,
    note_id=case when type in ('handover','consult_request') then note end,
    dose_id=case when type='dose_review' then target end,
    allocation_id=case when type='nurse_assignment' and encounter_id is not null then target end,
    ward_id=case when type='nurse_assignment' and encounter_id is null then ward end,
    message_id=case when type='staff_message' then target end,
    follow_up_id=case when type='follow_up' then
      (select f.id from patient.follow_up_requests f where f.encounter_id=n.encounter_id) end
  where n.created_at=now() and n.id<>all(before_ids)
    and n.type in ('handover','consult_request','dose_review','nurse_assignment','staff_message','follow_up');
  return response;
end $$;

-- An old handover must not become actionable again if the original nurse
-- returns to this bed on a later shift. Preserve the original read receipt.
create function common.supersede_tasks() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_table_name='encounters' then
    update common.notifications n set superseded_at=now()
      from clinical.clinical_notes x
      where n.note_id=x.id and x.encounter_id=new.id and x.note_type='handover'
        and x.accepted_at is null and n.superseded_at is null;
  else
    update common.notifications set superseded_at=now()
      where review_id=new.id and type='result_followup' and superseded_at is null;
  end if;
  return new;
end $$;
create trigger old_handover_notices after update of nurse_id on patient.encounters
  for each row when(old.nurse_id is distinct from new.nurse_id) execute function common.supersede_tasks();
create trigger old_result_assignments before update of owner_id,status on common.result_followups
  for each row when(new.status in ('pending','needs_assignment')) execute function common.supersede_tasks();
revoke all on function security.execute_command_v3(text,text,jsonb),security.execute_command_pre123(text,text,jsonb),
  common.supersede_tasks() from public,anon,authenticated;

-- A pending handover grants temporary access only to the current receiving
-- roster. A reassignment permanently retires any earlier unaccepted request.
create function security.pending_handover(visit uuid,assigned uuid,recipient uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(
    select from clinical.clinical_notes n join patient.bed_allocations a on a.encounter_id=n.encounter_id
    join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id
    join hospital.nurse_ward_memberships m on m.ward_id=r.ward_id and m.nurse_id=recipient
    where n.encounter_id=visit and n.note_type='handover' and n.signed_at is not null
      and n.author_id=assigned and n.recipient_id=recipient and n.accepted_at is null
      and a.end_at is null and m.status='active'
      and not exists(select from common.notifications x where x.note_id=n.id and x.superseded_at is not null))
$$;
create function security.consulting_doctor(visit uuid,staff uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select from clinical.clinical_notes n join clinical.consultations c on c.id=n.id
    where c.status in ('requested','accepted','replied') and n.encounter_id=visit
      and n.note_type='consult_request' and n.signed_at is not null and n.recipient_id=staff)
$$;
create function security.chart_doctor(visit uuid,assigned uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select security.has_role(array['doctor']) and (assigned=auth.uid()
    or security.consulting_doctor(visit,auth.uid())
    or exists(select from common.notifications n where n.encounter_id=visit and n.user_id=auth.uid()
      and n.type='critical_result' and n.superseded_at is null))
$$;
create or replace function security.can_encounter(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select security.is_ready() and exists(select from patient.encounters e where e.id=p_id and (
   security.has_role(array['receptionist','billing']) or security.chart_doctor(e.id,e.doctor_id)
   or (security.has_role(array['nurse']) and (e.nurse_id=auth.uid()
       or (e.status='admitted' and security.pending_handover(e.id,e.nurse_id,auth.uid()))
       or (e.type in ('opd','emergency') and e.nurse_id is null and e.status='open'
         and e.department_id=(select department_id from security.profiles where id=auth.uid()))))
   or (security.has_role(array['head_nurse']) and exists(select from patient.bed_allocations a
       join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id
       join hospital.wards w on w.id=r.ward_id where a.encounter_id=e.id and a.end_at is null and w.head_nurse_id=auth.uid()))
   or (security.has_role(array['lab']) and exists(select from clinical.clinical_orders o where o.encounter_id=e.id
       and o.order_type='lab' and o.status in ('signed','in_progress','completed')))
 ))
$$;
create or replace function security.can_clinical(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select security.is_ready() and exists(select from patient.encounters e where e.id=p_id and (
   security.chart_doctor(e.id,e.doctor_id)
   or (security.has_role(array['nurse']) and (e.nurse_id=auth.uid()
     or (e.status='admitted' and security.pending_handover(e.id,e.nurse_id,auth.uid()))
     or (e.type='emergency' and e.status='open'
       and e.department_id=(select department_id from security.profiles where id=auth.uid()))))
 ))
$$;

-- An amended report must not grant the chart back to a former consultant.
-- If the requester no longer covers the visit, notify the treating doctor,
-- then use the existing active-department fallback when neither is available.
create or replace function common.notify_result(p_result uuid) returns void
language plpgsql security definer set search_path='' as $$
declare link record; recipient uuid; critical boolean;
begin
  select e.id,e.doctor_id,e.department_id,o.ordered_by into link from laboratory.lab_results r
    join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id
    join patient.encounters e on e.id=o.encounter_id where r.id=p_result;
  select p.id into recipient from security.profiles p where p.status='active' and 'doctor'=any(p.roles)
    and (p.id=link.doctor_id or (p.id=link.ordered_by and security.consulting_doctor(link.id,p.id)))
    order by (p.id=link.ordered_by) desc limit 1;
  critical:=exists(select from laboratory.lab_result_values where result_id=p_result and flag in ('critical_low','critical_high'));
  insert into common.notifications(user_id,encounter_id,lab_result_id,type,message,created_at)
    select p.id,link.id,p_result,case when critical then 'critical_result' else 'result_released' end,
      case when critical then 'Critical laboratory result requires acknowledgment.' else 'A laboratory report is ready for review.' end,now()
    from security.profiles p where p.status='active' and 'doctor'=any(p.roles)
      and (p.id=recipient or (recipient is null and p.department_id=link.department_id
            and (p.id<>link.ordered_by or p.id=link.doctor_id)));
  if critical and not found then raise exception 'No active doctor can receive this critical report. Assign an active department doctor before release.'; end if;
end $$;
-- Before 123 a critical result could outlive the requesting consultation and
-- still grant access. Only retire the grant when the original ordering doctor
-- is demonstrably a former consultant. Preserve all historical receipts.
do $$
declare stale record;
begin
  for stale in
    select n.* from common.notifications n join patient.encounters e on e.id=n.encounter_id
      join laboratory.lab_results r on r.id=n.lab_result_id
      join clinical.clinical_order_items i on i.id=r.order_item_id
      join clinical.clinical_orders o on o.id=i.order_id and o.encounter_id=e.id
    where n.type in ('critical_result','result_released') and o.ordered_by=n.user_id
      and e.doctor_id is distinct from n.user_id and not security.consulting_doctor(e.id,n.user_id)
      and exists(select from clinical.clinical_notes cn join clinical.consultations c on c.id=cn.id
        where cn.encounter_id=e.id and cn.recipient_id=n.user_id and c.status in ('closed','declined','reassigned'))
  loop
    if stale.type='critical_result' and stale.acknowledged_at is null and not exists(
      select from common.notifications other join patient.encounters e on e.id=other.encounter_id
        where other.lab_result_id=stale.lab_result_id and other.type='critical_result'
          and other.user_id=e.doctor_id and other.acknowledged_at is null
          and other.superseded_at is null and common.result_owner_eligible(e.id,e.doctor_id)
    ) then
      -- The old notice stays unread/unacknowledged. Use the live routing rule
      -- and refuse to strand a critical result without any eligible recipient.
      perform common.notify_result(stale.lab_result_id);
    end if;
    update common.notifications set superseded_at=now() where id=stale.id;
  end loop;
end $$;
create function common.end_consult_grants() returns trigger
language plpgsql security definer set search_path='' as $$
declare visit uuid; recipient uuid;
begin
  select n.encounter_id,n.recipient_id into visit,recipient from clinical.clinical_notes n where n.id=new.id;
  if security.consulting_doctor(visit,recipient) or exists(select from patient.encounters where id=visit and doctor_id=recipient)
    then return new; end if;
  if exists(select from common.notifications where encounter_id=visit and user_id=recipient
      and type='critical_result' and acknowledged_at is null and superseded_at is null) then
    raise exception 'Resolve outstanding critical alerts with the consultant before changing this assignment.';
  end if;
  update common.notifications set superseded_at=now() where encounter_id=visit and user_id=recipient
    and type in ('result_released','critical_result') and superseded_at is null;
  return new;
end $$;
create trigger end_consult_grants after update of status on clinical.consultations
  for each row when(new.status in ('closed','declined','reassigned')) execute function common.end_consult_grants();
revoke all on function security.pending_handover(uuid,uuid,uuid),security.consulting_doctor(uuid,uuid),
  security.chart_doctor(uuid,uuid),common.end_consult_grants(),common.notify_result(uuid)
  from public,anon,authenticated;

-- Resolve a notice from its live source. The restricted projection can say
-- "accepted" after an assignment change without returning a chart or any note.
create function common.notice_targets()
returns table(notice_id uuid,visible_visit uuid,visible_report uuid,patient_name text,mr text,
  test_name text,version_number integer,task_state text,task_status text,work_type text,work_id uuid,can_review boolean,
  recipient uuid,kind text,notice_message text,seen timestamptz,acknowledged timestamptz,sent timestamptz)
language sql stable security definer set search_path='' as $$
with source as (
  select n.*,e.status as visit_status,p.full_name,p.mr_number,
    r.version_number as report_version,svc.name as test_label,
    f.status as follow_status,coalesce(w.status,'') as work_status,w.owner_id,
    coalesce(c.status,'') as consult_status,cn.accepted_at,cn.author_id,cn.recipient_id,
    m.read_at as message_read,ward.head_nurse_id as ward_lead,
    sp.order_item_id as recollect_item,
    n.type in ('critical_result','critical_escalated') and n.acknowledged_at is null and n.superseded_at is null as needs_ack,
    exists(select from patient.bed_allocations placed where placed.encounter_id=n.encounter_id) as placed,
    a.end_at is not null or a.status not in ('reserved','occupied') as moved,
    (a.status='occupied' and n.source_action='allocate_bed') as occupied_since,
    (e.nurse_id is not null) as assigned,
    (e.nurse_id is not distinct from cn.author_id) as same_nurse,
    exists(select from clinical.dose_resolutions x where x.id=n.dose_id) as reconciled,
    exists(select from laboratory.lab_specimens later where later.order_item_id=sp.order_item_id
       and (later.status<>'rejected' or later.replaces_specimen_id=sp.id)) as recollected,
    coalesce(i.status='cancelled' or o.status='cancelled',false) as stopped,
    exists(select from common.diagnostic_reviews d where d.lab_result_id=r.id and d.reviewed_by=n.user_id) as reviewed,
    exists(select from laboratory.lab_results newer where newer.previous_result_id=r.id
       and newer.status in ('released','amended')) as amended,
    case
      when n.type in ('admission_approved','follow_up') then security.has_role(array['receptionist']) and security.can_encounter(e.id)
      when n.type='nurse_assignment' and n.encounter_id is null then security.has_role(array['admin']) and ward.id is not null
      when n.type='nurse_assignment' then security.has_role(array['head_nurse']) and aw.head_nurse_id=n.user_id
           and a.end_at is null and a.encounter_id=e.id and security.can_encounter(e.id)
      when n.type='handover' then security.has_role(array['nurse']) and cn.recipient_id=n.user_id
        and cn.encounter_id=e.id and security.can_clinical(e.id)
        and (cn.accepted_at is not null and e.nurse_id=n.user_id or
          cn.accepted_at is null and e.nurse_id=cn.author_id and e.status='admitted'
          and exists(select from patient.bed_allocations ba join hospital.beds hb on hb.id=ba.bed_id
            join hospital.rooms hr on hr.id=hb.room_id join hospital.nurse_ward_memberships mem on mem.ward_id=hr.ward_id
            where ba.encounter_id=e.id and ba.end_at is null and mem.nurse_id=n.user_id and mem.status='active'))
      when n.type='consult_request' then security.has_role(array['doctor']) and security.can_clinical(e.id)
          and cn.encounter_id=e.id and n.user_id in (cn.author_id,cn.recipient_id)
      when n.type='dose_review' then security.has_role(array['doctor']) and e.doctor_id=n.user_id and security.can_clinical(e.id)
      when n.type in ('critical_result','result_released','result_followup') then
           security.has_role(array['doctor']) and security.can_clinical(e.id) and r.status in ('released','amended')
           and o.encounter_id=e.id and (n.type<>'result_followup' or w.owner_id=n.user_id or w.status='needs_assignment')
      when n.type in ('critical_escalated','specimen_recollection') then security.has_role(array['lab'])
           and security.can_item(i.id) and o.encounter_id=e.id
      when n.type='staff_message' then m.recipient_id=n.user_id
      else false end as allowed
  from common.notifications n
  left join patient.encounters e on e.id=n.encounter_id
  left join patient.patients p on p.id=e.patient_id
  left join clinical.clinical_notes cn on cn.id=n.note_id
  left join clinical.consultations c on c.id=cn.id
  left join patient.follow_up_requests f on f.id=n.follow_up_id
  left join patient.bed_allocations a on a.id=n.allocation_id
  left join hospital.beds b on b.id=a.bed_id left join hospital.rooms room on room.id=b.room_id
  left join hospital.wards aw on aw.id=room.ward_id
  left join hospital.wards ward on ward.id=n.ward_id
  left join common.staff_messages m on m.id=n.message_id
  left join common.result_followups w on w.id=n.review_id
  left join laboratory.lab_specimens sp on sp.id=n.specimen_id
  left join laboratory.lab_results r on r.id=n.lab_result_id
  left join clinical.clinical_order_items i on i.id=coalesce(sp.order_item_id,r.order_item_id)
  left join clinical.clinical_orders o on o.id=i.order_id
  left join hospital.services svc on svc.id=i.service_id
  where n.user_id=auth.uid() and security.is_ready()
), tasks as (
  select s.*,
    case
      when superseded_at is not null then 'superseded'
      when type='handover' and accepted_at is not null then 'resolved'
      when type='handover' and note_id is not null and (not same_nurse or visit_status<>'admitted') then 'superseded'
      when type='consult_request' and consult_status in ('closed','reassigned') then 'resolved'
      when type='nurse_assignment' and (moved or occupied_since) then 'superseded'
      when type='nurse_assignment' and ward_id is not null and ward_lead is not null then 'resolved'
      when type='nurse_assignment' and encounter_id is not null and (assigned or visit_status<>'admitted') then 'resolved'
      when type='admission_approved' and (placed or visit_status<>'admitted') then 'resolved'
      when type='dose_review' and reconciled then 'resolved'
      when type='follow_up' and follow_status in ('booked','declined','external') then 'resolved'
      when type='specimen_recollection' and (recollected or stopped) then 'resolved'
      when type='result_followup' and work_status in ('completed','linked','closed') then 'resolved'
      when type='staff_message' and message_read is not null then 'resolved'
      when needs_ack then 'open'
      when type in ('critical_result','critical_escalated') then 'resolved'
      when type='result_released' and amended then 'superseded'
      when type='result_released' and reviewed then 'resolved'
      when allowed is not true or (type='dose_review' and dose_id is null)
        or (type='follow_up' and follow_up_id is null) then 'unavailable'
      else 'open' end as state,
    case type
      when 'admission_approved' then 'placement'
      when 'nurse_assignment' then case when ward_id is not null then 'ward' else 'assignment' end
      when 'handover' then 'handover'
      when 'consult_request' then 'consult'
      when 'follow_up' then 'follow_up'
      when 'dose_review' then 'dose'
      when 'specimen_recollection' then 'recollection'
      when 'result_followup' then 'result_work'
      when 'staff_message' then 'message'
      else 'report' end as destination
  from source s
), resolved as (
  select t.*, (allowed is true and state not in ('unavailable','superseded')) as visible,
    case
      when state='superseded' then 'Superseded'
      when type='handover' and state='resolved' then 'Handover accepted'
      when type='admission_approved' and state='resolved' then case when placed then 'Bed allocated' else 'Stay ended' end
      when type='nurse_assignment' and state='resolved' then 'Staffing resolved'
      when type='specimen_recollection' and state='resolved' then case when stopped then 'Order stopped' else 'Recollected' end
      when needs_ack then 'Acknowledgment required'
      when type='critical_result' and allowed and not reviewed and not amended then 'Acknowledged · review pending'
      when type in ('critical_result','critical_escalated') then 'Acknowledged'
      when state='resolved' then 'Resolved'
      when state='unavailable' then 'No longer available'
      when type='consult_request' then initcap(consult_status)
      when type='result_followup' then initcap(replace(work_status,'_',' '))
      when type='specimen_recollection' then 'Recollection required'
      else 'Pending' end as label
  from tasks t
)
select z.id,case when visible then encounter_id end,case when visible then lab_result_id end,
  case when visible then full_name end,case when visible then mr_number end,
  case when visible then test_label end,case when visible then report_version end,state,label,
  case when visible and (state='open' or destination='report') then destination end,
  case when visible and (state='open' or destination='report') then
    case destination when 'message' then message_id when 'ward' then ward_id
      when 'handover' then note_id when 'consult' then note_id when 'dose' then dose_id
      when 'recollection' then recollect_item when 'result_work' then review_id
      when 'report' then lab_result_id when 'follow_up' then follow_up_id else encounter_id end end,
  (visible and type in ('result_released','critical_result') and not reviewed and not amended),
  user_id,type,case when visible then message else 'The original assignment is no longer available.' end,
  read_at,acknowledged_at,created_at
from resolved z
$$;
revoke all on function common.notice_targets() from public,anon;
grant execute on function common.notice_targets() to authenticated;
create or replace view common.notification_board with(security_invoker=true) as
  select t.notice_id as id,t.recipient as user_id,t.visible_visit as encounter_id,t.visible_report as lab_result_id,
    t.kind as type,t.notice_message as message,t.seen as read_at,t.acknowledged as acknowledged_at,t.sent as created_at,
    (t.kind in ('critical_result','critical_escalated') and t.acknowledged is null and t.task_state<>'superseded') as critical_pending,
    t.patient_name as full_name,t.mr as mr_number,t.test_name,t.version_number,t.task_state,t.task_status,
    t.work_type,t.work_id,t.can_review,(t.seen is null) as unread
  from common.notice_targets() t;

-- A former recipient may still see a redacted receipt, but the base table
-- cannot supply the old visit, clinical note or result keys after access ends.
alter policy hms_notifications_read on common.notifications using(
  security.is_ready() and user_id=auth.uid() and
  (encounter_id is null or security.can_encounter(encounter_id)));

-- Count all of the caller's receipts, including redacted notices. Avoid
-- materializing the full event history for each workspace refresh.
create function common.my_notification_counts() returns table(unread bigint,critical bigint)
language sql stable security definer set search_path='' as $$
  select count(*) filter(where read_at is null),
    count(*) filter(where type in ('critical_result','critical_escalated') and acknowledged_at is null and superseded_at is null)
  from common.notifications where user_id=auth.uid() and security.is_ready()
$$;
revoke all on function common.my_notification_counts() from public,anon;
grant execute on function common.my_notification_counts() to authenticated;
create or replace view common.notification_summary with(security_invoker=true) as
  select 'notifications'::text as id,c.unread,c.critical from common.my_notification_counts() c;

-- Ending a handover must also retire its staff deactivation blocker, even
-- if the former nurse has returned to this patient on a later shift.
create or replace function security.staff_blockers_pre122(p_id uuid) returns text language sql stable security definer set search_path='' as $$
 select concat_ws('; ',
 (select case when count(*)>0 then count(*)||' active patient assignments' end from patient.encounters where status in ('open','admitted') and p_id in (doctor_id,nurse_id)),
 (select case when count(*)>0 then count(*)||' pending tasks/orders' end from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.status in ('pending','in_progress') and o.status in ('signed','in_progress') and (i.assigned_to=p_id or o.reviewer_id=p_id or o.ordered_by=p_id)),
 (select case when count(*)>0 then count(*)||' critical alerts' end from common.notifications where user_id=p_id and type in ('critical_result','critical_escalated') and acknowledged_at is null and superseded_at is null),
 (select case when count(*)>0 then count(*)||' active ward leadership assignments' end from hospital.wards where head_nurse_id=p_id and status='active'),
 (select case when count(*)>0 then count(*)||' pending handovers' end
    from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id
    where n.recipient_id=p_id and n.signed_at is not null and n.accepted_at is null
      and n.note_type='handover' and n.author_id=e.nurse_id and e.status='admitted'
      and security.pending_handover(e.id,e.nurse_id,p_id)
      and not exists(select from common.notifications x where x.note_id=n.id and x.superseded_at is not null)),
 (select case when count(*)>0 then count(*)||' open consultation requests' end
    from clinical.consultations c join clinical.clinical_notes n on n.id=c.id
    where (n.recipient_id=p_id and c.status in ('requested','accepted'))
       or (n.author_id=p_id and c.status not in ('closed','reassigned'))),
 (select case when count(*)>0 then count(*)||' scheduled appointments' end from patient.appointments where doctor_id=p_id and status in ('scheduled','checked_in')));
$$;

-- Keep the same stable ordering in the search RPC and the ordinary PostgREST list.
create or replace function security.search_records(p_schema text,p_table text,p_search text,p_offset integer default 0,p_filters jsonb default '{}')
returns setof jsonb language plpgsql security invoker set search_path='' as $$
 declare ordering text;
 begin
  if not security.is_ready() then raise exception 'An active staff session is required.' using errcode='42501';end if;
  if p_schema<>all(array['security','hospital','patient','clinical','laboratory','finance','common']) or length(p_search)>250 or p_offset<0 then raise exception 'Invalid search request.';end if;
  if not exists(select 1 from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace where n.nspname=p_schema and c.relname=p_table and c.relkind in ('r','v')) then raise exception 'Unknown record source.';end if;
  ordering:=case p_table when 'encounter_board' then 'r.queue_rank,r.priority_rank,r.queue_date desc nulls last,r.token_number nulls last,r.id'
    when 'appointment_board' then 'r.arrival_rank,r.scheduled_at,r.id'
    when 'bed_board' then 'r.ward_name,r.room_number,r.bed_number,r.id'
    when 'awaiting_bed' then 'r.placement_rank,r.approved_at,r.id'
    when 'bed_history' then 'r.start_at desc,r.id'
    when 'booking_impact' then 'r.scheduled_at,r.id'
    when 'follow_up_board' then 'r.follow_up_rank,r.requested_for,r.id'
    when 'consult_board' then 'r.work_rank,r.due_at nulls last,r.signed_at,r.id'
    when 'dose_review_board' then 'r.pending_review desc,r.scheduled_at,r.id'
    when 'order_directory' then 'r.work_rank,r.priority_rank,r.scheduled_at nulls last,r.created_at,r.id'
    when 'nursing_tasks' then 'r.priority_rank,r.scheduled_at nulls last,r.created_at,r.id'
    when 'pending_orders' then 'r.priority_rank,r.scheduled_at nulls last,r.created_at,r.id'
    when 'result_inbox' then 'r.released_at desc,r.id'
    when 'result_worklist' then 'r.work_rank,r.due_at nulls last,r.reviewed_at,r.id'
    when 'notification_board' then 'r.critical_pending desc,r.created_at desc,r.id'
    when 'payment_allocations' then 'r.payment_id,r.invoice_id'
    when 'encounter_timeline' then 'r.occurred_at desc,r.id'
    when 'scheduled_doses' then 'r.scheduled_at,r.id'
    when 'payments' then 'r.paid_at desc,r.id'
    when 'audit_logs' then 'r.created_at desc,r.id'
    when 'staff_messages' then 'r.created_at desc,r.id' else 'r.id' end;
  return query execute format('select to_jsonb(r) from %I.%I r where to_jsonb(r) @> $1 and position(lower($2) in lower(to_jsonb(r)::text))>0 order by %s limit 50 offset $3',p_schema,p_table,ordering) using p_filters,p_search,p_offset;
 end;
$$;
notify pgrst,'reload schema';
commit;
