-- Review-only draft. Transactional patient, setup and clinical commands.
begin;
create or replace function security.required_text(p jsonb,k text) returns text language plpgsql immutable set search_path='' as $$
 declare v text:=nullif(trim(p->>k),''); begin if v is null then raise exception '% is required.',replace(k,'_',' '); end if;return v;end;
$$;
create or replace function security.execute_command(p_schema text,p_action text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
 declare
  actor uuid:=auth.uid(); rid uuid:=nullif(p_payload->>'id','')::uuid; request_key text:=security.required_text(p_payload,'request_id');
  result jsonb:='{}'; prior jsonb; fingerprint text:=md5(p_schema||p_action||p_payload::text);
  target uuid; related uuid; patient_key uuid; doctor_key uuid; bed_key uuid; n integer; token integer;
  local_date date:=(now() at time zone 'Asia/Karachi')::date; rec record; existing record; kind text; reason text; amount numeric; total numeric; allocated numeric; available numeric; component jsonb; flag_value text; measured numeric;
 begin
  if not security.is_ready() then raise exception 'Sign in with an active account and complete the password change first.' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text||request_key,0));
  select changes into prior from security.audit_logs where user_id=actor and action='command' and record_key=request_key;
  if found then
   if prior->>'fingerprint'<>fingerprint then raise exception 'This retry differs from the saved request. Reopen the form.';end if;
   return prior->'result';
  end if;
  reason:=nullif(trim(p_payload->>'reason'),'');
  -- Reject non-finite values and fractional pennies before numeric(14,2) can round them.
  for kind in select unnest(array['amount','price','daily_rate','discount']) loop
   if nullif(p_payload->>kind,'') is not null and (p_payload->>kind) !~ '^[0-9]+([.][0-9]{1,2})?$' then
    raise exception '% must be a nonnegative amount with at most two decimal places.',kind;
   end if;
  end loop;
  if p_schema='hospital' then
   perform security.require_role(array['admin']);
   if p_action='save_department' then
    target:=coalesce(rid,gen_random_uuid());
    insert into hospital.departments(id,name,code,status) values(target,security.required_text(p_payload,'name'),security.required_text(p_payload,'code'),security.required_text(p_payload,'status'))
    on conflict(id) do update set name=excluded.name,code=excluded.code,status=excluded.status;
   elsif p_action='save_service' then
    target:=gen_random_uuid();insert into hospital.services(id,department_id,name,code,type,price,status) values(target,(p_payload->>'department_id')::uuid,security.required_text(p_payload,'name'),security.required_text(p_payload,'code'),security.required_text(p_payload,'type'),(p_payload->>'price')::numeric,security.required_text(p_payload,'status'));
   elsif p_action='update_service' then
    update hospital.services set name=security.required_text(p_payload,'name'),price=(p_payload->>'price')::numeric,status=security.required_text(p_payload,'status') where id=rid returning id into target;
   elsif p_action='save_ward' then
    if nullif(p_payload->>'head_nurse_id','') is not null and not exists(select 1 from security.profiles where id=(p_payload->>'head_nurse_id')::uuid and status='active' and 'head_nurse'=any(roles) and department_id=(p_payload->>'department_id')::uuid) then raise exception 'Choose an active head nurse in this department.';end if;
    target:=coalesce(rid,gen_random_uuid());insert into hospital.wards(id,department_id,name,head_nurse_id,status) values(target,(p_payload->>'department_id')::uuid,security.required_text(p_payload,'name'),nullif(p_payload->>'head_nurse_id','')::uuid,security.required_text(p_payload,'status')) on conflict(id) do update set department_id=excluded.department_id,name=excluded.name,head_nurse_id=excluded.head_nurse_id,status=excluded.status;
   elsif p_action='save_room' then
    target:=coalesce(rid,gen_random_uuid());insert into hospital.rooms(id,ward_id,room_number,category,daily_rate,status) values(target,(p_payload->>'ward_id')::uuid,security.required_text(p_payload,'room_number'),security.required_text(p_payload,'category'),(p_payload->>'daily_rate')::numeric,security.required_text(p_payload,'status')) on conflict(id) do update set ward_id=excluded.ward_id,room_number=excluded.room_number,category=excluded.category,daily_rate=excluded.daily_rate,status=excluded.status;
   elsif p_action='save_bed' then
    if rid is not null and exists(select 1 from patient.bed_allocations where bed_id=rid and end_at is null and status in ('reserved','occupied')) then raise exception 'Release this bed before changing its setup.';end if;
    target:=coalesce(rid,gen_random_uuid());insert into hospital.beds(id,room_id,bed_number,operational_status) values(target,(p_payload->>'room_id')::uuid,security.required_text(p_payload,'bed_number'),security.required_text(p_payload,'operational_status')) on conflict(id) do update set room_id=excluded.room_id,bed_number=excluded.bed_number,operational_status=excluded.operational_status;
   else raise exception 'Unknown hospital action.';end if;
  elsif p_schema='security' then
   if not (p_action='update_doctor' and rid=actor and security.has_role(array['doctor'])) then perform security.require_role(array['admin']);end if;
   if p_action='update_profile' then
    if rid=actor and not (p_payload->'roles' ? 'admin') then raise exception 'You cannot remove your own administrator role.';end if;
    if p_payload->'roles' ? 'doctor' and not exists(select 1 from security.doctors where id=rid) then raise exception 'Create a linked doctor credential record before assigning the doctor role.';end if;
    update security.profiles set full_name=security.required_text(p_payload,'full_name'),roles=array(select jsonb_array_elements_text(p_payload->'roles')),department_id=nullif(p_payload->>'department_id','')::uuid,designation=p_payload->>'designation',phone=p_payload->>'phone' where id=rid returning id into target;
   elsif p_action='update_doctor' then
    if not security.has_role(array['admin']) then update security.doctors set availability_status=security.required_text(p_payload,'availability_status') where id=actor returning id into target;
    else update security.doctors set specialization=security.required_text(p_payload,'specialization'),qualification=p_payload->>'qualification',registration_number=security.required_text(p_payload,'registration_number'),availability_status=security.required_text(p_payload,'availability_status') where id=rid returning id into target;
    end if;
   else raise exception 'Unknown security action.';end if;
  elsif p_schema='patient' then
   if p_action in ('register_patient','update_patient') then
    perform security.require_role(array['receptionist','nurse']);
    if p_action='register_patient' then
     perform pg_advisory_xact_lock(hashtextextended('mr-'||extract(year from local_date)::text,0));
     n:=patient.next_mr_sequence(extract(year from local_date)::integer);
     target:=gen_random_uuid();
     insert into patient.patients(id,mr_number,full_name,gender,date_of_birth,cnic,phone,address,emergency_contact_name,emergency_contact_phone,allergy_status,registered_by)
     values(target,'MR-'||extract(year from local_date)::text||'-'||case when n<1000000 then lpad(n::text,6,'0') else n::text end,security.required_text(p_payload,'full_name'),p_payload->>'gender',nullif(p_payload->>'date_of_birth','')::date,nullif(p_payload->>'cnic',''),nullif(p_payload->>'phone',''),p_payload->>'address',p_payload->>'emergency_contact_name',p_payload->>'emergency_contact_phone',coalesce(p_payload->>'allergy_status','unknown'),actor);
    else
     perform security.require_role(array['receptionist']);
     update patient.patients set full_name=security.required_text(p_payload,'full_name'),gender=p_payload->>'gender',date_of_birth=nullif(p_payload->>'date_of_birth','')::date,cnic=nullif(p_payload->>'cnic',''),phone=nullif(p_payload->>'phone',''),address=p_payload->>'address',emergency_contact_name=p_payload->>'emergency_contact_name',emergency_contact_phone=p_payload->>'emergency_contact_phone',allergy_status=case when exists(select 1 from patient.patient_allergies where patient_id=rid and status='active') then 'known' else security.required_text(p_payload,'allergy_status') end where id=rid returning id into target;
    end if;
    if nullif(p_payload->>'date_of_birth','')::date>local_date then raise exception 'Date of birth cannot be in the future.';end if;
   elsif p_action='book_appointment' then
    perform security.require_role(array['receptionist','doctor']);doctor_key:=(p_payload->>'doctor_id')::uuid;
    if not security.has_role(array['receptionist']) and (doctor_key is distinct from actor or not exists(select 1 from patient.encounters where patient_id=(p_payload->>'patient_id')::uuid and doctor_id=actor)) then raise exception 'Book follow-up only for your own patients and schedule.';end if;
    if not exists(select 1 from hospital.services s join security.profiles p on p.id=doctor_key where s.id=(p_payload->>'service_id')::uuid and s.type='consultation' and s.status='active' and s.department_id=p.department_id) then raise exception 'Choose an active consultation service in the doctor department.';end if;
    perform pg_advisory_xact_lock(hashtextextended('appointments-'||doctor_key::text,0));
    if exists(select 1 from patient.appointments where doctor_id=doctor_key and status in ('scheduled','checked_in') and scheduled_at<(p_payload->>'end_at')::timestamptz and end_at>(p_payload->>'scheduled_at')::timestamptz) then raise exception 'This doctor already has an overlapping appointment.';end if;
    if not exists(select 1 from security.doctors d join security.profiles p on p.id=d.id where d.id=doctor_key and p.status='active' and d.availability_status='available' and 'doctor'=any(p.roles)) then raise exception 'Choose an available doctor.';end if;
    insert into patient.appointments(patient_id,doctor_id,service_id,scheduled_at,end_at,status,reason,booked_by) values((p_payload->>'patient_id')::uuid,doctor_key,(p_payload->>'service_id')::uuid,(p_payload->>'scheduled_at')::timestamptz,(p_payload->>'end_at')::timestamptz,'scheduled',p_payload->>'reason',actor) returning id into target;
   elsif p_action='cancel_appointment' then
    perform security.require_role(array['receptionist']);update patient.appointments set status='cancelled' where id=rid and status='scheduled' returning id into target;
   elsif p_action in ('create_encounter','check_in') then
    perform security.require_role(array['receptionist','nurse']);
    if p_action='check_in' then
     perform security.require_role(array['receptionist']);select * into existing from patient.appointments where id=rid and status='scheduled' for update;
     if not found then raise exception 'This appointment was already checked in or cancelled.';end if;
     patient_key:=existing.patient_id;doctor_key:=existing.doctor_id;select department_id into related from security.profiles where id=doctor_key;kind:='opd';
    else
     patient_key:=(p_payload->>'patient_id')::uuid;doctor_key:=nullif(p_payload->>'doctor_id','')::uuid;related:=(p_payload->>'department_id')::uuid;kind:=security.required_text(p_payload,'type');
     if kind not in ('opd','emergency') then raise exception 'An IPD visit requires doctor-approved admission.';end if;
     if security.has_role(array['nurse']) and not security.has_role(array['receptionist']) then
      if kind<>'emergency' then raise exception 'Nurses may start emergency visits only.';end if;
      if related is distinct from (select department_id from security.profiles where id=actor) then raise exception 'Choose your assigned department for triage.';end if;
     end if;
    end if;
    if doctor_key is not null then
     if not exists(select 1 from security.doctors d join security.profiles p on p.id=d.id where d.id=doctor_key and p.status='active' and 'doctor'=any(p.roles) and d.availability_status='available' and p.department_id=related) then raise exception 'Choose an available doctor from the selected department.';end if;
     perform pg_advisory_xact_lock(hashtextextended('token-'||doctor_key::text||local_date::text,0));
     select coalesce(max(token_number),0)+1 into token from patient.encounters where doctor_id=doctor_key and queue_date=local_date;
    elsif kind<>'emergency' then raise exception 'Choose a doctor for this visit.';end if;
    insert into patient.encounters(patient_id,appointment_id,department_id,doctor_id,type,priority,status,started_at,registered_by,queue_date,token_number,queue_status,queued_at)
     values(patient_key,case when p_action='check_in' then rid else null end,related,doctor_key,kind,coalesce(p_payload->>'priority',case when kind='emergency' then 'emergency' else 'routine' end),'open',now(),actor,local_date,token,'waiting',now()) returning id into target;
    if p_action='check_in' then update patient.appointments set status='checked_in' where id=rid;end if;
   elsif p_action in ('allocate_bed','occupy_bed','transfer_bed','release_bed') then
    perform security.require_role(array['receptionist','nurse']);
    if p_action='allocate_bed' then select * into existing from patient.bed_allocations where false;related:=(p_payload->>'encounter_id')::uuid;
    else select * into existing from patient.bed_allocations where id=rid and end_at is null and status in ('reserved','occupied') for update;if not found then raise exception 'This allocation has already ended.';end if;related:=existing.encounter_id;end if;
    if not security.can_encounter(related) then raise exception 'This visit is outside your assignment.';end if;
    perform 1 from patient.encounters where id=related for update;
    if p_action='release_bed' then
     if not exists(select 1 from patient.encounters where id=related and status='discharged') then raise exception 'A doctor must approve discharge before releasing the bed.';end if;
     update patient.bed_allocations set status='ended',end_at=now() where id=rid returning id into target;
    elsif p_action='occupy_bed' then update patient.bed_allocations set status='occupied',occupied_at=now() where id=rid and status='reserved' returning id into target;
    else
     if p_action='transfer_bed' then perform security.required_text(p_payload,'reason');end if;
     if not exists(select 1 from patient.encounters where id=related and type='ipd' and status='admitted' and approved_by is not null) then raise exception 'Select a doctor-approved inpatient admission.';end if;
     bed_key:=(p_payload->>'bed_id')::uuid;
     select r.daily_rate into amount from hospital.beds b join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id where b.id=bed_key and b.operational_status='available' and r.status='active' and w.status='active' for update of b;
     if not found then raise exception 'This bed is unavailable or under maintenance.';end if;
     if exists(select 1 from patient.bed_allocations where bed_id=bed_key and end_at is null and status in ('reserved','occupied')) then raise exception 'That bed was just taken. Refresh the bed board.';end if;
     if p_action='transfer_bed' then update patient.bed_allocations set status='transferred',end_at=now() where id=rid;end if;
     insert into patient.bed_allocations(encounter_id,bed_id,start_at,status,allocated_by,daily_rate,occupied_at) values(related,bed_key,now(),case when p_action='transfer_bed' then existing.status else 'reserved' end,actor,amount,case when p_action='transfer_bed' and existing.occupied_at is not null then now() else null end) returning id into target;
    end if;
   else
    select * into existing from patient.encounters where id=rid for update;
    if not found or not security.can_encounter(rid) then raise exception 'This visit is unavailable to your account.';end if;
    if p_action in ('call','no_show','recall','reassign','cancel_encounter') then perform security.require_role(array['receptionist','doctor']);else perform security.require_role(array['doctor','head_nurse']);end if;
    if p_action='call' then
     if existing.queue_status<>'waiting' then raise exception 'Only a waiting patient can be called.';end if;
     update patient.encounters set queue_status='called',called_at=now() where id=rid;
    elsif p_action='start_consultation' then
     perform security.require_role(array['doctor']);if existing.doctor_id is distinct from actor or existing.queue_status<>'called' then raise exception 'Call your assigned patient before starting consultation.';end if;
     update patient.encounters set queue_status='in_consultation',consultation_started_at=now() where id=rid;
    elsif p_action='no_show' then
     if existing.queue_status not in ('waiting','called') then raise exception 'This visit cannot be marked no show.';end if;update patient.encounters set queue_status='no_show' where id=rid;
     update patient.appointments set status='no_show' where id=existing.appointment_id;
    elsif p_action='recall' then
     perform security.required_text(p_payload,'reason');if existing.queue_status<>'no_show' then raise exception 'Only no-show visits can be recalled.';end if;update patient.encounters set queue_status='waiting',queued_at=now() where id=rid;
     update patient.appointments set status='checked_in' where id=existing.appointment_id;
    elsif p_action='cancel_encounter' then
     perform security.required_text(p_payload,'reason');if existing.queue_status not in ('waiting','called') then raise exception 'An active consultation cannot be cancelled.';end if;update patient.encounters set queue_status='cancelled',status='cancelled',ended_at=now() where id=rid;
     update patient.appointments set status='cancelled' where id=existing.appointment_id;
    elsif p_action='reassign' then
     perform security.required_text(p_payload,'reason');if existing.queue_status not in ('waiting','called','no_show') then raise exception 'Only queued visits can be redirected.';end if;
     doctor_key:=(p_payload->>'doctor_id')::uuid;
     select p.department_id into related from security.doctors d join security.profiles p on p.id=d.id where d.id=doctor_key and d.availability_status='available' and p.status='active' and 'doctor'=any(p.roles);
     if not found then raise exception 'Select an available doctor.';end if;
     perform pg_advisory_xact_lock(hashtextextended('token-'||doctor_key::text||local_date::text,0));select coalesce(max(token_number),0)+1 into token from patient.encounters where doctor_id=doctor_key and queue_date=local_date;
     update patient.encounters set doctor_id=doctor_key,department_id=related,queue_date=local_date,token_number=token,queue_status='waiting',queued_at=now(),called_at=null where id=rid;
    elsif p_action='complete_visit' then
     perform security.require_role(array['doctor']);if existing.doctor_id is distinct from actor or existing.queue_status<>'in_consultation' then raise exception 'Start your assigned consultation first.';end if;
     kind:=security.required_text(p_payload,'disposition');if kind not in ('completed','refer','follow_up') then raise exception 'Choose a valid outcome.';end if;
     update patient.encounters set queue_status='completed',status='completed',disposition=kind,ended_at=now(),consultation_ended_at=now() where id=rid;
     update patient.appointments set status='completed' where id=existing.appointment_id;
    elsif p_action='approve_admission' then
     perform security.require_role(array['doctor']);if existing.doctor_id is distinct from actor or existing.type='ipd' or existing.queue_status<>'in_consultation' then raise exception 'Admission must follow your active consultation.';end if;
     update patient.encounters set disposition='admit',approved_by=actor,approved_at=now(),status='completed',queue_status='completed',consultation_ended_at=now(),ended_at=now() where id=rid;
     update patient.appointments set status='completed' where id=existing.appointment_id;
     insert into patient.encounters(patient_id,parent_encounter_id,department_id,doctor_id,type,status,started_at,approved_by,approved_at,registered_by,admission_reason,expected_ward_type,admission_urgency) values(existing.patient_id,rid,existing.department_id,actor,'ipd','admitted',now(),actor,now(),actor,security.required_text(p_payload,'reason'),security.required_text(p_payload,'expected_ward_type'),security.required_text(p_payload,'admission_urgency')) returning id into target;
     insert into common.notifications(user_id,encounter_id,type,message,created_at) select id,target,'admission_approved','Admission approved. Allocate a bed.',now() from security.profiles where status='active' and 'receptionist'=any(roles);
    elsif p_action='discharge' then
     perform security.require_role(array['doctor']);if existing.doctor_id is distinct from actor or existing.status<>'admitted' then raise exception 'Only the assigned doctor can discharge an admitted patient.';end if;
     if not exists(select 1 from clinical.clinical_notes where encounter_id=rid and note_type='discharge_summary' and signed_at is not null) then raise exception 'Sign a discharge summary first.';end if;
     update patient.encounters set status='discharged',disposition='discharged',ended_at=now() where id=rid;
    elsif p_action='assign_nurse' then
     perform security.require_role(array['head_nurse']);perform security.required_text(p_payload,'reason');
     if not exists(select 1 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id where a.encounter_id=rid and a.end_at is null and w.head_nurse_id=actor) then raise exception 'This patient is outside your ward.';end if;
     if not exists(select 1 from security.profiles where id=(p_payload->>'nurse_id')::uuid and status='active' and 'nurse'=any(roles) and department_id=existing.department_id) then raise exception 'Choose an active nurse in this department.';end if;
     update patient.encounters set nurse_id=(p_payload->>'nurse_id')::uuid where id=rid;
    else raise exception 'Unknown patient action.';end if;
    target:=coalesce(target,rid);
   end if;
  elsif p_schema='clinical' then
   if p_action in ('save_note','record_vitals','create_order','record_allergy','set_allergy_status') then related:=(p_payload->>'encounter_id')::uuid;
   elsif p_action in ('sign_note','amend_note','accept_handover') then select encounter_id into related from clinical.clinical_notes where id=rid;
   elsif p_action in ('sign_order','cancel_order') then select encounter_id into related from clinical.clinical_orders where id=rid;
   elsif p_action='add_order_item' then select encounter_id into related from clinical.clinical_orders where id=(p_payload->>'order_id')::uuid;
   else select o.encounter_id into related from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=rid;end if;
   if not security.can_clinical(related) then raise exception 'This patient is outside your clinical assignment.';end if;
   perform 1 from patient.encounters where id=related and status in ('open','admitted') for update;
   if not found and p_action<>'amend_note' and not (
    p_action in ('save_note','sign_note') and exists(select 1 from clinical.clinical_notes where id=rid and author_id=actor and previous_note_id is not null and signed_at is null)
   ) then raise exception 'This visit is closed.';end if;
   if p_action='record_allergy' then
    select patient_id into patient_key from patient.encounters where id=related;
    perform 1 from patient.patients where id=patient_key for update;
    insert into patient.patient_allergies(patient_id,allergen,reaction,severity,status,recorded_by,encounter_id)
    values(patient_key,security.required_text(p_payload,'allergen'),p_payload->>'reaction',p_payload->>'severity','active',actor,related) returning id into target;
    update patient.patients set allergy_status='known' where id=patient_key;
   elsif p_action='set_allergy_status' then
    select patient_id into patient_key from patient.encounters where id=related;
    perform 1 from patient.patients where id=patient_key for update;
    kind:=security.required_text(p_payload,'allergy_status');
    if kind not in ('unknown','none_known') then raise exception 'Record the allergen to mark a known allergy.';end if;
    if exists(select 1 from patient.patient_allergies where patient_id=patient_key and status='active') then raise exception 'Active allergies are recorded. Review the allergy history before changing this status.';end if;
    update patient.patients set allergy_status=kind where id=patient_key returning id into target;
   elsif p_action='save_note' then
    kind:=security.required_text(p_payload,'note_type');
    if kind not in ('consultation','progress','nursing','handover','consult_request','discharge_summary') then raise exception 'Unsupported note type.';end if;
    if kind in ('consultation','consult_request','discharge_summary') then perform security.require_role(array['doctor']);end if;
    if kind in ('handover','consult_request') then
     if not exists(select 1 from security.profiles where id=nullif(p_payload->>'recipient_id','')::uuid and id<>actor and status='active' and (case when kind='handover' then 'nurse' else 'doctor' end)=any(roles)) then raise exception 'Choose another active staff member with the required role.';end if;
     if kind='handover' and not exists(select 1 from patient.encounters where id=related and nurse_id=actor) then raise exception 'Only the currently assigned nurse may prepare a handover.';end if;
    end if;
    if rid is not null and not exists(select 1 from clinical.clinical_notes where id=rid and author_id=actor and signed_at is null and encounter_id=related) then raise exception 'Only your own draft notes can be edited.';end if;
    target:=coalesce(rid,gen_random_uuid());insert into clinical.clinical_notes(id,encounter_id,author_id,note_type,content,recipient_id) values(target,related,actor,kind,security.required_text(p_payload,'content'),nullif(p_payload->>'recipient_id','')::uuid) on conflict(id) do update set note_type=excluded.note_type,content=excluded.content,recipient_id=excluded.recipient_id;
   elsif p_action='sign_note' then
    if exists(select 1 from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id where n.id=rid and n.note_type='handover' and e.nurse_id is distinct from actor) then raise exception 'The nursing assignment has changed. Prepare a new handover.';end if;
    update clinical.clinical_notes set signed_at=now() where id=rid and author_id=actor and signed_at is null returning id into target;
    insert into common.notifications(user_id,encounter_id,type,message,created_at) select recipient_id,encounter_id,note_type,'A signed '||replace(note_type,'_',' ')||' is ready.',now() from clinical.clinical_notes where id=target and recipient_id is not null and note_type in ('handover','consult_request');
   elsif p_action='amend_note' then
    perform security.required_text(p_payload,'reason');insert into clinical.clinical_notes(encounter_id,author_id,note_type,content,previous_note_id) select encounter_id,actor,note_type,security.required_text(p_payload,'content'),id from clinical.clinical_notes where id=rid and signed_at is not null and author_id=actor returning id into target;
   elsif p_action='accept_handover' then
    perform security.require_role(array['nurse']);
    if not exists(select 1 from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id where n.id=rid and e.nurse_id=n.author_id) then raise exception 'The nursing assignment has changed. Request a new handover.';end if;
    update clinical.clinical_notes set accepted_at=now() where id=rid and recipient_id=actor and note_type='handover' and signed_at is not null and accepted_at is null returning id into target;
    if target is not null then update patient.encounters set nurse_id=actor where id=related;end if;
   elsif p_action='record_vitals' then
    insert into clinical.vital_signs(encounter_id,recorded_by,recorded_at,bp_systolic,bp_diastolic,temperature,pulse,spo2,respiratory_rate,pain_score,consciousness,triage_priority,weight_kg) values(related,actor,now(),(p_payload->>'bp_systolic')::integer,(p_payload->>'bp_diastolic')::integer,(p_payload->>'temperature')::numeric,(p_payload->>'pulse')::integer,(p_payload->>'spo2')::numeric,(p_payload->>'respiratory_rate')::integer,(p_payload->>'pain_score')::integer,p_payload->>'consciousness',p_payload->>'triage_priority',nullif(p_payload->>'weight_kg','')::numeric) returning id into target;
   elsif p_action='create_order' then
    perform security.require_role(array['doctor']);insert into clinical.clinical_orders(encounter_id,ordered_by,order_type,priority,status) values(related,actor,security.required_text(p_payload,'order_type'),security.required_text(p_payload,'priority'),'draft') returning id into target;
   elsif p_action='add_order_item' then
    perform security.require_role(array['doctor']);select * into existing from clinical.clinical_orders where id=(p_payload->>'order_id')::uuid and ordered_by=actor and status='draft' for update;if not found then raise exception 'Select your own draft order.';end if;
    if existing.order_type='medication' then perform security.required_text(p_payload,'medication_name');perform security.required_text(p_payload,'dose');perform security.required_text(p_payload,'route');perform security.required_text(p_payload,'frequency');end if;
    if existing.order_type='lab' and not exists(select 1 from hospital.services where id=(p_payload->>'service_id')::uuid and type='lab' and status='active') then raise exception 'Choose an active laboratory service.';end if;
    insert into clinical.clinical_order_items(order_id,service_id,medication_name,dose,route,frequency,duration,instructions,quantity,scheduled_at,status) values(existing.id,nullif(p_payload->>'service_id','')::uuid,p_payload->>'medication_name',p_payload->>'dose',p_payload->>'route',p_payload->>'frequency',p_payload->>'duration',p_payload->>'instructions',(p_payload->>'quantity')::numeric,(p_payload->>'scheduled_at')::timestamptz,'pending') returning id into target;
   elsif p_action='sign_order' then
    perform security.require_role(array['doctor']);perform 1 from clinical.clinical_orders where id=rid and ordered_by=actor and status='draft' for update;if not found then raise exception 'Only your own draft order can be signed.';end if;
    if not exists(select 1 from clinical.clinical_order_items where order_id=rid) then raise exception 'Add at least one item before signing.';end if;
    update clinical.clinical_orders set status='signed',signed_at=now() where id=rid returning id into target;
   elsif p_action='cancel_order' then
    perform security.require_role(array['doctor']);update clinical.clinical_orders set status='cancelled' where id=rid and ordered_by=actor and status='draft' returning id into target;
   elsif p_action='complete_task' then
    perform security.require_role(array['nurse']);update clinical.clinical_order_items i set status='completed',performed_by=actor,performed_at=now() from clinical.clinical_orders o where i.id=rid and o.id=i.order_id and o.order_type='nursing_task' and o.signed_at is not null and i.status in ('pending','in_progress') returning i.id into target;
   elsif p_action='record_medication_administration' then
    perform security.require_role(array['nurse']);perform 1 from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=rid and o.order_type='medication' and o.signed_at is not null and o.status in ('signed','in_progress') and i.status in ('pending','in_progress') for update of i;if not found then raise exception 'Only active signed medication orders can be administered.';end if;
    kind:=security.required_text(p_payload,'status');if kind='given' then perform security.required_text(p_payload,'dose');else perform security.required_text(p_payload,'reason');end if;
    if exists(select 1 from clinical.medication_administrations where order_item_id=rid and scheduled_at=(p_payload->>'scheduled_at')::timestamptz) then raise exception 'This scheduled dose has already been recorded.';end if;
    insert into clinical.medication_administrations(order_item_id,nurse_id,scheduled_at,administered_at,dose,status,reason) values(rid,actor,(p_payload->>'scheduled_at')::timestamptz,case when kind='given' then now() else null end,p_payload->>'dose',kind,reason) returning id into target;
   else raise exception 'Unknown clinical action.';end if;

  elsif p_schema='laboratory' then
   perform security.require_role(array['lab']);
   if p_action in ('save_test_component','approve_test_config') then
    select * into existing from hospital.services where id=rid and type='lab' for update;
    if not found then raise exception 'Choose a laboratory service.';end if;
    if p_action='save_test_component' then
     component:=jsonb_strip_nulls(jsonb_build_object('code',security.required_text(p_payload,'code'),'name',security.required_text(p_payload,'name'),'unit',p_payload->>'unit','reference_range',p_payload->>'reference_range','low',(p_payload->>'low')::numeric,'high',(p_payload->>'high')::numeric,'critical_low',(p_payload->>'critical_low')::numeric,'critical_high',(p_payload->>'critical_high')::numeric));
     if (component->>'low')::numeric>(component->>'high')::numeric or (component->>'critical_low')::numeric>(component->>'low')::numeric or (component->>'critical_high')::numeric<(component->>'high')::numeric then raise exception 'Review the ordering of approved limits.';end if;
     update hospital.services set test_config=jsonb_build_object('approved',false,'components',coalesce((select jsonb_agg(c) from jsonb_array_elements(coalesce(existing.test_config->'components','[]')) c where c->>'code'<>component->>'code'),'[]')||jsonb_build_array(component)) where id=rid returning id into target;
    else
     if coalesce(jsonb_array_length(existing.test_config->'components'),0)=0 then raise exception 'Add test components before approval.';end if;
     update hospital.services set test_config=test_config||jsonb_build_object('approved',true,'approved_by',actor,'approved_at',now()) where id=rid returning id into target;
    end if;
   elsif p_action='collect_specimen' then
    select i.id into related from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=rid and o.order_type='lab' and o.signed_at is not null and i.status in ('pending','in_progress') for update of i;
    if not found then raise exception 'This test is not a pending signed laboratory order.';end if;
    if exists(select 1 from laboratory.lab_specimens where order_item_id=rid and status<>'rejected') then raise exception 'A specimen has already been collected for this test.';end if;
    insert into laboratory.lab_specimens(order_item_id,barcode,specimen_type,collected_by,collected_at,status) values(rid,security.required_text(p_payload,'barcode'),security.required_text(p_payload,'specimen_type'),actor,now(),'collected') returning id into target;
    update clinical.clinical_order_items set status='in_progress' where id=rid;
   elsif p_action='receive_specimen' then
    update laboratory.lab_specimens set status='received',received_by=actor,received_at=now() where id=rid and status='collected' returning id into target;
   elsif p_action='reject_specimen' then
    perform security.required_text(p_payload,'reason');
    if exists(select 1 from laboratory.lab_results where specimen_id=rid) then raise exception 'This specimen already has a result. Review the report before rejecting it.';end if;
    update laboratory.lab_specimens set status='rejected',rejection_reason=reason where id=rid and status in ('collected','received') returning id,order_item_id into target,related;
    update clinical.clinical_order_items set status='pending' where id=related;
   elsif p_action='save_result_draft' then
    select * into existing from laboratory.lab_specimens where id=(p_payload->>'specimen_id')::uuid and status='received' for update;
    if not found then raise exception 'Receive the specimen before entering a result.';end if;
    if exists(select 1 from laboratory.lab_results where order_item_id=existing.order_item_id) then raise exception 'A report exists. Use its amendment workflow for corrections.';end if;
    insert into laboratory.lab_results(order_item_id,specimen_id,version_number,entered_by,status) values(existing.order_item_id,existing.id,1,actor,'draft') returning id into target;
   elsif p_action='amend_result' then
    perform security.required_text(p_payload,'reason');select * into existing from laboratory.lab_results where id=rid and status in ('released','amended') for update;
    if not found then raise exception 'Only released results can be amended.';end if;
    if exists(select 1 from laboratory.lab_results where previous_result_id=rid) then raise exception 'An amendment already exists for this report version.';end if;
    insert into laboratory.lab_results(order_item_id,specimen_id,version_number,previous_result_id,entered_by,status,amendment_reason) values(existing.order_item_id,existing.specimen_id,existing.version_number+1,rid,actor,'draft',reason) returning id into target;
   elsif p_action='save_result_value' then
    related:=(p_payload->>'result_id')::uuid;
    select r.*,r.test_definition as test_config into existing from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join hospital.services s on s.id=i.service_id where r.id=related and r.status='draft' and r.entered_by=actor for update of r;
    if not found then raise exception 'Select a draft result you entered.';end if;
    if coalesce((existing.test_config->>'approved')::boolean,false)=false then raise exception 'This test has no approved component configuration. Ask the laboratory lead to configure it before entry.';end if;
    select c into component from jsonb_array_elements(existing.test_config->'components') c where c->>'code'=p_payload->>'component_code';
    if component is null then raise exception 'Choose a component code from the approved test configuration.';end if;
    flag_value:=null;kind:=security.required_text(p_payload,'value');
    if component ? 'low' or component ? 'high' or component ? 'critical_low' or component ? 'critical_high' then
     begin measured:=kind::numeric;exception when invalid_text_representation then raise exception 'This component requires a numeric result.';end;
     if measured::text in ('NaN','Infinity','-Infinity') then raise exception 'Enter a finite measured value.';end if;
     flag_value:=case when measured<(component->>'critical_low')::numeric then 'critical_low' when measured>(component->>'critical_high')::numeric then 'critical_high' when measured<(component->>'low')::numeric then 'low' when measured>(component->>'high')::numeric then 'high' else 'normal' end;
    end if;
    insert into laboratory.lab_result_values(result_id,component_code,component_name,value,unit,reference_range,flag)
    values(related,component->>'code',component->>'name',kind,component->>'unit',component->>'reference_range',flag_value)
    on conflict(result_id,component_code) do update set value=excluded.value,unit=excluded.unit,reference_range=excluded.reference_range,flag=excluded.flag returning id into target;
   elsif p_action='verify_result' then
    select r.*,r.test_definition as test_config into existing from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join hospital.services s on s.id=i.service_id where r.id=rid and r.status='draft' for update of r;
    if not found then raise exception 'Only draft reports can be verified.';end if;
    if existing.entered_by=actor then raise exception 'Another laboratory user must verify your result.';end if;
    if not coalesce((existing.test_config->>'approved')::boolean,false) or jsonb_array_length(existing.test_config->'components')=0 then raise exception 'Approve the test configuration first.';end if;
    if exists(select 1 from jsonb_array_elements(existing.test_config->'components') c where not exists(select 1 from laboratory.lab_result_values v where v.result_id=rid and v.component_code=c->>'code')) then raise exception 'Enter every approved component before verification.';end if;
    update laboratory.lab_results set status='verified',verified_by=actor,verified_at=now() where id=rid returning id into target;
   elsif p_action='release_result' then
    select * into existing from laboratory.lab_results where id=rid and status='verified' for update;
    if not found or existing.verified_by=existing.entered_by or existing.entered_by=actor then raise exception 'A different laboratory user must verify and release the report.';end if;
    update laboratory.lab_results set status=case when previous_result_id is null then 'released' else 'amended' end,released_at=now() where id=rid returning id into target;
    update clinical.clinical_order_items set status='completed',performed_by=actor,performed_at=now() where id=existing.order_item_id;
    select o.ordered_by,o.encounter_id into doctor_key,related from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=existing.order_item_id;
    kind:=case when exists(select 1 from laboratory.lab_result_values where result_id=rid and flag in ('critical_low','critical_high')) then 'critical_result' else 'result_released' end;
    perform common.notify_result(rid);
   elsif p_action='print' then
    if not exists(select 1 from laboratory.lab_results where id=rid and status in ('released','amended')) then raise exception 'Only released reports can be printed.';end if;target:=rid;
    insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at) values(actor,'print','laboratory.lab_results',rid::text,'{}',now());
   else raise exception 'Unknown laboratory action.';end if;
  elsif p_schema='finance' then
   perform security.require_role(array['billing','receptionist']);
   if p_action='record_payment' then
    perform security.require_role(array['receptionist','billing']);
    patient_key:=(p_payload->>'patient_id')::uuid;perform 1 from patient.patients where id=patient_key for update;
    target:=gen_random_uuid();insert into finance.payments(id,patient_id,amount,method,reference,received_by,paid_at,receipt_number) values(target,patient_key,(p_payload->>'amount')::numeric,'cash',p_payload->>'reference',actor,now(),'RCPT-'||upper(replace(target::text,'-','')));
    available:=(p_payload->>'amount')::numeric;
    for rec in select inv.id from finance.invoices inv join patient.encounters e on e.id=inv.encounter_id where e.patient_id=patient_key and inv.status='issued' order by inv.issued_at,inv.id for update of inv loop
     select coalesce(sum(round(quantity*unit_price,2)-discount+tax),0) into total from finance.invoice_items where invoice_id=rec.id;
     select coalesce(sum(a.amount),0) into allocated from finance.payment_allocations a where a.invoice_id=rec.id;
     amount:=least(available,total-allocated);
     if amount>0 then insert into finance.payment_allocations(payment_id,invoice_id,amount) values(target,rec.id,amount);available:=available-amount;end if;
     exit when available<=0;
    end loop;
   elsif p_action='allocate_payment' then
    select patient_id into patient_key from finance.payments where id=rid;perform 1 from patient.patients where id=patient_key for update;
    select * into existing from finance.payments where id=rid for update;related:=(p_payload->>'invoice_id')::uuid;
    select inv.*,e.patient_id into rec from finance.invoices inv join patient.encounters e on e.id=inv.encounter_id where inv.id=related for update of inv;
    if rec.patient_id is distinct from existing.patient_id or rec.status<>'issued' then raise exception 'Choose an issued invoice for the same patient.';end if;
    amount:=(p_payload->>'amount')::numeric;
    select coalesce(sum(a.amount),0) into allocated from finance.payment_allocations a where a.payment_id=rid;
    if amount<=0 or amount+allocated>existing.amount then raise exception 'Allocation exceeds this receipt or is not positive.';end if;
    select coalesce(sum(round(quantity*unit_price,2)-discount+tax),0) into total from finance.invoice_items where invoice_id=related;
    select coalesce(sum(a.amount),0) into allocated from finance.payment_allocations a where a.invoice_id=related;
    if amount+allocated>total then raise exception 'Allocation exceeds the invoice balance.';end if;
    insert into finance.payment_allocations(payment_id,invoice_id,amount) values(rid,related,amount) on conflict(payment_id,invoice_id) do update set amount=finance.payment_allocations.amount+excluded.amount;target:=rid;
   elsif p_action='print' then
    kind:=p_payload->>'document_kind';
    if kind='receipt' then perform 1 from finance.payments where id=rid;else perform 1 from finance.invoices where id=rid and status in ('issued','void');end if;
    if not found then raise exception 'This document cannot be printed.';end if;target:=rid;
    insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at) values(actor,'print',case when kind='receipt' then 'finance.payments' else 'finance.invoices' end,rid::text,'{}',now());
   else
    perform security.require_role(array['billing']);
    if p_action='create_invoice' then
     target:=gen_random_uuid();insert into finance.invoices(id,encounter_id,invoice_number,status,created_by) values(target,(p_payload->>'encounter_id')::uuid,'INV-'||upper(replace(target::text,'-','')),'draft',actor);
    elsif p_action='add_charge' then
     related:=(p_payload->>'invoice_id')::uuid;
     select * into existing from finance.invoices where id=related and status='draft' for update;if not found then raise exception 'Choose a draft invoice.';end if;
     select * into rec from finance.unbilled_charges where id=rid;
     if not found or rec.encounter_id<>existing.encounter_id then raise exception 'This charge is already billed or belongs to another encounter.';end if;
     insert into finance.invoice_items(invoice_id,service_id,order_item_id,bed_allocation_id,charge_date,description,quantity,unit_price,discount,tax) values(related,rec.service_id,rec.order_item_id,rec.bed_allocation_id,rec.charge_date,rec.description,rec.quantity,rec.unit_price,0,0) returning id into target;
    elsif p_action='set_discount' then
     select invoice_id into related from finance.invoice_items where id=rid;perform 1 from finance.invoices where id=related and status='draft' for update;if not found then raise exception 'Discounts can only change on a draft invoice.';end if;
     update finance.invoice_items set discount=(p_payload->>'discount')::numeric where id=rid returning id into target;
    elsif p_action in ('issue_invoice','void_invoice') then
     select e.patient_id into patient_key from finance.invoices inv join patient.encounters e on e.id=inv.encounter_id where inv.id=rid;
     perform 1 from patient.patients where id=patient_key for update;
     select * into existing from finance.invoices where id=rid for update;
     if p_action='void_invoice' then
      perform security.required_text(p_payload,'reason');if existing.status<>'issued' then raise exception 'Only issued invoices can be voided.';end if;
      if exists(select 1 from finance.payment_allocations where invoice_id=rid) then raise exception 'This invoice has payments. Refunds and payment reversal are outside this phase.';end if;
      update finance.invoices set status='void' where id=rid returning id into target;
     else
      if existing.status<>'draft' or not exists(select 1 from finance.invoice_items where invoice_id=rid) then raise exception 'Add charges to a draft invoice before issuing it.';end if;
      update finance.invoices set status='issued',issued_at=now(),issued_by=actor where id=rid returning id into target;
      select coalesce(sum(round(quantity*unit_price,2)-discount+tax),0) into total from finance.invoice_items where invoice_id=rid;
      for rec in select * from finance.payments where patient_id=patient_key order by paid_at,id for update loop
       select rec.amount-coalesce(sum(a.amount),0) into available from finance.payment_allocations a where a.payment_id=rec.id;
       amount:=least(total,available);
       if amount>0 then insert into finance.payment_allocations(payment_id,invoice_id,amount) values(rec.id,rid,amount);total:=total-amount;end if;
       exit when total<=0;
      end loop;
     end if;
    else raise exception 'Unknown finance action.';end if;
   end if;
  elsif p_schema='common' then
   if p_action='attach_document' then
    related:=(p_payload->>'encounter_id')::uuid;
    if not security.can_clinical(related) then raise exception 'This visit is outside your clinical assignment.';end if;
    kind:=security.required_text(p_payload,'document_type');
    if kind not in ('lab_report','consent','referral','discharge_summary','other') then raise exception 'Unsupported document type.';end if;
    if split_part(p_payload->>'file_path','/',1)<>related::text then raise exception 'The file must belong to this encounter.';end if;
    insert into common.patient_documents(encounter_id,document_type,file_path,uploaded_by) values(related,kind,security.required_text(p_payload,'file_path'),actor) returning id into target;
   elsif p_action='send_staff_message' then
    related:=(p_payload->>'recipient_id')::uuid;if not exists(select 1 from security.profiles where id=related and status='active') then raise exception 'Choose an active recipient.';end if;
    insert into common.staff_messages(sender_id,recipient_id,message) values(actor,related,security.required_text(p_payload,'message')) returning id into target;
    insert into common.notifications(user_id,type,message,created_at) values(related,'staff_message','You have a new staff message.',now());
   elsif p_action='read_message' then update common.staff_messages set read_at=coalesce(read_at,now()) where id=rid and recipient_id=actor returning id into target;
   elsif p_action='read_notification' then update common.notifications set read_at=coalesce(read_at,now()) where id=rid and user_id=actor returning id into target;
   elsif p_action='acknowledge_notification' then update common.notifications set read_at=coalesce(read_at,now()),acknowledged_at=coalesce(acknowledged_at,now()) where id=rid and user_id=actor returning id into target;
   elsif p_action='review_result' then
    perform security.require_role(array['doctor']);select o.encounter_id into related from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id where r.id=rid and r.status in ('released','amended');
    if not security.can_clinical(related) then raise exception 'This report is outside your assignment.';end if;
    insert into common.diagnostic_reviews(lab_result_id,reviewed_by,action,reviewed_at,followup_owner_id) values(rid,actor,security.required_text(p_payload,'action'),now(),nullif(p_payload->>'followup_owner_id','')::uuid) returning id into target;
   else raise exception 'Unknown common action.';end if;

  else raise exception 'Unknown schema.';end if;
  if target is null then raise exception 'The record changed or is no longer eligible. Refresh and try again.';end if;
  result:=jsonb_build_object('id',target);
  insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at) values(actor,'command',p_schema,request_key,jsonb_build_object('fingerprint',fingerprint,'action',p_action,'reason',case when p_schema in ('security','hospital','finance') then reason else null end,'result',result),now());
  return result;
 end;
$$;
commit;
