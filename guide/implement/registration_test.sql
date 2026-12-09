-- Run only on a disposable database after 001-016, as the test database owner.
-- All synthetic fixtures and the transactional sequence restart are rolled back.
begin;
alter sequence public.encounter_token_seq restart with 10000;
insert into auth.users(id) values ('10000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000002');
insert into public.staff_profiles(id, username, full_name, role) values
  ('10000000-0000-4000-8000-000000000001','test_registration_a','Test Reception A','receptionist'),
  ('10000000-0000-4000-8000-000000000002','test_registration_b','Test Reception B','receptionist');
insert into public.rooms(id, room_number, room_type)
values ('20000000-0000-4000-8000-000000000001','test-registration-room','general');
insert into public.beds(id, room_id, bed_number)
values ('30000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','test-1');
insert into public.print_logs(document_type, printed_by) values
  ('test-a','10000000-0000-4000-8000-000000000001'),
  ('test-b','10000000-0000-4000-8000-000000000002');

set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-4000-8000-000000000001';
do $$
declare
  details jsonb := '{"full_name":"Synthetic registration","guardian_name":"Test","guardian_relation":"father",
    "gender":"other","city":"Test","address":"Test"}';
  bed uuid := '30000000-0000-4000-8000-000000000001';
  opd jsonb;
  inpatient jsonb;
  replay jsonb;
  original_count bigint;
begin
  if (select count(*) from public.print_logs where document_type in ('test-a','test-b')) <> 1
    or not exists (select from public.print_logs where document_type = 'test-a') then
    raise exception 'Reception print history scope is incorrect';
  end if;
  opd := public.register_patient_encounter('test-opd-request-key',details,'opd','Test',null,null);
  if opd->>'token_number' is distinct from 'T-10000' or not exists (
    select from public.patients where id = (opd->>'patient_id')::uuid
      and national_id_missing and phone is null and medical_record_number = opd->>'medical_record_number'
  ) then raise exception 'Optional identifiers or token rollover failed'; end if;

  inpatient := public.register_patient_encounter('test-admission-request',details,'inpatient','Test',null,bed);
  replay := public.register_patient_encounter('test-admission-request',details,'inpatient','Test',null,bed);
  if inpatient->>'encounter_id' is distinct from replay->>'encounter_id'
    or replay->>'previous_registration' is distinct from 'true'
    or not exists (select from public.admissions a join public.beds b on b.id = a.bed_id
      join public.encounters e on e.id = a.encounter_id
      where a.patient_id = (inpatient->>'patient_id')::uuid and a.patient_id = e.patient_id
        and a.bed_id = bed and b.status = 'occupied' and e.status = 'admitted') then
    raise exception 'Inpatient admission or retry failed';
  end if;
  select count(*) into original_count from public.patients;
  begin
    perform public.register_patient_encounter('occupied-bed-request',details,'inpatient','Test',null,bed);
    raise exception 'An occupied bed was allocated';
  exception when raise_exception then
    if sqlerrm <> 'Selected bed is not available' then raise; end if;
  end;
  if (select count(*) from public.patients) <> original_count or exists (
    select from public.encounters where registration_key = 'occupied-bed-request'
  ) then raise exception 'Failed admission left partial records'; end if;
  begin
    update public.admissions set patient_id = (opd->>'patient_id')::uuid
    where encounter_id = (inpatient->>'encounter_id')::uuid;
    raise exception 'Wrong-patient admission was accepted';
  exception when foreign_key_violation then null;
  end;
  begin
    perform public.register_patient_encounter('test-invalid-cnic-key',
      details || '{"national_id":"unknown"}','opd','Test',null,null);
    raise exception 'Malformed CNIC was accepted';
  exception when check_violation then null;
  end;
  begin
    perform public.register_patient_encounter('test-invalid-phone-key',
      details || '{"phone":"03001234567"}','opd','Test',null,null);
    raise exception 'Noncanonical mobile was accepted';
  exception when check_violation then null;
  end;
end;
$$;

reset role;
update public.staff_profiles set status = 'disabled'
where id = '10000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
begin
  if exists (select from public.print_logs where document_type = 'test-a') then
    raise exception 'Disabled staff can read print history';
  end if;
  begin
    perform public.register_patient_encounter('test-disabled-request','{}','opd','Test',null,null);
    raise exception 'Disabled staff can register patients';
  exception when insufficient_privilege then null;
  end;
end;
$$;
reset role;
do $$
declare
  visit uuid;
begin
  select id into strict visit from public.encounters where registration_key = 'test-opd-request-key';
  insert into public.triage_vitals(encounter_id, blood_pressure, pulse_rate, temperature, weight_kg, recorded_by)
  values (visit,'synthetic',1,1,1,'10000000-0000-4000-8000-000000000001');
  begin
    delete from public.encounters where id = visit;
    raise exception 'Visit with clinical history was deleted';
  exception when restrict_violation or foreign_key_violation then null;
  end;
end;
$$;
rollback;
