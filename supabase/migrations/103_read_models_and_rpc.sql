-- Review-only draft. Security-invoker read models, scheduled critical escalation and RPC grants.
begin;
create or replace function hospital.occupancy_rows() returns table(bed_id uuid,occupancy text) language sql stable security definer set search_path='' as $$
 select b.id,coalesce((select a.status from patient.bed_allocations a where a.bed_id=b.id and a.end_at is null and a.status in ('reserved','occupied')),'available') from hospital.beds b where security.is_ready();
$$;
create or replace view patient.encounter_board with(security_invoker=true) as select e.*,p.full_name,p.mr_number,p.allergy_status,p.gender,p.date_of_birth,case when e.status in ('open','admitted') then 0 else 1 end as queue_rank,case e.priority when 'emergency' then 0 when 'urgent' then 1 else 2 end as priority_rank from patient.encounters e join patient.patients p on p.id=e.patient_id;
create or replace view patient.bed_board with(security_invoker=true) as
 select b.id,b.bed_number,b.operational_status,r.room_number,r.daily_rate,w.name as ward_name,oc.occupancy,p.full_name,e.nurse_id
 from hospital.beds b join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id join hospital.occupancy_rows() oc on oc.bed_id=b.id
 left join patient.bed_allocations a on a.bed_id=b.id and a.end_at is null and a.status in ('reserved','occupied') left join patient.encounters e on e.id=a.encounter_id left join patient.patients p on p.id=e.patient_id;
create or replace view patient.available_beds with(security_invoker=true) as select b.id,w.name||' / '||r.room_number||' / Bed '||b.bed_number as name,r.daily_rate from hospital.beds b join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id join hospital.occupancy_rows() oc on oc.bed_id=b.id where oc.occupancy='available' and b.operational_status='available' and r.status='active' and w.status='active';
create or replace view patient.allocation_board with(security_invoker=true) as select a.*,p.full_name,e.nurse_id,w.name as ward_name,r.room_number,b.bed_number from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id join patient.patients p on p.id=e.patient_id join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id;
create or replace view clinical.medication_round with(security_invoker=true) as select i.*,p.full_name,e.id as encounter_id from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id where o.order_type='medication' and o.signed_at is not null and o.status<>'cancelled' and i.status not in ('completed','cancelled') and e.status in ('open','admitted');
create or replace view clinical.nursing_tasks with(security_invoker=true) as
 select i.*,e.id as encounter_id,p.full_name,p.mr_number,o.priority
 from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
 join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
 where o.order_type='nursing_task' and o.status in ('signed','in_progress') and i.status in ('pending','in_progress') and e.status in ('open','admitted');
create or replace view common.notification_board with(security_invoker=true) as
 select n.*, (n.type in ('critical_result','critical_escalated') and n.acknowledged_at is null) as critical_pending
 from common.notifications n;
create or replace view common.notification_summary with(security_invoker=true) as
 select 'notifications'::text as id,count(*) filter(where read_at is null) as unread,
 count(*) filter(where type in ('critical_result','critical_escalated') and acknowledged_at is null) as critical
 from common.notifications;
create or replace view laboratory.pending_orders with(security_invoker=true) as select i.id,i.service_id,o.encounter_id,o.priority,o.ordered_by,o.created_at,p.full_name,p.mr_number,s.name as test_name from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id join hospital.services s on s.id=i.service_id where o.order_type='lab' and o.signed_at is not null and i.status in ('pending','in_progress') and not exists(select 1 from laboratory.lab_specimens sp where sp.order_item_id=i.id and sp.status<>'rejected');
create or replace view laboratory.verification_queue with(security_invoker=true) as select r.*,p.full_name,p.mr_number,s.name as test_name,o.encounter_id from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id join hospital.services s on s.id=i.service_id where r.status in ('draft','verified');
create or replace view laboratory.released_reports with(security_invoker=true) as select r.*,p.full_name,p.mr_number,s.name as test_name,o.encounter_id from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id join hospital.services s on s.id=i.service_id where r.status in ('released','amended');
create or replace view common.results_to_review with(security_invoker=true) as select r.* from laboratory.released_reports r where not exists(select 1 from common.diagnostic_reviews d where d.lab_result_id=r.id and d.reviewed_by=auth.uid()) and not exists(select 1 from laboratory.lab_results newer where newer.previous_result_id=r.id and newer.status in ('released','amended'));
create or replace view finance.invoice_dues with(security_invoker=true) as
 select inv.*,e.patient_id,p.full_name,p.phone,coalesce(lines.total,0) as total,coalesce(alloc.paid,0) as paid,case when inv.status='void' then 0 else coalesce(lines.total,0)-coalesce(alloc.paid,0) end as due
 from finance.invoices inv join patient.encounters e on e.id=inv.encounter_id join patient.patients p on p.id=e.patient_id
 left join lateral(select sum(round(quantity*unit_price,2)-discount+tax) as total from finance.invoice_items where invoice_id=inv.id) lines on true
 left join lateral(select sum(amount) as paid from finance.payment_allocations where invoice_id=inv.id) alloc on true;
create or replace view finance.outstanding_dues with(security_invoker=true) as select * from finance.invoice_dues where status='issued' and due>0;
create or replace view finance.unbilled_charges with(security_invoker=true) as
 select i.id,o.encounter_id,p.full_name,s.name as description,coalesce(i.quantity,1)::numeric as quantity,s.price as unit_price,(i.performed_at at time zone 'Asia/Karachi')::date as charge_date,s.id as service_id,i.id as order_item_id,null::uuid as bed_allocation_id
 from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id join hospital.services s on s.id=i.service_id
 where i.status='completed' and not exists(select 1 from finance.invoice_items line where line.order_item_id=i.id)
 union all
 select md5(a.id::text||d.day::date::text)::uuid,e.id,p.full_name,'Bed '||b.bed_number||' / Room '||r.room_number,1::numeric,a.daily_rate,d.day::date,null::uuid,null::uuid,a.id
 from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id join patient.patients p on p.id=e.patient_id join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id
 cross join lateral generate_series((a.start_at at time zone 'Asia/Karachi')::date::timestamp,(a.end_at at time zone 'Asia/Karachi')::date::timestamp,interval '1 day') d(day)
 where a.status in ('transferred','ended') and a.end_at is not null and not exists(select 1 from finance.invoice_items line where line.bed_allocation_id=a.id and line.charge_date=d.day::date);
create or replace function security.dashboard_rows() returns table(id text,metric text,value numeric) language sql stable security definer set search_path='' as $$
 select 'visits','Visits today',count(*)::numeric from patient.encounters where security.has_role(array['admin']) and (started_at at time zone 'Asia/Karachi')::date=(now() at time zone 'Asia/Karachi')::date
 union all select 'waiting','Waiting',count(*)::numeric from patient.encounters where security.has_role(array['admin']) and queue_status='waiting' and queue_date=(now() at time zone 'Asia/Karachi')::date
 union all select 'admitted','Admitted',count(*)::numeric from patient.encounters where security.has_role(array['admin']) and status='admitted'
 union all select 'occupied','Occupied beds',count(*)::numeric from patient.bed_allocations where security.has_role(array['admin']) and end_at is null and status='occupied'
 union all select 'lab','Pending laboratory items',count(*)::numeric from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where security.has_role(array['admin']) and o.order_type='lab' and o.signed_at is not null and i.status in ('pending','in_progress')
 union all select 'cash','Cash received today (PKR)',coalesce(sum(amount),0) from finance.payments where security.has_role(array['admin']) and (paid_at at time zone 'Asia/Karachi')::date=(now() at time zone 'Asia/Karachi')::date;
$$;
create or replace view security.dashboard with(security_invoker=true) as select * from security.dashboard_rows() where security.has_role(array['admin']);
create or replace function common.escalate_critical_results() returns integer language plpgsql security definer set search_path='' as $$
 declare n integer;
 begin
  perform security.command_lock();
  perform pg_advisory_xact_lock(hashtextextended('hms-critical-escalation',0));
  insert into common.notifications(user_id,encounter_id,lab_result_id,type,message,created_at)
  select distinct p.id,n.encounter_id,n.lab_result_id,'critical_escalated','Critical result remains unacknowledged after 15 minutes.',now()
  from common.notifications n join laboratory.lab_results r on r.id=n.lab_result_id cross join security.profiles p
  where n.type='critical_result' and n.acknowledged_at is null and n.created_at<=now()-interval '15 minutes' and p.status='active' and 'lab'=any(p.roles) and p.id<>r.entered_by
  and not exists(select 1 from common.notifications prior where prior.user_id=p.id and prior.lab_result_id=n.lab_result_id and prior.type='critical_escalated');
  get diagnostics n=row_count;return n;
 end;
$$;
-- One gateway per custom schema. The internal dispatcher is not callable by app users.
do $$ declare s text; begin
 foreach s in array array['security','hospital','patient','clinical','laboratory','finance','common'] loop
  execute format('create or replace function %I.hms_command(p_action text,p_payload jsonb) returns jsonb language sql security definer set search_path='''' as $body$ select security.execute_command(%L,p_action,p_payload); $body$',s,s);
  execute format('grant usage on schema %I to authenticated,service_role',s);
  execute format('revoke all on all functions in schema %I from public,anon,authenticated',s);
  execute format('grant execute on function %I.hms_command(text,jsonb) to authenticated',s);
  execute format('grant select on all tables in schema %I to authenticated',s);
 end loop;
end $$;
grant execute on function security.is_active(),security.is_ready(),security.has_role(text[]),security.can_encounter(uuid),security.can_clinical(uuid),security.can_order(uuid),security.can_item(uuid),security.directory_rows(),security.dashboard_rows(),hospital.occupancy_rows() to authenticated;
grant execute on function common.escalate_critical_results() to service_role;
-- Owner: schedule common.escalate_critical_results() every minute with pg_cron after staging validation.
-- No scheduler is installed automatically by these files.
commit;
