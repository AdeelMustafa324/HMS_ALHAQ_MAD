-- Validate new writes without rewriting historical records.
begin;
set local lock_timeout='5s';
select security.command_lock();

-- Service and encounter writes already check their parent. Guard the
-- reverse direction so a department edit cannot strand existing work.
create function hospital.check_department_dependents() returns trigger
language plpgsql set search_path='' as $$
begin
  if (new.status,new.department_type) is not distinct from (old.status,old.department_type)
    then return new; end if;
  if exists (
    select from hospital.services s where s.department_id=new.id and s.status='active'
      and (new.status<>'active' or (s.type='lab' and new.department_type<>'laboratory')
        or (s.type in ('consultation','procedure') and new.department_type<>'clinical'))
  ) then raise exception 'Deactivate incompatible services before changing this department.'; end if;
  if (new.status<>'active' or new.department_type<>'clinical') and exists (
    select from patient.encounters e where e.department_id=new.id and e.status in ('open','admitted')
  ) then raise exception 'This department still has open visits or admissions.'; end if;
  return new;
end;
$$;
create trigger validate_department_dependents after update on hospital.departments
  for each row execute function hospital.check_department_dependents();

create function patient.check_visit_department() returns trigger
language plpgsql set search_path='' as $$
begin
  if not exists (
    select from hospital.departments d where d.id=new.department_id
      and d.status='active' and d.department_type='clinical'
  ) then raise exception 'Choose an active clinical department for this visit.'; end if;
  return new;
end;
$$;
create trigger validate_visit_department before insert or update of department_id on patient.encounters
  for each row execute function patient.check_visit_department();

-- The command dispatcher serializes bookings. Check across all doctors in
-- the same transaction, including appointments outside the caller's view.
create index appointment_patient_time on patient.appointments(patient_id,scheduled_at,end_at)
  where status in ('scheduled','checked_in');
create function patient.check_booking_time() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.status not in ('scheduled','checked_in') then return new; end if;
  if new.end_at <= new.scheduled_at then
    raise exception 'Choose an end time after the start time.';
  end if;
  if exists (
    select from patient.appointments a
    where a.patient_id=new.patient_id and a.id<>new.id
      and a.status in ('scheduled','checked_in')
      and a.scheduled_at<new.end_at and a.end_at>new.scheduled_at
  ) then raise exception 'This patient already has an overlapping appointment.'; end if;
  return new;
end;
$$;
create trigger validate_booking_time before insert or update of patient_id,scheduled_at,end_at,status
  on patient.appointments for each row execute function patient.check_booking_time();

create function clinical.check_observations() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.bp_systolic <= new.bp_diastolic then
    raise exception 'Systolic pressure must be higher than diastolic pressure.';
  end if;
  if new.pain_score not between 0 and 10 then
    raise exception 'Use a pain score from 0 to 10.';
  end if;
  return new;
end;
$$;
create trigger validate_observations before insert or update of bp_systolic,bp_diastolic,pain_score
  on clinical.vital_signs for each row execute function clinical.check_observations();

-- generate_series only includes the advertised last dose when it is an
-- exact interval from the first. Equal timestamps represent a single dose.
create function clinical.check_dose_interval() returns trigger
language plpgsql set search_path='' as $$
begin
  if not isfinite(new.starts_at) or not isfinite(new.ends_at) then
    raise exception 'Enter finite first and last dose times.';
  end if;
  if new.interval_minutes>0 and new.ends_at>new.starts_at and
     mod(extract(epoch from new.ends_at-new.starts_at), new.interval_minutes::numeric*60)<>0 then
    raise exception 'Choose a last dose time that falls on the prescribed interval.';
  end if;
  return new;
end;
$$;
create trigger validate_dose_interval before insert or update of starts_at,ends_at,interval_minutes
  on clinical.medication_schedules for each row execute function clinical.check_dose_interval();

-- A draft may outlive the recipient's appointment as a doctor. Amendments
-- are linked corrections and do not dispatch a new request.
create function clinical.check_consult_recipient() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.note_type='consult_request' and new.previous_note_id is null and not exists (
    select from security.profiles p where p.id=new.recipient_id and p.id<>new.author_id
      and p.status='active' and 'doctor'=any(p.roles)
  ) then raise exception 'Choose another active doctor for this consultation request.'; end if;
  return new;
end;
$$;
create trigger validate_consult_recipient before insert or update of recipient_id,note_type,signed_at
  on clinical.clinical_notes for each row execute function clinical.check_consult_recipient();

revoke all on function hospital.check_department_dependents(),patient.check_visit_department(),
  patient.check_booking_time(),clinical.check_observations(),
  clinical.check_dose_interval(),clinical.check_consult_recipient() from public,anon,authenticated;
commit;
