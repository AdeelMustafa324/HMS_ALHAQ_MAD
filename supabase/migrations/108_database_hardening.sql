-- Fresh-install hardening after 100-107. No hosted execution.
begin;
-- Lock order: acquire security.command_lock BEFORE request/row locks for every
-- supported writer (commands, staff RPCs, escalation). A coarse mutex deliberately
-- serializes writes until real PostgreSQL concurrency/performance acceptance.
create function security.command_lock() returns void language sql volatile security definer set search_path='' as $$ select pg_advisory_xact_lock(724131,1); $$;
create function security.valid_roles(r text[]) returns boolean language sql immutable set search_path='' as $$
 select r is not null and cardinality(r)>0 and array_position(r,null) is null
 and cardinality(r)=(select count(distinct v) from unnest(r) v)
 and r <@ array['admin','doctor','lab','nurse','head_nurse','receptionist','billing']::text[]
 and (cardinality(r)=1 or (cardinality(r)=2 and (r <@ array['nurse','head_nurse']::text[] or r <@ array['receptionist','billing']::text[])));
$$;
alter table security.profiles add constraint allowed_roles check(security.valid_roles(roles));
alter table hospital.departments add constraint department_status check(status in ('active','inactive'));
alter table hospital.wards add constraint ward_status check(status in ('active','inactive'));
alter table security.doctors add constraint doctor_availability check(availability_status in ('available','unavailable'));
alter table patient.patients add constraint blood_group_values check(blood_group is null or blood_group in ('A+','A-','B+','B-','AB+','AB-','O+','O-','unknown'));
alter table patient.patient_allergies add column encounter_id uuid constraint patient_allergies_encounter_id_fkey references patient.encounters(id) on delete restrict;
alter table patient.patient_allergies add column recorded_at timestamptz not null default now();
alter table patient.patient_allergies add constraint allergy_states check(status in ('active','inactive','entered_in_error'));
alter table patient.encounters add column admission_reason text;
alter table patient.encounters add column expected_ward_type text;
alter table patient.encounters add column admission_urgency text check(admission_urgency in ('routine','urgent','emergency'));
alter table patient.encounters add constraint encounter_dates check(ended_at is null or ended_at>=started_at);
alter table patient.encounters add constraint encounter_priority check(priority is null or priority in ('routine','urgent','emergency'));
alter table patient.encounters add constraint admission_details check(type<>'ipd' or (approved_by is not null and approved_at is not null and nullif(trim(admission_reason),'') is not null and nullif(trim(expected_ward_type),'') is not null and admission_urgency is not null));
alter table patient.encounters add constraint queue_coherence check(queue_status is null or (queue_date is not null and queued_at is not null and (doctor_id is null or token_number>0)));
alter table patient.bed_allocations add column occupied_at timestamptz;
alter table patient.bed_allocations add constraint occupancy_dates check((occupied_at is null or (occupied_at>=start_at and (end_at is null or occupied_at<=end_at))) and (status<>'occupied' or occupied_at is not null));
create function security.valid_diagnoses(v jsonb) returns boolean language plpgsql immutable set search_path='' as $$
 declare x jsonb;begin if v is null then return true;end if;if jsonb_typeof(v)<>'array' then return false;end if;
 for x in select * from jsonb_array_elements(v) loop if jsonb_typeof(x)<>'object' or jsonb_typeof(x->'text') is distinct from 'string' or nullif(trim(x->>'text'),'') is null or coalesce(x->>'kind','') not in ('primary','secondary') then return false;end if;end loop;return true;end;$$;
alter table clinical.clinical_notes add constraint diagnosis_shape check(security.valid_diagnoses(diagnosis_data));
alter table clinical.clinical_notes add constraint note_kind check(note_type in ('consultation','progress','nursing','handover','consult_request','discharge_summary'));
alter table clinical.vital_signs add column weight_kg numeric;
alter table clinical.vital_signs add column entered_in_error_at timestamptz;
alter table clinical.vital_signs add column entered_in_error_by uuid constraint vital_signs_entered_in_error_by_fkey references security.profiles(id) on delete restrict;
alter table clinical.vital_signs add column correction_reason text;
alter table patient.patient_allergies add column entered_in_error_at timestamptz;
alter table patient.patient_allergies add column entered_in_error_by uuid constraint patient_allergies_entered_in_error_by_fkey references security.profiles(id) on delete restrict;
alter table patient.patient_allergies add column correction_reason text;
alter table clinical.medication_administrations add column recorded_at timestamptz not null default now();
alter table clinical.medication_administrations add column entered_in_error_at timestamptz;
alter table clinical.medication_administrations add column entered_in_error_by uuid constraint medication_administrations_entered_in_error_by_fkey references security.profiles(id) on delete restrict;
alter table clinical.medication_administrations add column correction_reason text;
alter table clinical.medication_administrations add constraint one_dose_outcome unique(order_item_id,scheduled_at);
alter table clinical.medication_administrations add constraint administration_details check((status='given' and nullif(trim(dose),'') is not null and administered_at is not null) or (status<>'given' and nullif(trim(reason),'') is not null and administered_at is null));
alter table laboratory.lab_specimens add constraint rejection_details check(status<>'rejected' or nullif(trim(rejection_reason),'') is not null);
create unique index one_live_specimen on laboratory.lab_specimens(order_item_id) where status<>'rejected';
alter table laboratory.lab_results add column test_definition jsonb not null default '{}';
alter table laboratory.lab_results add column definition_change_reason text;
alter table laboratory.lab_results add column released_by uuid constraint lab_results_released_by_fkey references security.profiles(id) on delete restrict;
alter table laboratory.lab_results add constraint result_dates check((released_at is null or (verified_at is not null and released_at>=verified_at)) and (previous_result_id is null or nullif(trim(amendment_reason),'') is not null));
create unique index one_result_successor on laboratory.lab_results(previous_result_id) where previous_result_id is not null;
alter table laboratory.lab_result_values add constraint result_flag_values check(flag is null or flag in ('normal','low','high','critical_low','critical_high'));
create function security.positive_finite(v numeric) returns boolean language sql immutable set search_path='' as $$select v is null or (v>0 and v::text not in ('NaN','Infinity','-Infinity'));$$;
alter table clinical.vital_signs add constraint observation_values check(
 security.positive_finite(bp_systolic) and security.positive_finite(bp_diastolic) and security.positive_finite(temperature) and security.positive_finite(pulse) and security.positive_finite(spo2) and security.positive_finite(respiratory_rate) and security.positive_finite(weight_kg)
 and (pain_score is null or pain_score>=0) and (triage_priority is null or triage_priority in ('red','orange','yellow','green'))
 and num_nonnulls(bp_systolic,bp_diastolic,temperature,pulse,spo2,respiratory_rate,pain_score,consciousness,triage_priority,weight_kg)>0);
comment on table clinical.vital_signs is 'Fixed units: temperature degrees C; BP mmHg; pulse bpm; SpO2 percent; respiration breaths/min; weight kg. No clinical normal ranges inferred.';
alter table clinical.clinical_order_items add constraint order_quantity check(security.positive_finite(quantity));
do $$declare t text;begin foreach t in array array['patient.patient_allergies','clinical.vital_signs','clinical.medication_administrations'] loop
 execute format('alter table %s add constraint correction_provenance check ((entered_in_error_at is null and entered_in_error_by is null and correction_reason is null) or (entered_in_error_at is not null and entered_in_error_by is not null and nullif(trim(correction_reason),'''') is not null))',t);
end loop;end;$$;
create table clinical.encounter_history(
 id uuid primary key default gen_random_uuid(),encounter_id uuid not null constraint encounter_history_encounter_id_fkey references patient.encounters(id) on delete restrict,
 actor_id uuid not null constraint encounter_history_actor_id_fkey references security.profiles(id) on delete restrict,action text not null,reason text not null check(length(trim(reason))>0),
 before_ids jsonb not null default '{}',after_ids jsonb not null default '{}',created_at timestamptz not null default now());
alter table clinical.encounter_history enable row level security;
create policy history_clinician_read on clinical.encounter_history for select to authenticated using(security.can_clinical(encounter_id));
grant select on clinical.encounter_history to authenticated;
grant all on clinical.encounter_history to service_role;
create trigger history_redacted_audit after insert on clinical.encounter_history for each row execute function security.audit_change();
create function clinical.history_immutable() returns trigger language plpgsql set search_path='' as $$begin raise exception 'Clinical history is append only.';end;$$;
create trigger history_lock before update or delete on clinical.encounter_history for each row execute function clinical.history_immutable();
create table patient.mr_counters(year integer primary key,sequence integer not null check(sequence between 1 and 999999));
alter table patient.mr_counters enable row level security;
create function patient.next_mr_sequence(y integer) returns integer language plpgsql security definer set search_path='' as $$
 declare n integer;begin perform security.command_lock();
 insert into patient.mr_counters(year,sequence) values(y,1) on conflict(year) do update set sequence=patient.mr_counters.sequence+1 returning sequence into n;
 return n;end;$$;
-- The single authoritative triage mapping, approved by the owner.
create function clinical.triage_priority(v text) returns text language sql immutable set search_path='' as $$
 select case v when 'red' then 'emergency' when 'orange' then 'emergency' when 'yellow' then 'urgent' when 'green' then 'routine' end;$$;
create function security.staff_blockers(p_id uuid) returns text language sql stable security definer set search_path='' as $$
 select concat_ws('; ',
 (select case when count(*)>0 then count(*)||' active patient assignments' end from patient.encounters where status in ('open','admitted') and p_id in (doctor_id,nurse_id)),
 (select case when count(*)>0 then count(*)||' pending tasks/orders' end from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.status in ('pending','in_progress') and o.status in ('signed','in_progress') and (i.assigned_to=p_id or o.reviewer_id=p_id or o.ordered_by=p_id)),
 (select case when count(*)>0 then count(*)||' critical alerts' end from common.notifications where user_id=p_id and type in ('critical_result','critical_escalated') and acknowledged_at is null),
 (select case when count(*)>0 then count(*)||' active ward leadership assignments' end from hospital.wards where head_nurse_id=p_id and status='active'),
 (select case when count(*)>0 then count(*)||' pending handovers/consult grants' end from clinical.clinical_notes where recipient_id=p_id and signed_at is not null and accepted_at is null and note_type in ('handover','consult_request') and exists(select 1 from patient.encounters e where e.id=encounter_id and e.status in ('open','admitted'))),
 (select case when count(*)>0 then count(*)||' scheduled appointments' end from patient.appointments where doctor_id=p_id and status in ('scheduled','checked_in')));
$$;
create function security.guard_staff() returns trigger language plpgsql security definer set search_path='' as $$
 declare blockers text;begin
 if TG_OP='DELETE' or new.status='inactive' or new.roles is distinct from old.roles or new.department_id is distinct from old.department_id then
 blockers:=security.staff_blockers(old.id);if blockers<>'' then raise exception 'Reassign first: %',blockers;end if;end if;
 return coalesce(new,old);end;$$;
create trigger staff_assignment_guard before update or delete on security.profiles for each row execute function security.guard_staff();
create function security.set_staff_status(p_id uuid,p_status text) returns void language plpgsql security definer set search_path='' as $$
 begin perform security.command_lock();if p_status not in ('active','inactive') then raise exception 'Invalid staff status.';end if;
 update security.profiles set status=p_status where id=p_id;if not found then raise exception 'Staff account not found.';end if;end;$$;
create or replace function security.remove_unused_staff(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
 declare blockers text;begin perform security.command_lock();blockers:=security.staff_blockers(p_id);
 if blockers<>'' then raise exception 'Reassign first: %',blockers;end if;
 begin delete from security.doctors where id=p_id;delete from security.profiles where id=p_id;
 exception when foreign_key_violation or restrict_violation then raise exception 'This staff member has history. Deactivate instead; history must be retained.';end;end;$$;


-- Consistency beyond simple foreign keys. These also protect service/import writes.
create function security.check_links() returns trigger language plpgsql security definer set search_path='' as $$
 declare e patient.encounters; p patient.encounters; o clinical.clinical_orders; r laboratory.lab_results; s laboratory.lab_specimens; v text;
 begin
 if TG_TABLE_NAME='encounters' then
  if not exists(select 1 from hospital.departments where id=new.department_id and status='active') then raise exception 'Choose an active department.';end if;
  if new.appointment_id is not null and not exists(select 1 from patient.appointments where id=new.appointment_id and patient_id=new.patient_id) then raise exception 'Appointment must belong to this patient.';end if;
  if new.parent_encounter_id is not null then select * into p from patient.encounters where id=new.parent_encounter_id;
   if p.id is null or p.patient_id<>new.patient_id or p.id=new.id or p.type='ipd' or new.type<>'ipd' then raise exception 'Admission parent must be a same-patient OPD/emergency visit.';end if;end if;
  if TG_OP='UPDATE' and (new.patient_id,new.appointment_id,new.parent_encounter_id,new.department_id,new.type) is distinct from (old.patient_id,old.appointment_id,old.parent_encounter_id,old.department_id,old.type) then
   -- Queue redirection may change department only before consultation and with no clinical work.
   if new.patient_id<>old.patient_id or new.appointment_id is distinct from old.appointment_id or new.parent_encounter_id is distinct from old.parent_encounter_id or new.type<>old.type or old.type='ipd' or exists(select 1 from clinical.clinical_notes where encounter_id=old.id) or exists(select 1 from clinical.vital_signs where encounter_id=old.id) then raise exception 'Encounter identity cannot change after care; discharge and create a new admission for a department change.';end if;
  end if;
 elsif TG_TABLE_NAME='bed_allocations' then
  select * into e from patient.encounters where id=new.encounter_id;
  if e.id is null or e.type<>'ipd' then raise exception 'Bed allocation requires an inpatient encounter.';end if;
  if not exists(select 1 from hospital.beds b join hospital.rooms rm on rm.id=b.room_id join hospital.wards w on w.id=rm.ward_id where b.id=new.bed_id and w.department_id=e.department_id) then raise exception 'Cross-department transfers are not allowed. Discharge and create a new admission.';end if;
  if new.end_at is not null and exists(select 1 from patient.bed_allocations a where a.id<>new.id and a.bed_id=new.bed_id and a.status<>'cancelled' and new.status<>'cancelled' and a.start_at<new.end_at and coalesce(a.end_at,'infinity')>new.start_at) then raise exception 'Bed allocation time ranges overlap.';end if;
 elsif TG_TABLE_NAME='clinical_notes' then
  if new.previous_note_id is not null and not exists(select 1 from clinical.clinical_notes n where n.id=new.previous_note_id and n.id<>new.id and n.encounter_id=new.encounter_id and n.signed_at is not null) then raise exception 'Note amendment must reference a signed note from the same encounter.';end if;
 elsif TG_TABLE_NAME='clinical_orders' then
  if new.previous_order_id is not null and not exists(select 1 from clinical.clinical_orders x where x.id=new.previous_order_id and x.id<>new.id and x.encounter_id=new.encounter_id and x.order_type=new.order_type and x.signed_at is not null) then raise exception 'Order amendment must reference a signed same-encounter order.';end if;
 elsif TG_TABLE_NAME='clinical_order_items' then
  select * into o from clinical.clinical_orders where id=new.order_id;
  if o.order_type='medication' and (nullif(trim(new.medication_name),'') is null or nullif(trim(new.dose),'') is null or nullif(trim(new.route),'') is null or nullif(trim(new.frequency),'') is null) then raise exception 'Medication name, dose, route and frequency are required.';end if;
  if o.order_type='lab' and not exists(select 1 from hospital.services where id=new.service_id and type='lab' and status='active') then raise exception 'Choose an active laboratory service.';end if;
 elsif TG_TABLE_NAME='lab_specimens' then
  if not exists(select 1 from clinical.clinical_order_items i join clinical.clinical_orders x on x.id=i.order_id where i.id=new.order_item_id and x.order_type='lab' and x.signed_at is not null) then raise exception 'Specimen requires a signed laboratory order.';end if;
 elsif TG_TABLE_NAME='lab_results' then
  select * into s from laboratory.lab_specimens where id=new.specimen_id;
  if s.id is null or s.order_item_id<>new.order_item_id or s.status<>'received' then raise exception 'Receive a specimen belonging to the same order item.';end if;
  if new.previous_result_id is not null then
   select * into r from laboratory.lab_results where id=new.previous_result_id;
   if r.id is null or r.id=new.id or r.order_item_id<>new.order_item_id or r.specimen_id<>new.specimen_id or r.version_number+1<>new.version_number or r.status not in ('released','amended') then raise exception 'Invalid result amendment ancestry.';end if;
  elsif new.version_number<>1 then raise exception 'The first report must be version one.';end if;
  if TG_OP='INSERT' then
   if new.previous_result_id is not null then new.test_definition:=r.test_definition;
   else select h.test_config into new.test_definition from clinical.clinical_order_items i join hospital.services h on h.id=i.service_id where i.id=new.order_item_id;end if;
   if coalesce((new.test_definition->>'approved')::boolean,false)=false or coalesce(jsonb_array_length(new.test_definition->'components'),0)=0 then raise exception 'An approved test definition is required.';end if;
  elsif new.test_definition is distinct from old.test_definition and (old.status<>'draft' or new.previous_result_id is null or nullif(trim(new.definition_change_reason),'') is null or exists(select 1 from laboratory.lab_result_values where result_id=new.id)) then raise exception 'Change definition only on an empty draft amendment with a reason.';end if;
  if new.status in ('released','amended') and new.released_by is null then new.released_by:=auth.uid();end if;
 elsif TG_TABLE_NAME='patient_allergies' then
  if new.encounter_id is not null and not exists(select 1 from patient.encounters where id=new.encounter_id and patient_id=new.patient_id) then raise exception 'Allergy encounter must belong to this patient.';end if;
 elsif TG_TABLE_NAME='rooms' then
  if TG_OP='UPDATE' and new.ward_id<>old.ward_id and exists(select 1 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id where b.room_id=old.id) then raise exception 'A room with allocation history cannot move to another ward.';end if;
 elsif TG_TABLE_NAME='wards' then
  if TG_OP='UPDATE' and new.department_id<>old.department_id and (exists(select 1 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms rm on rm.id=b.room_id where rm.ward_id=old.id) or exists(select 1 from hospital.nurse_ward_memberships where ward_id=old.id)) then raise exception 'A ward with allocations or memberships cannot move department.';end if;
 elsif TG_TABLE_NAME='beds' then
  if TG_OP='UPDATE' and new.room_id<>old.room_id and exists(select 1 from patient.bed_allocations where bed_id=old.id) then raise exception 'A bed with allocation history cannot move room.';end if;
 end if;return new;end;$$;
do $$declare t text;begin foreach t in array array['patient.encounters','patient.bed_allocations','clinical.clinical_notes','clinical.clinical_orders','clinical.clinical_order_items','laboratory.lab_specimens','laboratory.lab_results','patient.patient_allergies','hospital.rooms','hospital.wards','hospital.beds'] loop
 execute format('create trigger hms_links before insert or update on %s for each row execute function security.check_links()',t);end loop;end;$$;

create function clinical.sync_order() returns trigger language plpgsql security definer set search_path='' as $$
 declare k uuid;st text;begin k:=coalesce(new.order_id,old.order_id);
 select status into st from clinical.clinical_orders where id=k;
 if st in ('signed','in_progress','completed') then update clinical.clinical_orders set status=case
 when not exists(select 1 from clinical.clinical_order_items where order_id=k and status in ('pending','in_progress')) then 'completed'
 when exists(select 1 from clinical.clinical_order_items where order_id=k and status in ('in_progress','completed')) then 'in_progress' else 'signed' end where id=k;end if;
 return coalesce(new,old);end;$$;
create trigger order_header_sync after update of status on clinical.clinical_order_items for each row execute function clinical.sync_order();
create function clinical.sync_medication_item() returns trigger language plpgsql security definer set search_path='' as $$
 declare done boolean;begin
 select not exists(select 1 from clinical.medication_schedules s cross join lateral generate_series(s.starts_at,s.ends_at,s.interval_minutes*interval '1 minute') due(at)
 where s.order_item_id=new.order_item_id and not exists(select 1 from clinical.medication_administrations m where m.order_item_id=s.order_item_id and m.scheduled_at=due.at and m.entered_in_error_at is null)) into done;
 update clinical.clinical_order_items set status=case when done then 'completed' else 'in_progress' end where id=new.order_item_id and status<>'cancelled';
 return new;end;$$;
create trigger medication_item_sync after insert or update of entered_in_error_at on clinical.medication_administrations for each row execute function clinical.sync_medication_item();
create function clinical.guard_correction() returns trigger language plpgsql security definer set search_path='' as $$
 begin
 if TG_OP='DELETE' then raise exception 'Observations and outcomes cannot be deleted; mark entered in error.';end if;
 if old.entered_in_error_at is not null or (to_jsonb(new)-array['entered_in_error_at','entered_in_error_by','correction_reason','status'])<>(to_jsonb(old)-array['entered_in_error_at','entered_in_error_by','correction_reason','status']) or new.entered_in_error_at is null then raise exception 'Original clinical record is immutable; use an entered-in-error correction.';end if;
 if TG_TABLE_NAME='medication_administrations' and to_jsonb(new)->>'status' is distinct from to_jsonb(old)->>'status' then raise exception 'Original outcome status is immutable.';end if;
 return new;end;$$;
do $$declare t text;begin foreach t in array array['patient.patient_allergies','clinical.vital_signs','clinical.medication_administrations'] loop execute format('create trigger original_record_guard before update or delete on %s for each row execute function clinical.guard_correction()',t);end loop;end;$$;

-- Indexes cover FK lookups (including actors) plus hot filters.
do $$declare r record;begin
 for r in select c.conrelid::regclass as rel,a.attname from pg_constraint c cross join lateral unnest(c.conkey) k(attnum) join pg_attribute a on a.attrelid=c.conrelid and a.attnum=k.attnum where c.contype='f' and c.connamespace in(select oid from pg_namespace where nspname=any(array['security','hospital','patient','clinical','laboratory','finance','common'])) loop
 execute format('create index if not exists %I on %s(%I)','fk_'||replace(r.rel::text,'.','_')||'_'||r.attname,r.rel,r.attname);end loop;end;$$;
create index encounter_queue_filter on patient.encounters(queue_date,doctor_id,queue_status);
create index encounter_patient_history on patient.encounters(patient_id,started_at desc);
create index notification_pending on common.notifications(user_id,type,created_at) where acknowledged_at is null;
create index appointment_doctor_time on patient.appointments(doctor_id,scheduled_at,end_at) where status in ('scheduled','checked_in');
create index order_status_filter on clinical.clinical_orders(encounter_id,status);
create index history_encounter_time on clinical.encounter_history(encounter_id,created_at desc);


-- Billing projection contains charge identity only, never medication instructions or result values.
drop index finance.charged_order_unique;
drop index finance.charged_bed_day_unique;
alter table finance.invoice_items add column claim_key text;
alter table finance.invoice_items add column active_claim boolean not null default true;
create unique index one_active_source_claim on finance.invoice_items(claim_key) where active_claim;
alter table finance.invoice_items add constraint source_exclusivity check(not(order_item_id is not null and bed_allocation_id is not null) and (bed_allocation_id is null or service_id is null));
create function finance.charge_rows_internal() returns table(id uuid,encounter_id uuid,full_name text,description text,quantity numeric,unit_price numeric,charge_date date,service_id uuid,order_item_id uuid,bed_allocation_id uuid)
language sql stable security definer set search_path='' as $$
 select i.id,o.encounter_id,p.full_name,h.name,coalesce(i.quantity,1),h.price,(i.performed_at at time zone 'Asia/Karachi')::date,h.id,i.id,null::uuid
 from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id join hospital.services h on h.id=i.service_id
 where o.order_type<>'medication' and i.status='completed' and i.performed_at is not null
 and not exists(select 1 from finance.invoice_items x where x.order_item_id=i.id and x.active_claim)
 union all
 select md5('bed:'||q.patient_id::text||':'||q.day::text)::uuid,q.encounter_id,q.full_name,'Bed day (Karachi)',1::numeric,q.daily_rate,q.day,null::uuid,null::uuid,q.allocation_id
 from (
 select distinct on (e.patient_id,days.at::date) e.patient_id,e.id as encounter_id,p.full_name,a.daily_rate,days.at::date as day,a.id as allocation_id
 from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id join patient.patients p on p.id=e.patient_id
 cross join lateral generate_series((a.occupied_at at time zone 'Asia/Karachi')::date::timestamp,
 (least(coalesce(a.end_at,now()),coalesce(e.ended_at,now()),now()) at time zone 'Asia/Karachi')::date::timestamp,interval '1 day') days(at)
 where a.occupied_at is not null and a.status<>'cancelled'
 -- Finalize at local midnight so later transfers/readmissions cannot change today's maximum rate.
 and days.at::date<(now() at time zone 'Asia/Karachi')::date
 order by e.patient_id,days.at::date,a.daily_rate desc,a.occupied_at,a.id
 ) q where not exists(select 1 from finance.invoice_items x where x.claim_key='bed:'||q.patient_id::text||':'||q.day::text and x.active_claim);
$$;
create function finance.billing_charge_rows() returns table(id uuid,encounter_id uuid,full_name text,description text,quantity numeric,unit_price numeric,charge_date date,service_id uuid,order_item_id uuid,bed_allocation_id uuid)
language sql stable security definer set search_path='' as $$
 select * from finance.charge_rows_internal() where security.has_role(array['billing','receptionist']);$$;
create or replace view finance.unbilled_charges with(security_invoker=true) as select id,encounter_id,full_name,description,quantity,unit_price::numeric(14,2) as unit_price,charge_date,service_id,order_item_id,bed_allocation_id from finance.billing_charge_rows();
create or replace function security.dashboard_extra_rows() returns table(id text,metric text,value numeric) language sql stable security definer set search_path='' as $$
 select 'unbilled','Unbilled charge lines',count(*)::numeric from finance.charge_rows_internal() where security.has_role(array['admin'])
 union all select 'available','Available beds',count(*)::numeric from patient.available_beds where security.has_role(array['admin']);$$;
create function finance.guard_charge() returns trigger language plpgsql security definer set search_path='' as $$
 declare inv finance.invoices; e patient.encounters;related uuid;begin
 select * into inv from finance.invoices where id=new.invoice_id;select * into e from patient.encounters where id=inv.encounter_id;
 if inv.id is null then raise exception 'Invoice does not exist.';end if;
 if TG_OP='INSERT' and inv.status<>'draft' then raise exception 'Charges can only be added to a draft invoice.';end if;
 new.active_claim:=inv.status<>'void';
 if new.order_item_id is not null then
 select o.encounter_id into related from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=new.order_item_id and i.status='completed' and o.order_type<>'medication' and i.service_id=new.service_id;
 if related is distinct from inv.encounter_id then raise exception 'Charge must be a completed service from this encounter.';end if;
 new.claim_key:='order:'||new.order_item_id;
 elsif new.bed_allocation_id is not null then
 select a.encounter_id into related from patient.bed_allocations a where a.id=new.bed_allocation_id and a.occupied_at is not null and new.charge_date>=(a.occupied_at at time zone 'Asia/Karachi')::date and new.charge_date<=(least(coalesce(a.end_at,now()),coalesce(e.ended_at,now())) at time zone 'Asia/Karachi')::date;
 if related is distinct from inv.encounter_id then raise exception 'Bed charge must match an occupied allocation and charge day.';end if;
 new.claim_key:='bed:'||e.patient_id::text||':'||new.charge_date::text;
 elsif new.service_id is not null then
 if not exists(select 1 from hospital.services where id=new.service_id and type='consultation') then raise exception 'A service charge without an order must be a consultation.';end if;
 new.claim_key:='consultation:'||inv.encounter_id::text||':'||new.service_id::text;
 else raise exception 'A charge requires an order, bed day or consultation source.';end if;
 return new;end;$$;
create trigger a_charge_identity before insert or update on finance.invoice_items for each row execute function finance.guard_charge();
create function finance.release_claims() returns trigger language plpgsql security definer set search_path='' as $$begin if new.status='void' and old.status<>'void' then update finance.invoice_items set active_claim=false where invoice_id=new.id;end if;return new;end;$$;
create trigger invoice_void_claims after update of status on finance.invoices for each row execute function finance.release_claims();
create function finance.guard_allocation() returns trigger language plpgsql security definer set search_path='' as $$
 declare pay finance.payments; inv finance.invoices;owner_id uuid;used numeric;total numeric;begin
 select * into pay from finance.payments where id=new.payment_id;select * into inv from finance.invoices where id=new.invoice_id;select patient_id into owner_id from patient.encounters where id=inv.encounter_id;
 if pay.id is null or inv.id is null or pay.patient_id is distinct from owner_id or inv.status<>'issued' then raise exception 'Allocation requires an issued invoice and receipt for the same patient.';end if;
 select coalesce(sum(amount),0) into used from finance.payment_allocations where payment_id=new.payment_id and invoice_id<>new.invoice_id;
 if used+new.amount>pay.amount then raise exception 'Allocation exceeds receipt.';end if;
 select coalesce(sum(round(quantity*unit_price,2)-discount+tax),0) into total from finance.invoice_items where invoice_id=new.invoice_id;
 select coalesce(sum(amount),0) into used from finance.payment_allocations where invoice_id=new.invoice_id and payment_id<>new.payment_id;
 if used+new.amount>total then raise exception 'Allocation exceeds invoice balance.';end if;return new;end;$$;
create trigger allocation_integrity before insert or update on finance.payment_allocations for each row execute function finance.guard_allocation();

create function common.can_upload_document_path(p_path text) returns boolean language plpgsql stable security definer set search_path='' as $$
 declare e uuid;i uuid;begin
 if p_path like '%..%' or p_path like '%//%' then return false;end if;
 begin e:=split_part(p_path,'/',1)::uuid;exception when invalid_text_representation then return false;end;
 if security.can_clinical(e) then return true;end if;
 if not security.has_role(array['lab']) or split_part(p_path,'/',2)<>'lab' or array_length(string_to_array(p_path,'/'),1)<>4 then return false;end if;
 begin i:=split_part(p_path,'/',3)::uuid;exception when invalid_text_representation then return false;end;
 return exists(select 1 from clinical.clinical_order_items x join clinical.clinical_orders o on o.id=x.order_id where x.id=i and o.encounter_id=e and o.order_type='lab' and o.signed_at is not null and o.status in ('signed','in_progress','completed'));end;$$;
create or replace function common.can_access_document_path(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from common.patient_documents d where d.file_path=p_path and
 (security.can_clinical(d.encounter_id) or (security.has_role(array['lab']) and d.document_type='lab_report' and d.order_item_id is not null and common.can_upload_document_path(p_path))));$$;
drop policy hms_document_upload on storage.objects;
drop policy hms_document_read on storage.objects;
create policy hms_document_upload on storage.objects for insert to authenticated with check(bucket_id='patient-documents' and common.can_upload_document_path(name));
create policy hms_document_read on storage.objects for select to authenticated using(bucket_id='patient-documents' and common.can_access_document_path(name));
drop policy hms_documents_read on common.patient_documents;
create policy hms_documents_read on common.patient_documents for select to authenticated using(common.can_access_document_path(file_path));
alter table common.patient_documents add constraint unique_document_path unique(file_path);
alter table common.patient_documents add constraint document_kind check(document_type in ('lab_report','consent','referral','discharge_summary','other'));
create function common.guard_document() returns trigger language plpgsql security definer set search_path='' as $$
 declare e uuid;item uuid;begin
 if split_part(new.file_path,'/',1)<>new.encounter_id::text or not exists(select 1 from storage.objects where bucket_id='patient-documents' and name=new.file_path) then raise exception 'Upload the file in this encounter before attaching metadata.';end if;
 if new.document_type='lab_report' and new.order_item_id is null then raise exception 'Lab reports require an order item.';end if;
 if new.order_item_id is not null then
 select o.encounter_id into e from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=new.order_item_id and (new.document_type<>'lab_report' or o.order_type='lab');
 if e is distinct from new.encounter_id then raise exception 'Document order must belong to the same encounter.';end if;
 if new.document_type='lab_report' and (split_part(new.file_path,'/',2)<>'lab' or split_part(new.file_path,'/',3)<>new.order_item_id::text) then raise exception 'Use encounter/lab/order-item/file for laboratory reports.';end if;end if;
 if new.lab_result_id is not null then select order_item_id into item from laboratory.lab_results where id=new.lab_result_id;
 if item is distinct from new.order_item_id then raise exception 'Document result must belong to the linked order item.';end if;end if;
 return new;end;$$;
create trigger document_integrity before insert or update on common.patient_documents for each row execute function common.guard_document();

create function common.notify_result(p_result uuid) returns void language plpgsql security definer set search_path='' as $$
 declare e patient.encounters;requester uuid;k text;begin
 select x.* into e from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id join patient.encounters x on x.id=o.encounter_id where r.id=p_result;
 select o.ordered_by into requester from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id where r.id=p_result;
 k:=case when exists(select 1 from laboratory.lab_result_values where result_id=p_result and flag in ('critical_low','critical_high')) then 'critical_result' else 'result_released' end;
 insert into common.notifications(user_id,encounter_id,lab_result_id,type,message,created_at)
 select p.id,e.id,p_result,k,case when k='critical_result' then 'Critical laboratory result requires acknowledgment.' else 'A laboratory report is ready for review.' end,now()
 from security.profiles p where p.status='active' and 'doctor'=any(p.roles) and
 (p.id=requester or (not exists(select 1 from security.profiles where id=requester and status='active' and 'doctor'=any(roles)) and p.department_id=e.department_id));
 if k='critical_result' and not found then raise exception 'No active doctor can receive this critical report. Assign an active department doctor before release.';end if;end;$$;
create function common.resolve_critical() returns trigger language plpgsql security definer set search_path='' as $$begin
 if old.acknowledged_at is null and new.acknowledged_at is not null and new.type='critical_result' and security.has_role(array['doctor']) then
 update common.notifications set acknowledged_at=new.acknowledged_at where lab_result_id=new.lab_result_id and type in ('critical_escalated','critical_result') and acknowledged_at is null;
 end if;return new;end;$$;
create trigger critical_resolution after update of acknowledged_at on common.notifications for each row execute function common.resolve_critical();


-- Keep both public RPC signatures unchanged. The final dispatcher owns the
-- global lock, idempotency, input existence validation and additional actions.
alter function security.execute_command(text,text,jsonb) rename to execute_command_v2;
create function security.execute_command(p_schema text,p_action text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
 declare actor uuid:=auth.uid();rid uuid:=nullif(p_payload->>'id','')::uuid;req text;fp text;prior jsonb;
 target uuid;related uuid;result jsonb;body jsonb:=p_payload;old_ids jsonb:='{}';new_ids jsonb:='{}';reason text;
 rec record;e patient.encounters;v text;tbl text;k text;ok boolean;creator uuid;tab text;
 begin
 perform security.command_lock();
 if not security.is_ready() then raise exception 'An active staff session and completed password change are required.' using errcode='42501';end if;
 req:=security.required_text(p_payload,'request_id');fp:=md5(p_schema||p_action||p_payload::text);
 select changes into prior from security.audit_logs where user_id=actor and action='command' and record_key=req;
 if found then if prior->>'fingerprint'<>fp then raise exception 'This retry differs from the saved request.';end if;return prior->'result';end if;
 reason:=nullif(trim(p_payload->>'reason'),'');
 -- Explicit payload reference checks supplement permanent foreign keys.
 for k,tbl in select * from (values('patient_id','patient.patients'),('encounter_id','patient.encounters'),('doctor_id','security.doctors'),('nurse_id','security.profiles'),('head_nurse_id','security.profiles'),('department_id','hospital.departments'),('ward_id','hospital.wards'),('room_id','hospital.rooms'),('bed_id','hospital.beds'),('service_id','hospital.services'),('invoice_id','finance.invoices'),('order_id','clinical.clinical_orders'),('order_item_id','clinical.clinical_order_items'),('specimen_id','laboratory.lab_specimens'),('result_id','laboratory.lab_results'),('lab_result_id','laboratory.lab_results'),('recipient_id','security.profiles'),('followup_owner_id','security.profiles')) f(k,t) loop
  if nullif(p_payload->>k,'') is not null then execute format('select exists(select 1 from %s where id=$1)',tbl) into ok using (p_payload->>k)::uuid;if not ok then raise exception '% does not exist. Refresh and select an existing record.',replace(k,'_',' ');end if;end if;
 end loop;
 if p_schema='clinical' and p_action='record_vitals' then
  related:=(p_payload->>'encounter_id')::uuid;select * into e from patient.encounters where id=related for update;
  if security.has_role(array['nurse']) and e.nurse_id is null and e.type in ('opd','emergency') and e.status='open' and e.department_id=(select department_id from security.profiles where id=actor) then
   update patient.encounters set nurse_id=actor where id=related;
  end if;
 elsif p_schema='patient' and p_action in ('transfer_bed','assign_nurse','reassign') then
  if p_action='transfer_bed' then select a.encounter_id,to_jsonb(a)||jsonb_build_object('nurse_id',x.nurse_id) into related,old_ids from patient.bed_allocations a join patient.encounters x on x.id=a.encounter_id where a.id=rid;else related:=rid;select jsonb_build_object('doctor_id',doctor_id,'nurse_id',nurse_id,'department_id',department_id) into old_ids from patient.encounters where id=rid;end if;
  reason:=security.required_text(p_payload,'reason');
 elsif p_schema='clinical' and p_action='amend_note' then
  select encounter_id,jsonb_build_object('previous_note_id',id) into related,old_ids from clinical.clinical_notes where id=rid;reason:=security.required_text(p_payload,'reason');
 end if;
 if p_schema='clinical' and p_action in ('correct_allergy','correct_vitals','correct_medication_outcome') then
  reason:=security.required_text(p_payload,'reason');
  if p_action='correct_allergy' then
   tab:='patient.patient_allergies';select recorded_by,encounter_id into creator,related from patient.patient_allergies where id=rid;
  elsif p_action='correct_vitals' then tab:='clinical.vital_signs';select recorded_by,encounter_id into creator,related from clinical.vital_signs where id=rid;
  else tab:='clinical.medication_administrations';select m.nurse_id,o.encounter_id into creator,related from clinical.medication_administrations m join clinical.clinical_order_items i on i.id=m.order_item_id join clinical.clinical_orders o on o.id=i.order_id where m.id=rid;end if;
  if creator is null or not (creator=actor or (security.has_role(array['doctor']) and security.can_clinical(related))) then raise exception 'Only the recorder or an assigned doctor can correct this record.';end if;
  execute format('update %s set entered_in_error_at=now(),entered_in_error_by=$1,correction_reason=$2 %s where id=$3 and entered_in_error_at is null returning id',tab,case when p_action='correct_allergy' then ',status=''entered_in_error''' else '' end) into target using actor,reason,rid;
  if p_action='correct_allergy' then
   update patient.patients p set allergy_status=case when exists(select 1 from patient.patient_allergies a where a.patient_id=p.id and a.status='active') then 'known' else 'unknown' end where p.id=(select patient_id from patient.patient_allergies where id=rid);
  end if;
  old_ids:=jsonb_build_object('record_id',rid);new_ids:=jsonb_build_object('entered_in_error_by',actor);
 elsif p_schema='finance' and p_action='remove_invoice_line' then
  perform security.require_role(array['billing']);perform security.required_text(p_payload,'reason');
  delete from finance.invoice_items i using finance.invoices inv where i.id=rid and inv.id=i.invoice_id and inv.status='draft' returning i.id into target;
 elsif p_schema='common' and p_action='attach_document' then
  related:=(p_payload->>'encounter_id')::uuid;
  if not common.can_upload_document_path(p_payload->>'file_path') or not (security.can_clinical(related) or (security.has_role(array['lab']) and p_payload->>'document_type'='lab_report')) then raise exception 'This document is outside your assignment or laboratory order.';end if;
  insert into common.patient_documents(encounter_id,order_item_id,lab_result_id,document_type,file_path,uploaded_by)
  values(related,nullif(p_payload->>'order_item_id','')::uuid,nullif(p_payload->>'lab_result_id','')::uuid,security.required_text(p_payload,'document_type'),security.required_text(p_payload,'file_path'),actor) returning id into target;
 else
  if p_schema='laboratory' and p_action='amend_result' and coalesce((p_payload->>'use_current_definition')::boolean,false) then perform security.required_text(p_payload,'definition_change_reason');end if;
  if p_schema='common' and p_action='review_result' then
   if p_payload->>'action' not in ('reviewed','no_action','repeat_test','follow_up') then raise exception 'Choose a supported review action.';end if;
   if nullif(p_payload->>'followup_owner_id','') is not null and not exists(select 1 from security.profiles where id=(p_payload->>'followup_owner_id')::uuid and status='active') then raise exception 'Choose an active follow-up owner.';end if;
  end if;
  result:=security.execute_command_v2(p_schema,p_action,body||jsonb_build_object('request_id',req||':core'));target:=(result->>'id')::uuid;
  if p_schema='patient' and p_action in ('register_patient','update_patient') and p_payload ? 'blood_group' then update patient.patients set blood_group=nullif(p_payload->>'blood_group','') where id=target;end if;
  if p_schema='clinical' and p_action in ('save_note','amend_note') and p_payload ? 'diagnosis_data' then update clinical.clinical_notes set diagnosis_data=p_payload->'diagnosis_data' where id=target;end if;
  if p_schema='clinical' and p_action='record_vitals' then
   if nullif(p_payload->>'triage_priority','') is not null then update patient.encounters set priority=clinical.triage_priority(p_payload->>'triage_priority') where id=related;end if;
  end if;
  if p_schema='laboratory' and p_action='amend_result' and coalesce((p_payload->>'use_current_definition')::boolean,false) then
   update laboratory.lab_results r set test_definition=s.test_config,definition_change_reason=security.required_text(p_payload,'definition_change_reason')
   from clinical.clinical_order_items i join hospital.services s on s.id=i.service_id where r.id=target and i.id=r.order_item_id;
   if not exists(select 1 from laboratory.lab_results where id=target and coalesce((test_definition->>'approved')::boolean,false)) then raise exception 'The current definition is not approved.';end if;
  end if;
  if p_schema='patient' and p_action='transfer_bed' then
   select jsonb_build_object('allocation_id',a.id,'bed_id',a.bed_id,'nurse_id',x.nurse_id) into new_ids from patient.bed_allocations a join patient.encounters x on x.id=a.encounter_id where a.id=target;
   old_ids:=jsonb_build_object('allocation_id',old_ids->>'id','bed_id',old_ids->>'bed_id','nurse_id',old_ids->>'nurse_id');
  elsif p_schema='patient' and p_action in ('assign_nurse','reassign') then select jsonb_build_object('doctor_id',doctor_id,'nurse_id',nurse_id,'department_id',department_id) into new_ids from patient.encounters where id=related;
  elsif p_schema='clinical' and p_action='amend_note' then new_ids:=jsonb_build_object('note_id',target);end if;
 end if;
 if target is null then raise exception 'The record does not exist or is no longer eligible.';end if;
 if (p_schema='patient' and p_action in ('transfer_bed','assign_nurse','reassign')) or (p_schema='clinical' and p_action in ('amend_note','correct_allergy','correct_vitals','correct_medication_outcome')) then
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,before_ids,after_ids) values(related,actor,p_action,reason,coalesce(old_ids,'{}'),coalesce(new_ids,'{}'));
 end if;
 result:=jsonb_build_object('id',target);
 insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at) values(actor,'command',p_schema,req,jsonb_build_object('fingerprint',fp,'action',p_action,'result',result),now());
 return result;
 exception when foreign_key_violation or restrict_violation then raise exception 'Referenced record does not exist or has protected history: %',SQLERRM;
 end;$$;

-- Doctor/role consistency is deferred to allow atomic profile + credential provisioning.
create function security.check_doctor_role() returns trigger language plpgsql security definer set search_path='' as $$
 declare k uuid:=coalesce(new.id,old.id);begin
 if exists(select 1 from security.profiles p where p.id=k and ('doctor'=any(p.roles)) is distinct from exists(select 1 from security.doctors d where d.id=p.id)) then raise exception 'Doctor role and credential record must agree.';end if;return null;end;$$;
create constraint trigger doctor_role_profile after insert or update on security.profiles deferrable initially deferred for each row execute function security.check_doctor_role();
create constraint trigger doctor_role_credential after insert or update or delete on security.doctors deferrable initially deferred for each row execute function security.check_doctor_role();

-- Newly defined functions have no ambient PUBLIC privilege.
do $$declare fnrow record;begin for fnrow in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname=any(array['security','patient','clinical','finance','common']) and p.proname=any(array['command_lock','valid_roles','valid_diagnoses','positive_finite','history_immutable','next_mr_sequence','triage_priority','staff_blockers','guard_staff','set_staff_status','remove_unused_staff','check_links','sync_order','sync_medication_item','guard_correction','charge_rows_internal','billing_charge_rows','guard_charge','release_claims','guard_allocation','can_upload_document_path','can_access_document_path','guard_document','notify_result','resolve_critical','execute_command','execute_command_v2','check_doctor_role']) loop
 execute format('revoke all on function %s from public,anon,authenticated',fnrow.signature);end loop;end;$$;
grant execute on function finance.billing_charge_rows(),common.can_access_document_path(text),common.can_upload_document_path(text) to authenticated;
grant execute on function security.set_staff_status(uuid,text),security.remove_unused_staff(uuid) to service_role;


-- Final value domains and immutable source identity.
do $$declare c record;begin
 for c in select table_schema,table_name,column_name from information_schema.columns where table_schema=any(array['hospital','clinical','laboratory','finance']) and data_type='numeric' and (table_schema,table_name) in (select schemaname,tablename from pg_tables) loop
 execute format('alter table %I.%I add constraint %I check (%I is null or %I::text not in (''NaN'',''Infinity'',''-Infinity''))',c.table_schema,c.table_name,'finite_'||c.column_name,c.column_name,c.column_name);
 end loop;end;$$;
alter table common.notifications add constraint notification_kind check(type in ('result_released','critical_result','consult_request','handover','admission_approved','critical_escalated','staff_message'));
alter table common.diagnostic_reviews add constraint diagnostic_action check(action in ('reviewed','no_action','repeat_test','follow_up'));
alter table finance.invoices add constraint invoice_issue_provenance check(status='draft' or (issued_at is not null and issued_by is not null));
alter table clinical.clinical_orders add constraint signed_order_provenance check(status in ('draft','cancelled') or signed_at is not null);
alter table laboratory.lab_specimens add constraint receipt_provenance check(status<>'received' or (received_at is not null and received_by is not null and received_at>=collected_at));
alter table laboratory.lab_result_values add constraint override_provenance check((overridden_by is null and overridden_at is null and override_reason is null) or (overridden_by is not null and overridden_at is not null and nullif(trim(override_reason),'') is not null));
alter table clinical.clinical_orders add constraint stop_provenance check((stopped_by is null and stopped_at is null and stop_reason is null) or (stopped_by is not null and stopped_at is not null and nullif(trim(stop_reason),'') is not null));
create function security.extra_integrity() returns trigger language plpgsql security definer set search_path='' as $$
 declare r record;x jsonb;k text;begin
 if TG_TABLE_NAME='appointments' then
  if exists(select 1 from patient.appointments a where a.id<>new.id and a.doctor_id=new.doctor_id and a.status in ('scheduled','checked_in') and new.status in ('scheduled','checked_in') and a.scheduled_at<new.end_at and a.end_at>new.scheduled_at) then raise exception 'This doctor already has an overlapping appointment.';end if;
  if not exists(select 1 from hospital.services s join security.profiles p on p.id=new.doctor_id where s.id=new.service_id and s.type='consultation' and s.department_id=p.department_id) then raise exception 'Appointment service must match the doctor department.';end if;
 elsif TG_TABLE_NAME='services' then
  if new.test_config is null then return new;end if;
  if jsonb_typeof(new.test_config)<>'object' or jsonb_typeof(new.test_config->'components') is distinct from 'array' then raise exception 'Test configuration requires a components array.';end if;
  if (select count(*)<>count(distinct c->>'code') from jsonb_array_elements(new.test_config->'components') c) then raise exception 'Test component codes must be unique.';end if;
  for x in select * from jsonb_array_elements(new.test_config->'components') loop
   if nullif(trim(x->>'code'),'') is null or nullif(trim(x->>'name'),'') is null then raise exception 'Component code and name are required.';end if;
   foreach k in array array['low','high','critical_low','critical_high'] loop
    if x ? k and ((x->>k)::numeric)::text in ('NaN','Infinity','-Infinity') then raise exception 'Laboratory limits must be finite.';end if;
   end loop;
  end loop;
 elsif TG_TABLE_NAME='invoice_items' and TG_OP='UPDATE' then
  if (new.invoice_id,new.service_id,new.order_item_id,new.bed_allocation_id,new.charge_date,new.quantity,new.unit_price,new.description) is distinct from (old.invoice_id,old.service_id,old.order_item_id,old.bed_allocation_id,old.charge_date,old.quantity,old.unit_price,old.description) then raise exception 'Remove a draft charge and re-add its source to change it.';end if;
 elsif TG_TABLE_NAME='payments' then raise exception 'Receipts are immutable; payment reversals are deferred.';
 elsif TG_TABLE_NAME='patient_documents' then raise exception 'Document references are immutable; upload a new corrected document.';
 end if;return coalesce(new,old);end;$$;
create trigger appointment_integrity before insert or update on patient.appointments for each row execute function security.extra_integrity();
create trigger test_definition_integrity before insert or update on hospital.services for each row execute function security.extra_integrity();
create trigger invoice_source_immutable before update on finance.invoice_items for each row execute function security.extra_integrity();
create trigger immutable_receipt before update or delete on finance.payments for each row execute function security.extra_integrity();
create trigger immutable_document before update or delete on common.patient_documents for each row execute function security.extra_integrity();
revoke all on function security.extra_integrity() from public,anon,authenticated;

create view laboratory.document_orders with(security_invoker=true) as select i.id,o.encounter_id,h.name||' / '||left(i.id::text,8) as display_name from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id join hospital.services h on h.id=i.service_id where o.order_type='lab' and o.signed_at is not null and o.status in ('signed','in_progress','completed');
grant select on laboratory.document_orders to authenticated;
-- Preserve clinical correction labels in the existing history interface.
create or replace view clinical.encounter_timeline with(security_invoker=true) as
 select 'visit:'||e.id as id,e.id as encounter_id,e.patient_id,e.started_at as occurred_at,'visit'::text as event_type,
 initcap(e.type)||' visit' as title,'Status: '||e.status||coalesce(' / Outcome: '||e.disposition,'') as details,e.registered_by as actor_id
 from patient.encounters e where security.can_clinical(e.id)
 union all
 select 'note:'||n.id,n.encounter_id,e.patient_id,coalesce(n.signed_at,n.created_at),'note',initcap(replace(n.note_type,'_',' '))||case when n.signed_at is null then ' (draft)' else ' (signed)' end,n.content,n.author_id
 from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id where security.can_clinical(e.id)
 union all
 select 'vital:'||v.id,v.encounter_id,e.patient_id,v.recorded_at,'observations',case when v.entered_in_error_at is null then 'Observations recorded' else 'Observations (entered in error)' end,
 concat_ws(' / ',case when v.bp_systolic is not null then 'BP '||v.bp_systolic||'/'||coalesce(v.bp_diastolic::text,'?') end,case when v.pulse is not null then 'Pulse '||v.pulse end,case when v.temperature is not null then 'Temperature '||v.temperature end,case when v.spo2 is not null then 'SpO2 '||v.spo2 end,case when v.entered_in_error_at is not null then 'Correction: '||v.correction_reason end),v.recorded_by
 from clinical.vital_signs v join patient.encounters e on e.id=v.encounter_id where security.can_clinical(e.id)
 union all
 select 'order:'||o.id,o.encounter_id,e.patient_id,coalesce(o.signed_at,o.created_at),'order',initcap(replace(o.order_type,'_',' '))||' order',
 'Status: '||o.status||coalesce(' / Stopped: '||o.stop_reason,'')||case when o.previous_order_id is not null then ' / Amendment: '||o.amendment_reason else '' end,o.ordered_by
 from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id where security.can_clinical(e.id)
 union all
 select 'stop:'||o.id,o.encounter_id,e.patient_id,o.stopped_at,'order_stopped','Order stopped',o.stop_reason,o.stopped_by
 from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id where o.stopped_at is not null and security.can_clinical(e.id)
 union all
 select 'dose:'||m.id,o.encounter_id,e.patient_id,coalesce(m.administered_at,m.recorded_at),'medication',i.medication_name||' / '||m.status||case when m.entered_in_error_at is not null then ' (entered in error)' else '' end,
 concat_ws(' / ',m.dose,i.route,m.reason,case when m.entered_in_error_at is not null then 'Correction: '||m.correction_reason end),m.nurse_id
 from clinical.medication_administrations m join clinical.clinical_order_items i on i.id=m.order_item_id join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id where security.can_clinical(e.id)
 union all
 select 'lab:'||r.id,o.encounter_id,e.patient_id,r.released_at,'result',s.name||' / version '||r.version_number,
 'Released report'||coalesce(' / Amendment: '||r.amendment_reason,''),r.verified_by
 from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id join hospital.services s on s.id=i.service_id join patient.encounters e on e.id=o.encounter_id where r.status in ('released','amended') and security.can_clinical(e.id)
 union all
 select 'bed:'||a.id,a.encounter_id,e.patient_id,a.start_at,'bed','Bed allocation',w.name||' / Room '||rm.room_number||' / Bed '||b.bed_number||' / '||a.status,a.allocated_by
 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms rm on rm.id=b.room_id join hospital.wards w on w.id=rm.ward_id join patient.encounters e on e.id=a.encounter_id where security.can_clinical(e.id)
 union all
 select 'history:'||h.id,h.encounter_id,e.patient_id,h.created_at,'correction',replace(h.action,'_',' '),h.reason,h.actor_id
 from clinical.encounter_history h join patient.encounters e on e.id=h.encounter_id where security.can_clinical(e.id);
commit;
