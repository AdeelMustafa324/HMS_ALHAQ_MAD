begin;

-- Preserve the current global sequence and existing token numbers.
create or replace function public.assign_encounter_token()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  digits text;
begin
  if new.token_number is null and new.encounter_type in ('opd', 'emergency') then
    digits := nextval('public.encounter_token_seq')::text;
    new.token_number := 'T-' || lpad(digits, greatest(4, length(digits)), '0');
  end if;
  return new;
end;
$$;

alter table public.encounters add column registration_key text;
create unique index encounters_registration_key_idx
  on public.encounters(receptionist_id, registration_key) where registration_key is not null;

create function public.register_patient_encounter(
  request_key text, patient_details jsonb, visit_type text, complaint text,
  assigned_doctor uuid, selected_bed uuid
) returns jsonb language plpgsql security invoker set search_path = ''
as $$
declare
  staff_id uuid := auth.uid();
  visit public.encounters%rowtype;
  patient public.patients%rowtype;
  previous_registration boolean;
begin
  if public.current_staff_role() is null or public.current_staff_role() not in ('admin', 'receptionist') then
    raise exception 'An active receptionist or administrator is required' using errcode = '42501';
  end if;
  if request_key is null or length(request_key) not between 16 and 128 then
    raise exception 'A registration request key is required';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(staff_id::text || request_key, 0));
  select * into visit from public.encounters
    where receptionist_id = staff_id and registration_key = request_key;
  previous_registration := found;
  if previous_registration then
    select * into strict patient from public.patients where id = visit.patient_id;
  else
    if visit_type not in ('opd', 'inpatient') or
        ((visit_type = 'inpatient') <> (selected_bed is not null)) then
      raise exception 'Select an available bed for inpatient registration only';
    end if;
    insert into public.patients (full_name, guardian_name, guardian_relation, national_id,
      phone, gender, city, address, created_by)
    values (patient_details->>'full_name', patient_details->>'guardian_name',
      patient_details->>'guardian_relation', patient_details->>'national_id',
      patient_details->>'phone', patient_details->>'gender', patient_details->>'city',
      patient_details->>'address', staff_id)
    returning * into patient;
    insert into public.encounters (patient_id, receptionist_id, doctor_id, encounter_type,
      chief_complaint, registration_key, status)
    values (patient.id, staff_id, assigned_doctor, visit_type, complaint, request_key,
      case when visit_type = 'inpatient' then 'admitted' else 'waiting' end)
    returning * into visit;
    if visit_type = 'inpatient' then
      insert into public.admissions (encounter_id, patient_id, bed_id, admission_reason, admitted_by)
      values (visit.id, patient.id, selected_bed, complaint, staff_id);
    end if;
  end if;
  return jsonb_build_object('patient_id', patient.id, 'medical_record_number',
    patient.medical_record_number, 'patient_name', patient.full_name, 'encounter_id', visit.id,
    'token_number', visit.token_number, 'encounter_type', visit.encounter_type,
    'previous_registration', previous_registration);
end;
$$;
revoke all on function public.register_patient_encounter(text,jsonb,text,text,uuid,uuid) from public, anon;
grant execute on function public.register_patient_encounter(text,jsonb,text,text,uuid,uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
