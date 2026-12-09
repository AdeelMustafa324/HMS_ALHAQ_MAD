-- Synthetic staff accounts exercise the ward-to-discharge workflow under RLS.
begin;
insert into auth.users(id)
select ('81000000-0000-4000-8000-00000000000'||n)::uuid from generate_series(1,6) n;
insert into public.staff_profiles(id,username,full_name,role)
select ('81000000-0000-4000-8000-00000000000'||n)::uuid,'test_'||role,'Synthetic '||role,role
from unnest(array['admin','head_nurse','nurse','medical_officer','consultant','receptionist']) with ordinality as staff(role,n);
insert into public.departments(id,name) values('82000000-0000-4000-8000-000000000001','Synthetic department');
insert into public.doctors(id,staff_profile_id,department_id,full_name,category,specialization)
values('83000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000004',
  '82000000-0000-4000-8000-000000000001','Test MO','Medical Officer','Test');
insert into public.doctors(id,staff_profile_id,department_id,full_name,category,specialization)
values('83000000-0000-4000-8000-000000000002','81000000-0000-4000-8000-000000000005',
  '82000000-0000-4000-8000-000000000001','Test consultant','Consultant','Test');
set local role authenticated;
do $$
declare
  staff_prefix constant text:='81000000-0000-4000-8000-00000000000';
  ward uuid; bed uuid; visit uuid; req uuid; lab uuid; bill uuid; prescription uuid; medication uuid;
begin
  perform set_config('request.jwt.claim.sub',staff_prefix||'1',true);
  ward:=public.admin_create_ward_with_capacity('{"name":"Synthetic ward","ward_type":"General","bed_count":3,"daily_bed_fee":100}');
  select b.id into strict bed from public.beds b join public.rooms r on r.id=b.room_id where r.ward_id=ward and b.bed_number='B01';
  begin
    update public.wards set ward_type='Room Ward' where id=ward;
    raise exception 'Invalid ward conversion accepted';
  exception when raise_exception then if sqlerrm not like 'Existing rooms%' then raise; end if; end;
  insert into public.clinical_staff_assignments(staff_profile_id,assignment_role,ward_id)
  values((staff_prefix||'2')::uuid,'head_nurse',ward);
  insert into public.clinical_staff_assignments(staff_profile_id,assignment_role,ward_id,reporting_head_nurse_id,bed_range_start_id,bed_range_end_id)
  values((staff_prefix||'3')::uuid,'nurse',ward,(staff_prefix||'2')::uuid,bed,bed);
  insert into public.clinical_staff_assignments(staff_profile_id,assignment_role,department_id,doctor_id)
  values((staff_prefix||'4')::uuid,'medical_officer','82000000-0000-4000-8000-000000000001','83000000-0000-4000-8000-000000000001');
  perform set_config('request.jwt.claim.sub',staff_prefix||'6',true);
  visit:=(public.register_patient_encounter('synthetic-inpatient-visit',
    '{"full_name":"Synthetic stay","guardian_name":"Test","guardian_relation":"father","city":"Test","address":"Test","gender":"other"}',
    'inpatient','Test','83000000-0000-4000-8000-000000000001',bed)->>'encounter_id')::uuid;
  perform set_config('request.jwt.claim.sub',staff_prefix||'3',true);
  perform public.record_nursing_note(visit,'Synthetic observation');
  perform public.record_nursing_fluid_entry(visit,'input','Test',10,null);
  perform set_config('request.jwt.claim.sub',staff_prefix||'2',true);
  select id into strict lab from public.lab_tests where code='cbc';
  req:=public.create_clinical_order_request(visit,'lab_test',null,lab,'{}','Synthetic order');
  perform set_config('request.jwt.claim.sub',staff_prefix||'4',true);
  perform public.review_clinical_order_request(req,true,'Synthetic review');
  if not exists(select from public.clinical_order_requests where id=req and created_lab_order_id is not null)
    then raise exception 'Prescriber approval failed to create lab order'; end if;
  perform set_config('request.jwt.claim.sub',staff_prefix||'5',true);
  if exists(select from public.nursing_notes where encounter_id=visit)
    then raise exception 'Unassigned consultant could see nursing chart'; end if;
  perform set_config('request.jwt.claim.sub',staff_prefix||'6',true);
  update public.admissions set status='discharged',discharged_at=now() where encounter_id=visit;
  select id into strict bill from public.invoices where encounter_id=visit and total=100;
  perform public.settle_invoice(bill,'synthetic-discharge-payment','payment',100,'cash');
  if not exists(select from public.cashier_invoices where id=bill and balance=0 and status='paid')
    then raise exception 'Discharge bill did not settle'; end if;
  perform set_config('request.jwt.claim.sub',staff_prefix||'1',true);
  insert into public.fee_schedules(id,fee_code,service_name,amount,effective_from)
  values('84000000-0000-4000-8000-000000000001','test_service','Synthetic service',80,current_date-1);
  insert into public.procedure_checklists(id,code,procedure_name,fee_schedule_id)
  values('85000000-0000-4000-8000-000000000001','test_procedure','Synthetic procedure','84000000-0000-4000-8000-000000000001');
  insert into public.procedure_cases(encounter_id,checklist_id,procedure_name,status)
  values(visit,'85000000-0000-4000-8000-000000000001','Synthetic procedure','completed');
  insert into public.consultant_encounter_decisions(encounter_id,doctor_id,fee_schedule_id,routing_decision)
  values(visit,'83000000-0000-4000-8000-000000000001','84000000-0000-4000-8000-000000000001','discharge');
  update public.consultant_encounter_decisions set fee_waived=false where encounter_id=visit;
  if (select count(*) from public.invoice_items where fee_schedule_id='84000000-0000-4000-8000-000000000001'
    and line_total=80 and num_nonnulls(procedure_case_id,consultation_id)=1)<>2
  then raise exception 'Missing or duplicated procedure/consultation invoice'; end if;
  perform set_config('request.jwt.claim.sub',staff_prefix||'3',true);
  if public.is_clinical_staff_assigned_encounter(visit) then raise exception 'Discharged visit still assigned'; end if;
  perform set_config('request.jwt.claim.sub',staff_prefix||'6',true);
  visit:=(public.register_patient_encounter('synthetic-consultant-visit',
    '{"full_name":"Second synthetic stay","guardian_name":"Test","guardian_relation":"father","city":"Test","address":"Test","gender":"other"}',
    'inpatient','Test','83000000-0000-4000-8000-000000000002',bed)->>'encounter_id')::uuid;
  perform set_config('request.jwt.claim.sub',staff_prefix||'5',true);
  perform public.save_consultation(visit,'{"blood_pressure":"synthetic","pulse_rate":1,"temperature":1,"weight_kg":1}',
    '{"clinical_examination":"Synthetic","provisional_diagnosis":"Synthetic","treatment_plan":"Synthetic"}');
  prescription:=public.save_consultant_prescription(visit,
    '[{"medicine_name":"Synthetic","strength_dose":"Test","frequency":"Test","route":"Test","duration":"Test"}]');
  select id into strict medication from public.prescription_items where prescription_id=prescription;
  perform set_config('request.jwt.claim.sub',staff_prefix||'3',true);
  perform public.record_medication_administration(visit,medication,'administered','Synthetic dose','Test');
  if not exists(select from public.medication_administrations where encounter_id=visit and recorded_by=auth.uid())
    then raise exception 'Medication administration not persisted'; end if;
end;
$$;
rollback;
