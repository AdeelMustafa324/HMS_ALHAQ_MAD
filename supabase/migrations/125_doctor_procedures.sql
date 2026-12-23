-- F06 and F27. Use the existing signed-order, item and charge lifecycle.
begin;
set local lock_timeout='5s';
select security.command_lock();

alter table clinical.clinical_orders drop constraint clinical_orders_hms_check,
  drop constraint if exists clinical_orders_order_type_check,
  add constraint clinical_orders_hms_check check (
    order_type in ('lab','medication','nursing_task','procedure') and
    status in ('draft','signed','in_progress','completed','cancelled') and priority in ('routine','urgent','stat'));

create function clinical.require_procedure(visit uuid, service uuid) returns void
language plpgsql set search_path='' as $$
begin
  perform 1 from patient.encounters e join hospital.departments d on d.id=e.department_id
    join hospital.services s on s.department_id=d.id
    where e.id=visit and e.status in ('open','admitted') and e.doctor_id=auth.uid()
      and d.department_type='clinical' and d.status='active'
      and s.id=service and s.status='active' and s.type='procedure' for share of d,s;
  if not found then raise exception 'Choose an active procedure in the assigned visit department.'; end if;
end $$;

-- A procedure cannot be billed by disguising it as a nursing task. Previously
-- recorded services are preserved, including cancellation of retired services.
create function clinical.check_procedure_item() returns trigger
language plpgsql security definer set search_path='' as $$
declare parent clinical.clinical_orders;
begin
  select * into parent from clinical.clinical_orders where id=new.order_id for update;
  if parent.order_type<>'procedure' then
    if (tg_op='INSERT' or new.service_id is distinct from old.service_id)
        and exists(select from hospital.services where id=new.service_id and type='procedure') then
      raise exception 'Use a doctor procedure order for this service.';
    end if;
    return new;
  end if;
  if tg_op='UPDATE' and old.status in ('completed','cancelled') then
    raise exception 'A finished procedure cannot change.';
  end if;
  if new.status='cancelled' then return new; end if;
  perform security.require_role(array['doctor']);
  if parent.ordered_by<>auth.uid() then raise exception 'Select your assigned procedure.'; end if;
  perform clinical.require_procedure(parent.encounter_id,new.service_id);
  if coalesce(new.quantity,1)<>1 then raise exception 'Each completed procedure is charged once.';end if;
  new.quantity:=1;
  if exists(select from clinical.clinical_order_items other where other.order_id=new.order_id
      and other.service_id=new.service_id and other.id<>new.id and other.status<>'cancelled') then
    raise exception 'This procedure is already on this order.';
  end if;
  if new.status='completed' then
    if tg_op<>'UPDATE' or old.status not in ('pending','in_progress') or parent.signed_at is null or
       parent.status not in ('signed','in_progress') or new.performed_by is distinct from auth.uid() or
       new.performed_at is null then raise exception 'Complete an active signed procedure only once.'; end if;
  elsif parent.status<>'draft' or new.performed_at is not null or new.performed_by is not null then
    raise exception 'Select your own draft procedure.';
  end if;
  return new;
end $$;
create trigger procedure_item_guard before insert or update on clinical.clinical_order_items
  for each row execute function clinical.check_procedure_item();

create or replace function clinical.hms_command(p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare key text; fp text; prior jsonb; saved jsonb; visit uuid; parent clinical.clinical_orders;
  rid uuid; current_identity jsonb; item record; note text;
begin
  if p_action is null or p_action not in ('create_order','sign_order','stop_order','cancel_order','amend_order',
      'edit_order_item','add_order_item','configure_schedule','complete_procedure') then
    return security.execute_command('clinical',p_action,p_payload);
  end if;
  perform security.command_lock();
  perform security.require_role(array['doctor']);
  key:=security.required_text(p_payload,'request_id');
  fp:=md5('clinical'||p_action||p_payload::text);
  select changes into prior from security.audit_logs where user_id=auth.uid() and action='command' and record_key=key;
  if found then
    if prior->>'fingerprint' is distinct from fp then raise exception 'This retry differs from the saved request.'; end if;
    return prior->'result';
  end if;
  rid:=nullif(p_payload->>'id','')::uuid;
  if p_action='create_order' then visit:=(p_payload->>'encounter_id')::uuid;
  else
    select o.* into parent from clinical.clinical_orders o where o.id=case
      when p_action='add_order_item' then (p_payload->>'order_id')::uuid
      when p_action in ('edit_order_item','configure_schedule','complete_procedure') then
        (select i.order_id from clinical.clinical_order_items i where i.id=rid)
      else rid end for update;
    visit:=parent.encounter_id;
  end if;
  -- Older clients still get the live access and status check. Interactive
  -- clients also bind the exact identity they reviewed, inside the command lock.
  select jsonb_build_object('id',e.id,'mr_number',p.mr_number,'full_name',p.full_name)
    into current_identity from patient.encounters e join patient.patients p on p.id=e.patient_id
    where e.id=visit and e.status in ('open','admitted') and security.can_clinical(e.id)
    for update of e,p;
  if not found then raise exception 'Select an assigned open visit. Refresh orders.';end if;
  if p_payload ? 'reviewed_visit' and p_payload->'reviewed_visit' is distinct from current_identity then
    raise exception 'Patient details changed. Refresh and review the patient before saving.';
  end if;
  if p_action='create_order' and p_payload->>'order_type'='procedure' and not exists(
      select from patient.encounters where id=visit and doctor_id=auth.uid()) then
    raise exception 'Only the assigned doctor may order a procedure.';
  end if;
  if p_action='sign_order' and parent.order_type='procedure' then
    for item in select service_id from clinical.clinical_order_items where order_id=rid and status='pending'
    loop perform clinical.require_procedure(visit,item.service_id); end loop;
  end if;
  if p_action<>'complete_procedure' then
    return security.execute_command('clinical',p_action,p_payload);
  end if;
  if parent.order_type is distinct from 'procedure' or parent.status not in ('signed','in_progress')
      or parent.ordered_by<>auth.uid() or parent.signed_at is null then
    raise exception 'Select your active signed procedure.';
  end if;
  note:=security.required_text(p_payload,'reason');
  perform security.validate_input('reason',note);
  update clinical.clinical_order_items set status='completed',performed_by=auth.uid(),performed_at=now()
    where id=rid and order_id=parent.id and status in ('pending','in_progress') and performed_at is null;
  if not found then raise exception 'This procedure has already been completed or stopped.';end if;
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,after_ids)
    values(visit,auth.uid(),p_action,note,jsonb_build_object('order_item_id',rid));
  saved:=jsonb_build_object('id',rid);
  insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
    values(auth.uid(),'command','clinical',key,jsonb_build_object('fingerprint',fp,'action',p_action,'result',saved),now());
  return saved;
end $$;

create view clinical.procedure_board with(security_invoker=true) as
  select b.*,o.priority,o.priority_rank,o.created_at,o.visit_label
    from clinical.item_board b join clinical.order_directory o on o.id=b.order_id
    join patient.encounters e on e.id=b.encounter_id
  where b.order_type='procedure' and b.order_status in ('signed','in_progress')
    and b.status in ('pending','in_progress') and e.status in ('open','admitted')
    and b.ordered_by=auth.uid() and e.doctor_id=auth.uid() and security.has_role(array['doctor']);
revoke all on clinical.procedure_board from public,anon,authenticated;
grant select on clinical.procedure_board to authenticated,service_role;
revoke all on function clinical.check_procedure_item(),clinical.require_procedure(uuid,uuid)
  from public,anon,authenticated;
revoke all on function clinical.hms_command(text,jsonb) from public,anon;
grant execute on function clinical.hms_command(text,jsonb) to authenticated;

-- Keep a signed procedure visible to the responsible doctor until it is
-- explicitly completed or stopped, including during discharge review.
create function patient.check_pending_procedures() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (new.status not in ('open','admitted') or old.doctor_id is distinct from new.doctor_id
      or old.department_id is distinct from new.department_id) and
    exists(select from clinical.clinical_orders o where o.encounter_id=old.id
      and o.order_type='procedure' and o.status in ('draft','signed','in_progress')) then
    raise exception 'Unfinished orders remain. Complete, stop or cancel the procedure before changing the visit.';
  end if;
  return new;
end $$;
revoke all on function patient.check_pending_procedures() from public,anon,authenticated;
create trigger procedure_transition before update of status,doctor_id,department_id on patient.encounters
  for each row execute function patient.check_pending_procedures();

create or replace view clinical.transition_review with(security_invoker=true) as
  select n.id,n.encounter_id,'note'::text as kind,n.author_id as owner_id,d.full_name as owner_name,
    n.note_type as subject,n.content as description,n.created_at as event_time,n.signed_at,
    'draft'::text as status
  from clinical.clinical_notes n left join security.staff_directory d on d.id=n.author_id
  where n.signed_at is null and n.previous_note_id is null
  union all
  select o.id,o.encounter_id,'order',o.ordered_by,d.full_name,o.order_type,
    string_agg(concat_ws(' · ',service.name,i.medication_name,i.dose,i.route,i.instructions,
      to_char(i.scheduled_at at time zone 'Asia/Karachi','DD Mon HH24:MI'),
      case when s.id is not null then remaining.total||' outstanding' end,
      to_char(remaining.first_due at time zone 'Asia/Karachi','"next" DD Mon HH24:MI'),
      case when remaining.total>1 then to_char(remaining.last_due at time zone 'Asia/Karachi','"through" DD Mon HH24:MI') end,
      case when s.id is not null or i.scheduled_at is not null then 'Karachi' end),E'\n' order by i.scheduled_at,i.id),
    o.created_at,o.signed_at,o.status
  from clinical.clinical_orders o left join clinical.clinical_order_items i on i.order_id=o.id and i.status in ('pending','in_progress')
    left join hospital.services service on service.id=i.service_id
    left join clinical.medication_schedules s on s.order_item_id=i.id
    left join lateral (
      select count(*) as total,min(due.at) as first_due,max(due.at) as last_due
      from generate_series(s.starts_at,s.ends_at,s.interval_minutes * interval '1 minute') due(at)
      where not exists (select from clinical.medication_administrations a
        where a.order_item_id=i.id and a.scheduled_at=due.at)
    ) remaining on s.id is not null
    left join security.staff_directory d on d.id=o.ordered_by
  where security.can_clinical(o.encounter_id) and
      (o.status='draft' or (o.order_type in ('medication','nursing_task','procedure') and o.status in ('signed','in_progress')))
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

notify pgrst,'reload schema';
commit;
