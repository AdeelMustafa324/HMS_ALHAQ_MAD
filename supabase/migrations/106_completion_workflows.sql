-- Reviewed locally only. Requested feature extensions; apply after 100-105 on the NEW project.
begin;
alter table clinical.clinical_orders add column previous_order_id uuid constraint clinical_orders_previous_order_id_fkey references clinical.clinical_orders(id) on delete restrict;
alter table clinical.clinical_orders add column amendment_reason text;
alter table clinical.clinical_orders add column stop_reason text;
alter table clinical.clinical_orders add column stopped_by uuid constraint clinical_orders_stopped_by_fkey references security.profiles(id) on delete restrict;
alter table clinical.clinical_orders add column stopped_at timestamptz;
create unique index one_order_replacement on clinical.clinical_orders(previous_order_id) where status<>'cancelled';
alter table laboratory.lab_result_values add column automatic_flag text;
alter table laboratory.lab_result_values add column override_reason text;
alter table laboratory.lab_result_values add column overridden_by uuid constraint lab_result_values_overridden_by_fkey references security.profiles(id) on delete restrict;
alter table laboratory.lab_result_values add column overridden_at timestamptz;
create table clinical.medication_schedules (
 id uuid primary key default gen_random_uuid(),
 order_item_id uuid not null unique constraint medication_schedules_order_item_id_fkey references clinical.clinical_order_items(id) on delete restrict,
 starts_at timestamptz not null, ends_at timestamptz not null,
 interval_minutes integer not null check(interval_minutes>0),
 created_by uuid not null constraint medication_schedules_created_by_fkey references security.profiles(id) on delete restrict,
 check(ends_at>=starts_at and extract(epoch from ends_at-starts_at)/60/interval_minutes<=10000)
);
create table hospital.nurse_ward_memberships (
 id uuid primary key default gen_random_uuid(),
 nurse_id uuid not null constraint nurse_ward_memberships_nurse_id_fkey references security.profiles(id) on delete restrict,
 ward_id uuid not null constraint nurse_ward_memberships_ward_id_fkey references hospital.wards(id) on delete restrict,
 status text not null check(status in ('active','inactive')),
 assigned_by uuid not null constraint nurse_ward_memberships_assigned_by_fkey references security.profiles(id) on delete restrict,
 updated_at timestamptz not null default now(), unique(nurse_id,ward_id)
);
-- Preserve existing valid assignments when installing this extension on staging.
insert into hospital.nurse_ward_memberships(nurse_id,ward_id,status,assigned_by)
 select distinct e.nurse_id,r.ward_id,'active',a.allocated_by
 from patient.encounters e join patient.bed_allocations a on a.encounter_id=e.id
 join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id
 where e.nurse_id is not null and a.end_at is null on conflict(nurse_id,ward_id) do nothing;
alter table clinical.medication_schedules enable row level security;
alter table hospital.nurse_ward_memberships enable row level security;
create policy hms_schedules_read on clinical.medication_schedules for select to authenticated using(security.can_item(order_item_id));
create policy hms_memberships_read on hospital.nurse_ward_memberships for select to authenticated using(security.is_ready() and (nurse_id=auth.uid() or security.has_role(array['admin']) or exists(select 1 from hospital.wards w where w.id=ward_id and w.head_nurse_id=auth.uid())));
grant select on clinical.medication_schedules,hospital.nurse_ward_memberships to authenticated;
grant all on clinical.medication_schedules,hospital.nurse_ward_memberships to service_role;
create trigger hms_audit after insert or update or delete on clinical.medication_schedules for each row execute function security.audit_change();
create trigger hms_audit after insert or update or delete on hospital.nurse_ward_memberships for each row execute function security.audit_change();
create or replace function clinical.guard_schedule() returns trigger language plpgsql set search_path='' as $$
 begin
  if exists(select 1 from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=coalesce(new.order_item_id,old.order_item_id) and o.status<>'draft') then raise exception 'Signed schedules are locked. Amend the order.';end if;
  return coalesce(new,old);
 end;
$$;
create trigger hms_schedule_locked before insert or update or delete on clinical.medication_schedules for each row execute function clinical.guard_schedule();
create view clinical.scheduled_doses with(security_invoker=true) as
 select md5(s.id::text||extract(epoch from due.at)::text)::uuid as id,s.id as schedule_id,i.id as order_item_id,
 e.id as encounter_id,p.full_name,p.mr_number,i.medication_name,i.dose,i.route,due.at as scheduled_at,
 case when due.at<now() then 'overdue' else 'scheduled' end as status
 from clinical.medication_schedules s join clinical.clinical_order_items i on i.id=s.order_item_id
 join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
 cross join lateral generate_series(s.starts_at,least(s.ends_at,now()+interval '24 hours'),s.interval_minutes*interval '1 minute') due(at)
 where o.status in ('signed','in_progress') and i.status in ('pending','in_progress') and e.status in ('open','admitted')
 and not exists(select 1 from clinical.medication_administrations m where m.order_item_id=i.id and m.scheduled_at=due.at);
create view hospital.nurse_roster with(security_invoker=true) as
 select m.*,d.full_name,w.name as ward_name from hospital.nurse_ward_memberships m
 join security.staff_directory d on d.id=m.nurse_id join hospital.wards w on w.id=m.ward_id;

-- Search executes with the caller's table grants and RLS, never owner access.
create function security.search_records(p_schema text,p_table text,p_search text,p_offset integer default 0,p_filters jsonb default '{}')
returns setof jsonb language plpgsql security invoker set search_path='' as $$
 declare ordering text;
 begin
  if not security.is_ready() then raise exception 'An active staff session is required.' using errcode='42501';end if;
  if p_schema<>all(array['security','hospital','patient','clinical','laboratory','finance','common']) or length(p_search)>250 or p_offset<0 then raise exception 'Invalid search request.';end if;
  if not exists(select 1 from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace where n.nspname=p_schema and c.relname=p_table and c.relkind in ('r','v')) then raise exception 'Unknown record source.';end if;
  ordering:=case p_table when 'encounter_board' then 'r.queue_rank,r.priority_rank,r.queue_date desc nulls last,r.token_number nulls last,r.id'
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
revoke all on function security.search_records(text,text,text,integer,jsonb) from public,anon;
grant execute on function security.search_records(text,text,text,integer,jsonb) to authenticated;

-- Keep the original dispatcher intact and wrap only the new/extended commands.
alter function security.execute_command(text,text,jsonb) rename to execute_command_v1;
create function security.execute_command(p_schema text,p_action text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
 declare actor uuid:=auth.uid();rid uuid:=nullif(p_payload->>'id','')::uuid;
 request_key text;fingerprint text;prior jsonb;result jsonb;target uuid;related uuid;old_item record;rec record;parent record;new_item uuid;ward_key uuid;
 begin
  if not ((p_schema='clinical' and p_action=any(array['amend_order','edit_order_item','configure_schedule','sign_order','stop_order','record_scheduled_dose','record_medication_administration','accept_handover']))
   or (p_schema='hospital' and p_action='set_nurse_ward') or (p_schema='patient' and p_action in ('assign_nurse','transfer_bed','print'))
   or (p_schema='laboratory' and p_action in ('override_result_flag','save_result_value'))
   or (p_schema='finance' and p_action='add_consultation_charge')) then
   return security.execute_command_v1(p_schema,p_action,p_payload);
  end if;
  if not security.is_ready() then raise exception 'An active staff session is required.' using errcode='42501';end if;
  request_key:=security.required_text(p_payload,'request_id');fingerprint:=md5(p_schema||p_action||p_payload::text);
  perform pg_advisory_xact_lock(hashtextextended(actor::text||request_key,0));
  select changes into prior from security.audit_logs where user_id=actor and action='command' and record_key=request_key;
  if found then
   if prior->>'fingerprint'<>fingerprint then raise exception 'This retry differs from the saved request. Reopen the form.';end if;
   return prior->'result';
  end if;
  if p_schema='clinical' and p_action in ('amend_order','edit_order_item','configure_schedule','sign_order','stop_order') then
   perform security.require_role(array['doctor']);
   if p_action in ('edit_order_item','configure_schedule') then select order_id into related from clinical.clinical_order_items where id=rid;else related:=rid;end if;
   select * into parent from clinical.clinical_orders where id=related for update;
   if not found or parent.ordered_by<>actor or not security.can_clinical(parent.encounter_id) then raise exception 'Select your own assigned order.';end if;
   perform 1 from patient.encounters where id=parent.encounter_id and status in ('open','admitted') for update;
   if not found then raise exception 'This visit is closed.';end if;
   if p_action='amend_order' then
    if parent.status not in ('signed','in_progress') then raise exception 'Only an active signed order can be amended.';end if;
    if exists(select 1 from clinical.clinical_order_items i where i.order_id=rid and (i.performed_at is not null or exists(select 1 from laboratory.lab_specimens sp where sp.order_item_id=i.id and sp.status<>'rejected'))) and parent.order_type<>'medication' then raise exception 'This order has work in progress. Record a new order instead.';end if;
    insert into clinical.clinical_orders(encounter_id,ordered_by,order_type,priority,status,previous_order_id,amendment_reason)
     values(parent.encounter_id,actor,parent.order_type,parent.priority,'draft',rid,security.required_text(p_payload,'reason')) returning id into target;
    insert into clinical.clinical_order_items(order_id,service_id,medication_name,dose,route,frequency,duration,instructions,quantity,status)
     select target,service_id,medication_name,dose,route,frequency,duration,instructions,quantity,'pending' from clinical.clinical_order_items where order_id=rid and status<>'cancelled';
   elsif p_action='edit_order_item' then
    if parent.status<>'draft' then raise exception 'Only draft items can be edited.';end if;
    if parent.order_type='medication' then perform security.required_text(p_payload,'medication_name');perform security.required_text(p_payload,'dose');perform security.required_text(p_payload,'route');perform security.required_text(p_payload,'frequency');end if;
    if parent.order_type='lab' and not exists(select 1 from hospital.services where id=nullif(p_payload->>'service_id','')::uuid and type='lab' and status='active') then raise exception 'Choose an active lab service.';end if;
    update clinical.clinical_order_items set service_id=nullif(p_payload->>'service_id','')::uuid,medication_name=p_payload->>'medication_name',dose=p_payload->>'dose',route=p_payload->>'route',frequency=p_payload->>'frequency',duration=p_payload->>'duration',instructions=p_payload->>'instructions',quantity=nullif(p_payload->>'quantity','')::numeric where id=rid returning id into target;
   elsif p_action='configure_schedule' then
    if parent.status<>'draft' or parent.order_type<>'medication' then raise exception 'Configure a draft medication item.';end if;
    insert into clinical.medication_schedules(order_item_id,starts_at,ends_at,interval_minutes,created_by)
     values(rid,(p_payload->>'starts_at')::timestamptz,(p_payload->>'ends_at')::timestamptz,(p_payload->>'interval_minutes')::integer,actor)
     on conflict(order_item_id) do update set starts_at=excluded.starts_at,ends_at=excluded.ends_at,interval_minutes=excluded.interval_minutes returning id into target;
   elsif p_action='sign_order' then
    if parent.order_type='medication' and exists(select 1 from clinical.clinical_order_items i where i.order_id=rid and not exists(select 1 from clinical.medication_schedules s where s.order_item_id=i.id)) then raise exception 'Configure an explicit schedule for every medication item before signing.';end if;
    if parent.previous_order_id is not null then
     perform 1 from clinical.clinical_orders where id=parent.previous_order_id and status in ('signed','in_progress') for update;
     if not found then raise exception 'The original order is no longer active.';end if;
     if parent.order_type<>'medication' and exists(select 1 from clinical.clinical_order_items i where i.order_id=parent.previous_order_id and (i.performed_at is not null or exists(select 1 from laboratory.lab_specimens sp where sp.order_item_id=i.id and sp.status<>'rejected'))) then raise exception 'Work started on the original order. Review before replacing it.';end if;
     if exists(select 1 from clinical.medication_schedules s join clinical.clinical_order_items i on i.id=s.order_item_id where i.order_id=rid and s.starts_at<now()) then raise exception 'Replacement schedules must start in the future.';end if;
    end if;
    result:=security.execute_command_v1(p_schema,p_action,p_payload||jsonb_build_object('request_id',request_key||':base'));
    target:=(result->>'id')::uuid;
    if parent.previous_order_id is not null then
     update clinical.clinical_orders set status='cancelled',stop_reason='Replaced by signed amendment: '||parent.amendment_reason,stopped_by=actor,stopped_at=now() where id=parent.previous_order_id;
     update clinical.clinical_order_items set status='cancelled' where order_id=parent.previous_order_id and status in ('pending','in_progress');
    end if;
   elsif p_action='stop_order' then
    perform security.required_text(p_payload,'reason');
    if parent.status not in ('signed','in_progress') then raise exception 'Only an active signed order can be stopped.';end if;
    if parent.order_type='lab' and exists(select 1 from laboratory.lab_specimens sp join clinical.clinical_order_items i on i.id=sp.order_item_id where i.order_id=rid and sp.status<>'rejected') then raise exception 'A specimen exists. Coordinate with the laboratory before stopping.';end if;
    update clinical.clinical_orders set status='cancelled',stop_reason=p_payload->>'reason',stopped_by=actor,stopped_at=now() where id=rid returning id into target;
    update clinical.clinical_order_items set status='cancelled' where order_id=rid and status in ('pending','in_progress');
   end if;
  elsif p_schema='clinical' and p_action in ('record_scheduled_dose','record_medication_administration') then
   perform security.require_role(array['nurse']);
   if p_action='record_scheduled_dose' then
    select * into rec from clinical.scheduled_doses where id=rid;
    if not found then raise exception 'This dose has already been recorded or is no longer active.';end if;
    related:=rec.order_item_id;
   else
    related:=rid;
    select * into rec from clinical.scheduled_doses where order_item_id=rid and scheduled_at=(p_payload->>'scheduled_at')::timestamptz;
    if not found then raise exception 'Choose a due dose from the prescribed schedule.';end if;
   end if;
   if rec.scheduled_at>now() then raise exception 'This dose is not due yet.';end if;
   result:=security.execute_command_v1('clinical','record_medication_administration',p_payload||jsonb_build_object('id',related,'scheduled_at',rec.scheduled_at,'request_id',request_key||':base'));
   target:=(result->>'id')::uuid;
  elsif p_schema='hospital' and p_action='set_nurse_ward' then
   ward_key:=(p_payload->>'ward_id')::uuid;
   select * into parent from hospital.wards where id=ward_key for update;
   if not found or not (security.has_role(array['admin']) or (security.has_role(array['head_nurse']) and parent.head_nurse_id=actor)) then raise exception 'This ward is outside your assignment.';end if;
   related:=(p_payload->>'nurse_id')::uuid;
   if not exists(select 1 from security.profiles where id=related and status='active' and 'nurse'=any(roles) and department_id=parent.department_id) then raise exception 'Choose an active nurse in this department.';end if;
   if p_payload->>'status'='inactive' and exists(select 1 from patient.encounters e join patient.bed_allocations a on a.encounter_id=e.id join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id where e.nurse_id=related and a.end_at is null and r.ward_id=ward_key) then raise exception 'Reassign current patients before ending ward membership.';end if;
   insert into hospital.nurse_ward_memberships(nurse_id,ward_id,status,assigned_by) values(related,ward_key,security.required_text(p_payload,'status'),actor)
    on conflict(nurse_id,ward_id) do update set status=excluded.status,assigned_by=actor,updated_at=now() returning id into target;
  elsif (p_schema='patient' and p_action='assign_nurse') or (p_schema='clinical' and p_action='accept_handover') then
   if p_action='assign_nurse' then related:=rid;target:=(p_payload->>'nurse_id')::uuid;
   else select encounter_id into related from clinical.clinical_notes where id=rid;target:=actor;end if;
   if not exists(select 1 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id join hospital.nurse_ward_memberships m on m.ward_id=r.ward_id and m.nurse_id=target and m.status='active' where a.encounter_id=related and a.end_at is null) then raise exception 'Add the nurse to this ward before assigning or handing over the patient.';end if;
   result:=security.execute_command_v1(p_schema,p_action,p_payload||jsonb_build_object('request_id',request_key||':base'));target:=(result->>'id')::uuid;
  elsif p_schema='laboratory' then
   perform security.require_role(array['lab']);
   if p_action='save_result_value' then
    result:=security.execute_command_v1(p_schema,p_action,p_payload||jsonb_build_object('request_id',request_key||':base'));target:=(result->>'id')::uuid;
    update laboratory.lab_result_values set automatic_flag=flag,override_reason=null,overridden_by=null,overridden_at=null where id=target;
   else
    select v.*,r.entered_by,r.status into rec from laboratory.lab_result_values v join laboratory.lab_results r on r.id=v.result_id where v.id=rid for update of r,v;
    if not found or rec.status<>'draft' or rec.entered_by<>actor then raise exception 'Only your own draft result can receive a flag override.';end if;
    if p_payload->>'flag'<>all(array['normal','low','high','critical_low','critical_high']) or p_payload->>'flag' is null then raise exception 'Choose a valid flag.';end if;
    update laboratory.lab_result_values set flag=p_payload->>'flag',override_reason=security.required_text(p_payload,'reason'),overridden_by=actor,overridden_at=now() where id=rid returning id into target;
   end if;
  elsif p_schema='patient' and p_action='transfer_bed' then
   result:=security.execute_command_v1(p_schema,p_action,p_payload||jsonb_build_object('request_id',request_key||':base'));target:=(result->>'id')::uuid;
   select a.encounter_id,r.ward_id into related,ward_key from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id where a.id=target;
   update patient.encounters e set nurse_id=null where e.id=related and e.nurse_id is not null and not exists(select 1 from hospital.nurse_ward_memberships m where m.nurse_id=e.nurse_id and m.ward_id=ward_key and m.status='active');
  elsif p_schema='patient' and p_action='print' then
   perform security.require_role(array['receptionist','doctor','nurse']);
   if not security.can_encounter(rid) then raise exception 'This visit is outside your assignment.';end if;
   if p_payload->>'document_kind' not in ('token_slip','consultation_slip') then raise exception 'Choose a supported visit document.';end if;
   if p_payload->>'document_kind'='consultation_slip' and not security.can_clinical(rid) then raise exception 'Clinical access is required for consultation printing.';end if;
   insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at) values(actor,'print','patient.encounters',rid::text,jsonb_build_object('document_kind',p_payload->>'document_kind'),now());target:=rid;
  elsif p_schema='finance' and p_action='add_consultation_charge' then
   perform security.require_role(array['billing']);
   select * into parent from finance.invoices where id=rid and status='draft' for update;
   if not found then raise exception 'Choose a draft invoice.';end if;
   perform 1 from patient.encounters where id=parent.encounter_id and status in ('completed','discharged') for update;
   if not found then raise exception 'The consultation must be completed before billing.';end if;
   select * into rec from hospital.services where id=(p_payload->>'service_id')::uuid and type='consultation' and status='active';
   if not found then raise exception 'Choose an active consultation service.';end if;
   if exists(select 1 from finance.invoice_items i join finance.invoices v on v.id=i.invoice_id where v.encounter_id=parent.encounter_id and i.service_id=rec.id and i.order_item_id is null and i.bed_allocation_id is null and v.status<>'void') then raise exception 'This consultation service has already been billed for this visit.';end if;
   insert into finance.invoice_items(invoice_id,service_id,charge_date,description,quantity,unit_price,discount,tax) values(rid,rec.id,(now() at time zone 'Asia/Karachi')::date,rec.name,1,rec.price,0,0) returning id into target;
  end if;
  if target is null then raise exception 'The record is no longer eligible. Refresh and retry.';end if;
  result:=jsonb_build_object('id',target);
  insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at) values(actor,'command',p_schema,request_key,jsonb_build_object('fingerprint',fingerprint,'action',p_action,'result',result),now());
  return result;
 end;
$$;
revoke all on function security.execute_command(text,text,jsonb),security.execute_command_v1(text,text,jsonb),clinical.guard_schedule() from public,anon,authenticated;
grant select on clinical.scheduled_doses,hospital.nurse_roster to authenticated;
commit;