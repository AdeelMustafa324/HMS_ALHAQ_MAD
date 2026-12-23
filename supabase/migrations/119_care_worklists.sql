-- Staff-facing projections and consistent search/list ordering for 118.
begin;
set local lock_timeout='5s';
select security.command_lock();

-- Preserve existing column positions for dependent views. Do not rely on the
-- physical column order of installations upgraded from an earlier schema.
create or replace view patient.encounter_board with(security_invoker=true) as
  select e.id,e.patient_id,e.appointment_id,e.parent_encounter_id,e.department_id,e.doctor_id,e.nurse_id,
    e.type,e.token_number,e.priority,e.status,e.started_at,e.ended_at,e.approved_by,e.approved_at,e.disposition,
    e.registered_by,e.created_at,e.queue_date,e.queue_status,e.queued_at,e.called_at,
    e.consultation_started_at,e.consultation_ended_at,
    p.full_name,p.mr_number,p.allergy_status,p.gender,p.date_of_birth,
    case when e.status='open' and e.queue_status='no_show' then 1
         when e.status in ('open','admitted') then 0 else 2 end as queue_rank,
    case when e.triage_review or e.priority='emergency' then 0 when e.priority='urgent' then 1 else 2 end as priority_rank,
    e.triage_review,e.closure_reason,e.admission_urgency,e.expected_ward_type,
    case when security.has_role(array['receptionist','head_nurse']) or security.can_clinical(e.id)
         then e.admission_reason end as admission_reason,
    d.name as department_name,dr.full_name as doctor_name,
    (e.type='emergency' and e.status='open' and e.doctor_id is null and e.queue_status in ('waiting','called')) as unassigned_emergency,
    case when e.status='open' and e.queue_status in ('waiting','called')
         then greatest(0,floor(extract(epoch from now()-e.queued_at)/60))::int end as waiting_minutes,
    case when p.allergy_status='known' and security.can_clinical(e.id) then
      not exists(select from patient.patient_allergies a where a.patient_id=e.patient_id and a.status='active')
      else false end as allergy_pending,
    a.status as bed_status, b.bed_number,w.name as ward_name,
    (e.status='admitted' and a.id is not null and e.nurse_id is null) as needs_nurse,
    (e.status='open' and e.queue_status='no_show' and e.queue_date=(now() at time zone 'Asia/Karachi')::date) as can_recall,
    (e.status='admitted' and a.id is not null and e.nurse_id is null and w.head_nurse_id is null) as needs_ward_lead,
    case when security.can_clinical(e.id) then p.allergy_status='unknown'
      and exists(select from patient.patient_allergies x where x.patient_id=e.patient_id and x.entered_in_error_at is not null)
      else false end as allergy_review,
    case when e.type='opd' and e.nurse_id is null and e.status='open' then
      patient.outpatient_work_pending(e.id) else false end as outpatient_work_pending
  from patient.encounters e join patient.patients p on p.id=e.patient_id
  left join hospital.departments d on d.id=e.department_id
  left join security.staff_directory dr on dr.id=e.doctor_id
  left join patient.bed_allocations a on a.encounter_id=e.id and a.end_at is null and a.status in ('reserved','occupied')
  left join hospital.beds b on b.id=a.bed_id left join hospital.rooms r on r.id=b.room_id
  left join hospital.wards w on w.id=r.ward_id;
create or replace view patient.awaiting_bed with(security_invoker=true) as
  select e.*,case e.admission_urgency when 'emergency' then 0 when 'urgent' then 1 else 2 end as placement_rank
  from patient.encounter_board e
  where e.type='ipd' and e.status='admitted' and e.approved_by is not null and e.bed_status is null;

create or replace view patient.bed_board with(security_invoker=true) as
  select b.id,b.bed_number,b.operational_status,r.room_number,r.daily_rate,w.name as ward_name,
    oc.occupancy,p.full_name,e.nurse_id,w.department_id,r.category,p.mr_number,
    w.name||' · Bed '||b.bed_number as display_name,
    (oc.occupancy='available' and b.operational_status='available' and r.status='active' and w.status='active') as can_allocate,
    case when w.status<>'active' then 'Ward inactive' when r.status<>'active' then 'Room inactive'
      when b.operational_status='available' then 'In service' else initcap(replace(b.operational_status,'_',' ')) end as bed_condition,
    (w.head_nurse_id is null) as needs_ward_lead
  from hospital.beds b join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id
  join hospital.occupancy_rows() oc on oc.bed_id=b.id
  left join patient.bed_allocations a on a.bed_id=b.id and a.end_at is null and a.status in ('reserved','occupied')
  left join patient.encounters e on e.id=a.encounter_id left join patient.patients p on p.id=e.patient_id;
create or replace view patient.bed_choices with(security_invoker=true) as
  select a.*,b.department_id,b.category,b.ward_name,b.room_number,b.bed_number,b.needs_ward_lead from patient.available_beds a
    join patient.bed_board b on b.id=a.id;
create or replace view patient.bed_history with(security_invoker=true) as
  select a.*,e.status as encounter_status,e.department_id,e.mr_number,
    e.expected_ward_type,e.admission_urgency,e.department_name,x.placement_reason,
    e.admission_reason,(e.needs_nurse and a.end_at is null) as needs_nurse,
    (e.needs_ward_lead and a.end_at is null) as needs_ward_lead
  from patient.allocation_board a join patient.encounter_board e on e.id=a.encounter_id
    join patient.bed_allocations x on x.id=a.id;

create or replace view patient.appointment_board with(security_invoker=true) as
  select a.id,a.patient_id,a.doctor_id,a.service_id,a.scheduled_at,a.end_at,a.status,a.reason,a.booked_by,a.created_at,
    p.mr_number,p.full_name,h.name as service_name,dr.full_name as booked_doctor,
    current_dr.full_name as treating_doctor,a.change_reason,a.revision,
    case when a.status<>'scheduled' then 3 when timing.today then 0 when a.scheduled_at>now() then 1 else 2 end as arrival_rank,
    (a.status='scheduled' and timing.today and timing.available) as can_check_in,
    (a.status='scheduled' and a.end_at<=now()) as expired,
    (a.status='scheduled' and (not timing.available or a.end_at<=now())) as needs_review,
    case when a.status='scheduled' then
      case when not timing.available then 'Doctor or service unavailable'
           when a.end_at<=now() then 'Slot ended · review arrival'
           when timing.today then 'Due today' else 'Upcoming' end end as arrival,dr.department_id
  from patient.appointments a left join patient.patients p on p.id=a.patient_id
  left join hospital.services h on h.id=a.service_id
  left join security.doctor_directory dr on dr.id=a.doctor_id
  left join hospital.departments d on d.id=h.department_id
  left join patient.encounters e on e.appointment_id=a.id left join security.staff_directory current_dr on current_dr.id=e.doctor_id
  cross join lateral(select (a.scheduled_at at time zone 'Asia/Karachi')::date=(now() at time zone 'Asia/Karachi')::date as today,
    coalesce(dr.availability_status='available' and h.status='active' and h.type='consultation'
      and h.department_id=dr.department_id and d.status='active' and d.department_type='clinical',false) as available) timing;

-- Counts and appointment times only, so setup screens do not expose patient identities.
create function patient.booking_impact_rows()
returns table(id uuid,service_id uuid,doctor_id uuid,scheduled_at timestamptz,end_at timestamptz)
language sql stable security definer set search_path='' as $$
  select id,service_id,doctor_id,scheduled_at,end_at from patient.appointments
    where status='scheduled' and (security.has_role(array['admin'])
      or (security.has_role(array['doctor']) and doctor_id=auth.uid()))
$$;
revoke all on function patient.booking_impact_rows() from public,anon;
grant execute on function patient.booking_impact_rows() to authenticated;
create view patient.booking_impact with(security_invoker=true) as select * from patient.booking_impact_rows();
create view patient.follow_up_board with(security_invoker=true) as
  select f.*,e.patient_id,e.doctor_id,e.department_id,p.full_name,p.mr_number,dr.full_name as requesting_doctor,
    (f.status in ('pending','deferred')) as outstanding,
    case when f.status='pending' or (f.status='deferred' and f.requested_for<=(now() at time zone 'Asia/Karachi')::date)
         then 0 when f.status='deferred' then 1 else 2 end as follow_up_rank
  from patient.follow_up_requests f join patient.encounters e on e.id=f.encounter_id
    join patient.patients p on p.id=e.patient_id left join security.staff_directory dr on dr.id=e.doctor_id;

create view clinical.consult_board with(security_invoker=true) as
  select c.*,n.encounter_id,n.content,n.signed_at,n.accepted_at,n.author_id,n.recipient_id,p.full_name,p.mr_number,
    requestor.full_name as requesting_doctor,rec.full_name as consultant,ans.content as reply,ans.signed_at as replied_at,
    (c.status in ('requested','accepted') and c.due_at<now()) as overdue,
    case when c.status in ('closed','reassigned') then 2
      when (n.recipient_id=auth.uid() and c.status in ('requested','accepted')) or
           (n.author_id=auth.uid() and c.status in ('declined','replied')) then 0 else 1 end as work_rank
  from clinical.consultations c join clinical.clinical_notes n on n.id=c.id
    join patient.encounters e on e.id=n.encounter_id join patient.patients p on p.id=e.patient_id
    left join security.staff_directory requestor on requestor.id=n.author_id
    left join security.staff_directory rec on rec.id=n.recipient_id
    left join clinical.clinical_notes ans on ans.id=c.reply_id;
create view clinical.dose_review_board with(security_invoker=true) as
  select m.*,r.outcome,r.dose as verified_dose,r.administered_at as verified_time,r.reviewed_at,
    r.reviewed_by,r.reason as review_reason,e.doctor_id,(r.id is null) as pending_review,
    coalesce(r.outcome,'review_pending') as effective_outcome
  from clinical.medication_history m join patient.encounters e on e.id=m.encounter_id
    left join clinical.dose_resolutions r on r.id=m.id where m.entered_in_error_at is not null;

-- Keep original and verified outcomes side by side on the history screen.
create or replace view clinical.medication_history with(security_invoker=true) as
  select a.*,b.encounter_id,b.medication_name,b.dose as prescribed_dose,b.route,b.full_name,b.mr_number,
    case when a.entered_in_error_at is null then a.status
         else coalesce(r.outcome,'review_pending') end as effective_outcome,
    r.dose as verified_dose,r.administered_at as verified_time,r.reviewed_at,r.reason as review_reason
  from clinical.medication_administrations a join clinical.item_board b on b.id=a.order_item_id
    left join clinical.dose_resolutions r on r.id=a.id;

-- Both 103 and 112 expanded i.* before 118 added previous_item_id.
-- Some existing installations put medication_name fifth instead of last.
-- Keep the original 15 columns in their installed order without exposing new fields.
do $views$
declare item_columns text;
begin
  select string_agg(format('i.%I',attname),', ' order by attnum) into item_columns
  from pg_catalog.pg_attribute
  where attrelid='clinical.clinical_order_items'::regclass and attnum>0 and not attisdropped
    and attname in ('id','order_id','service_id','assigned_to','instructions','dose','route',
      'frequency','duration','quantity','scheduled_at','performed_at','performed_by','status','medication_name');

  execute format($tasks$
  create or replace view clinical.nursing_tasks with(security_invoker=true) as
  select %s,
    e.id as encounter_id,p.full_name,p.mr_number,o.priority,o.created_at,
    case o.priority when 'stat' then 0 when 'urgent' then 1 else 2 end as priority_rank,
    case when i.scheduled_at is null then 'No time set' when i.scheduled_at<now() then 'Overdue' else 'Scheduled' end as timing
  from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
  join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
  where o.order_type='nursing_task' and o.status in ('signed','in_progress')
    and i.status in ('pending','in_progress') and e.status in ('open','admitted')
  $tasks$,item_columns);

  execute format($items$
  create or replace view clinical.item_board with(security_invoker=true) as
  select %s,
    o.status as order_status,o.order_type,o.ordered_by,o.encounter_id,p.full_name,p.mr_number,
    s.name as service_name,m.starts_at,m.ends_at,m.interval_minutes,prev.scheduled_at as previous_time,i.previous_item_id
  from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
    join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
    left join hospital.services s on s.id=i.service_id left join clinical.medication_schedules m on m.order_item_id=i.id
    left join clinical.clinical_order_items prev on prev.id=i.previous_item_id
  $items$,item_columns);
end $views$;

create or replace view laboratory.pending_orders with(security_invoker=true) as
  select i.id,i.service_id,o.encounter_id,o.priority,o.ordered_by,o.created_at,p.full_name,p.mr_number,s.name as test_name,
    case o.priority when 'stat' then 0 when 'urgent' then 1 else 2 end as priority_rank,i.scheduled_at
  from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
    join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
    join hospital.services s on s.id=i.service_id
  where o.order_type='lab' and o.signed_at is not null and i.status in ('pending','in_progress')
    and not exists(select from laboratory.lab_specimens sp where sp.order_item_id=i.id and sp.status<>'rejected');
create or replace view clinical.order_directory with(security_invoker=true) as
  select o.*,concat_ws(' · ',p.full_name,p.mr_number,upper(e.type),'Token '||e.token_number,
      initcap(replace(o.order_type,'_',' ')),
      to_char(o.created_at at time zone 'Asia/Karachi','DD Mon HH24:MI:SS')) as display_name,
    p.full_name,p.mr_number,case o.priority when 'stat' then 0 when 'urgent' then 1 else 2 end as priority_rank,
    case when o.status in ('draft','signed','in_progress') then 0 else 1 end as work_rank,
    (select min(coalesce(s.starts_at,i.scheduled_at)) from clinical.clinical_order_items i
      left join clinical.medication_schedules s on s.order_item_id=i.id
      where i.order_id=o.id and i.status in ('pending','in_progress')) as scheduled_at,
    e.type,e.token_number,e.started_at,(o.status in ('signed','in_progress')) as active_order
  from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id
    join patient.patients p on p.id=e.patient_id;
create or replace view clinical.draft_order_choices with(security_invoker=true) as
  select * from clinical.order_directory where status='draft' and ordered_by=auth.uid();

-- Only chart-authorized staff may inspect unfinished clinical work.
create view clinical.transition_review with(security_invoker=true) as
  select n.id,n.encounter_id,'note'::text as kind,n.author_id as owner_id,d.full_name as owner_name,
    n.note_type as subject,n.content as description,n.created_at as event_time,n.signed_at,
    'draft'::text as status
  from clinical.clinical_notes n left join security.staff_directory d on d.id=n.author_id
  where n.signed_at is null and n.previous_note_id is null
  union all
  select o.id,o.encounter_id,'order',o.ordered_by,d.full_name,o.order_type,
    string_agg(concat_ws(' · ',i.medication_name,i.dose,i.route,i.instructions,
      to_char(i.scheduled_at at time zone 'Asia/Karachi','DD Mon HH24:MI'),
      case when s.id is not null then remaining.total||' outstanding' end,
      to_char(remaining.first_due at time zone 'Asia/Karachi','"next" DD Mon HH24:MI'),
      case when remaining.total>1 then to_char(remaining.last_due at time zone 'Asia/Karachi','"through" DD Mon HH24:MI') end,
      case when s.id is not null or i.scheduled_at is not null then 'Karachi' end),E'\n' order by i.scheduled_at,i.id),
    o.created_at,o.signed_at,o.status
  from clinical.clinical_orders o left join clinical.clinical_order_items i on i.order_id=o.id and i.status in ('pending','in_progress')
    left join clinical.medication_schedules s on s.order_item_id=i.id
    left join lateral (
      select count(*) as total,min(due.at) as first_due,max(due.at) as last_due
      from generate_series(s.starts_at,s.ends_at,s.interval_minutes * interval '1 minute') due(at)
      where not exists (select from clinical.medication_administrations a
        where a.order_item_id=i.id and a.scheduled_at=due.at)
    ) remaining on s.id is not null
    left join security.staff_directory d on d.id=o.ordered_by
  where security.can_clinical(o.encounter_id) and
      (o.status='draft' or (o.order_type in ('medication','nursing_task') and o.status in ('signed','in_progress')))
  group by o.id,d.full_name
  union all
  select m.id,m.encounter_id,'dose',m.doctor_id,d.full_name,'medication_review',m.medication_name,m.scheduled_at,null,'pending'
  from clinical.dose_review_board m left join security.staff_directory d on d.id=m.doctor_id where m.pending_review
  union all
  select c.id,c.encounter_id,'consult',c.author_id,c.requesting_doctor,'consultation',c.content,c.signed_at,c.signed_at,c.status
   from clinical.consult_board c where c.status not in ('closed','reassigned')
  union all
  select e.id,e.id,'documentation',e.doctor_id,null,'consultation',null,e.started_at,null,'missing'
    from patient.encounters e where e.doctor_id=auth.uid() and e.status='open'
      and e.queue_status='in_consultation' and security.can_clinical(e.id)
      and not exists(select from clinical.clinical_notes n where n.encounter_id=e.id
        and n.author_id=auth.uid() and n.note_type in ('consultation','progress'));

revoke all on patient.booking_impact,patient.follow_up_board,clinical.consult_board,clinical.dose_review_board,
  clinical.transition_review from public,anon,authenticated;
grant select on patient.booking_impact,patient.follow_up_board,clinical.consult_board,clinical.dose_review_board,
  clinical.transition_review to authenticated;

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
