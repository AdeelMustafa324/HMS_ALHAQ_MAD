-- Read models for history and dashboard UI. No clinical content is exposed to administrators.
begin;
create view clinical.encounter_timeline with(security_invoker=true) as
 select 'visit:'||e.id as id,e.id as encounter_id,e.patient_id,e.started_at as occurred_at,'visit'::text as event_type,
 initcap(e.type)||' visit' as title,'Status: '||e.status||coalesce(' / Outcome: '||e.disposition,'') as details,e.registered_by as actor_id
 from patient.encounters e where security.can_clinical(e.id)
 union all
 select 'note:'||n.id,n.encounter_id,e.patient_id,coalesce(n.signed_at,n.created_at),'note',initcap(replace(n.note_type,'_',' '))||case when n.signed_at is null then ' (draft)' else ' (signed)' end,n.content,n.author_id
 from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id where security.can_clinical(e.id)
 union all
 select 'vital:'||v.id,v.encounter_id,e.patient_id,v.recorded_at,'observations','Observations recorded',
 concat_ws(' / ',case when v.bp_systolic is not null then 'BP '||v.bp_systolic||'/'||coalesce(v.bp_diastolic::text,'?') end,case when v.pulse is not null then 'Pulse '||v.pulse end,case when v.temperature is not null then 'Temperature '||v.temperature end,case when v.spo2 is not null then 'SpO2 '||v.spo2 end),v.recorded_by
 from clinical.vital_signs v join patient.encounters e on e.id=v.encounter_id where security.can_clinical(e.id)
 union all
 select 'order:'||o.id,o.encounter_id,e.patient_id,coalesce(o.signed_at,o.created_at),'order',initcap(replace(o.order_type,'_',' '))||' order',
 'Status: '||o.status||coalesce(' / Stopped: '||o.stop_reason,'')||case when o.previous_order_id is not null then ' / Amendment: '||o.amendment_reason else '' end,o.ordered_by
 from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id where security.can_clinical(e.id)
 union all
 select 'stop:'||o.id,o.encounter_id,e.patient_id,o.stopped_at,'order_stopped','Order stopped',o.stop_reason,o.stopped_by
 from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id where o.stopped_at is not null and security.can_clinical(e.id)
 union all
 select 'dose:'||m.id,o.encounter_id,e.patient_id,coalesce(m.administered_at,m.scheduled_at),'medication',i.medication_name||' / '||m.status,
 concat_ws(' / ',m.dose,i.route,m.reason),m.nurse_id
 from clinical.medication_administrations m join clinical.clinical_order_items i on i.id=m.order_item_id join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id where security.can_clinical(e.id)
 union all
 select 'lab:'||r.id,o.encounter_id,e.patient_id,r.released_at,'result',s.name||' / version '||r.version_number,
 'Released report'||coalesce(' / Amendment: '||r.amendment_reason,''),r.verified_by
 from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id join hospital.services s on s.id=i.service_id join patient.encounters e on e.id=o.encounter_id where r.status in ('released','amended') and security.can_clinical(e.id)
 union all
 select 'bed:'||a.id,a.encounter_id,e.patient_id,a.start_at,'bed','Bed allocation',w.name||' / Room '||rm.room_number||' / Bed '||b.bed_number||' / '||a.status,a.allocated_by
 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms rm on rm.id=b.room_id join hospital.wards w on w.id=rm.ward_id join patient.encounters e on e.id=a.encounter_id where security.can_clinical(e.id);
create function hospital.ward_summary_rows() returns table(id uuid,name text,beds bigint,occupied bigint,reserved bigint,available bigint,maintenance bigint,unassigned bigint)
 language sql stable security definer set search_path='' as $$
 select w.id,w.name,count(b.id),count(b.id) filter(where a.status='occupied'),count(b.id) filter(where a.status='reserved'),
 count(b.id) filter(where a.id is null and b.operational_status='available' and rm.status='active' and w.status='active'),count(b.id) filter(where b.operational_status='maintenance'),
 count(a.id) filter(where e.nurse_id is null)
 from hospital.wards w left join hospital.rooms rm on rm.ward_id=w.id left join hospital.beds b on b.room_id=rm.id
 left join patient.bed_allocations a on a.bed_id=b.id and a.end_at is null and a.status in ('reserved','occupied') left join patient.encounters e on e.id=a.encounter_id
 where security.has_role(array['admin']) or (security.has_role(array['head_nurse']) and w.head_nurse_id=auth.uid()) group by w.id,w.name;
$$;
revoke all on function hospital.ward_summary_rows() from public,anon;
grant execute on function hospital.ward_summary_rows() to authenticated;
create view hospital.ward_summary with(security_invoker=true) as select * from hospital.ward_summary_rows();
create function security.dashboard_extra_rows() returns table(id text,metric text,value numeric) language sql stable security definer set search_path='' as $$
 select 'unbilled','Unbilled charge lines',count(*)::numeric from finance.unbilled_charges where security.has_role(array['admin'])
 union all select 'available','Available beds',count(*)::numeric from patient.available_beds where security.has_role(array['admin']);
$$;
revoke all on function security.dashboard_extra_rows() from public,anon;
grant execute on function security.dashboard_extra_rows() to authenticated;
create or replace view security.dashboard with(security_invoker=true) as
 select * from security.dashboard_rows() where security.has_role(array['admin']) union all select * from security.dashboard_extra_rows() where security.has_role(array['admin']);
create view clinical.order_directory with(security_invoker=true) as
 select o.*,p.full_name||' / '||p.mr_number||' / '||replace(o.order_type,'_',' ')||' / '||o.status||' / '||left(o.id::text,8) as display_name
 from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id;
create view clinical.draft_order_choices with(security_invoker=true) as select * from clinical.order_directory where status='draft' and ordered_by=auth.uid();
create view clinical.schedule_board with(security_invoker=true) as
 select i.id,s.id as schedule_id,o.encounter_id,p.full_name,p.mr_number,i.medication_name,i.dose,i.route,s.starts_at,s.ends_at,s.interval_minutes,o.status
 from clinical.medication_schedules s join clinical.clinical_order_items i on i.id=s.order_item_id join clinical.clinical_orders o on o.id=i.order_id
 join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id;
grant select on clinical.order_directory,clinical.draft_order_choices,clinical.schedule_board to authenticated;
grant select on clinical.encounter_timeline,hospital.ward_summary,security.dashboard to authenticated;
commit;