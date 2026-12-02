-- Assignment-scoped inpatient charting and prescriber-reviewed clinical requests.

alter table public.rooms
  add column if not exists wing text;

alter table public.prescription_items
  add column if not exists replaced_by_item_id uuid
    references public.prescription_items(id) on delete restrict;

alter table public.lab_orders
  drop constraint if exists lab_orders_encounter_test_unique;
create unique index lab_orders_active_encounter_test_unique
  on public.lab_orders(encounter_id, lab_test_id)
  where status <> 'cancelled';

create table public.nursing_vitals (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  blood_pressure text,
  pulse_rate numeric
    check (pulse_rate > 0 and pulse_rate < 'Infinity'::numeric),
  temperature numeric
    check (temperature > 0 and temperature < 'Infinity'::numeric),
  weight_kg numeric
    check (weight_kg > 0 and weight_kg < 'Infinity'::numeric),
  recorded_by uuid not null references public.staff_profiles(id),
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint nursing_vitals_has_measurement check (
    nullif(trim(blood_pressure), '') is not null
    or pulse_rate is not null
    or temperature is not null
    or weight_kg is not null
  )
);

create table public.nursing_notes (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  note text not null check (length(trim(note)) between 1 and 4000),
  recorded_by uuid not null references public.staff_profiles(id),
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table public.nursing_fluid_entries (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  flow_type text not null check (flow_type in ('input', 'output')),
  fluid_name text not null check (length(trim(fluid_name)) between 1 and 120),
  volume_ml numeric(10, 2) not null check (
    volume_ml > 0 and volume_ml < 'Infinity'::numeric
  ),
  notes text check (notes is null or length(notes) <= 1000),
  recorded_by uuid not null references public.staff_profiles(id),
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table public.medication_administrations (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  prescription_item_id uuid not null
    references public.prescription_items(id) on delete restrict,
  administration_status text not null
    check (administration_status in ('administered', 'refused', 'held', 'unavailable')),
  dose_given text check (dose_given is null or length(dose_given) <= 120),
  notes text,
  administered_at timestamptz,
  recorded_by uuid not null references public.staff_profiles(id),
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint medication_administration_timestamp check (
    (administration_status = 'administered' and administered_at is not null)
    or (administration_status <> 'administered' and administered_at is null)
  ),
  constraint medication_administration_reason check (
    administration_status = 'administered'
    or nullif(trim(notes), '') is not null
  ),
  constraint medication_administration_dose check (
    administration_status <> 'administered'
    or nullif(trim(dose_given), '') is not null
  )
);

create table public.clinical_order_requests (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  request_type text not null
    check (request_type in ('medication_change', 'lab_test')),
  prescription_item_id uuid
    references public.prescription_items(id) on delete restrict,
  lab_test_id uuid references public.lab_tests(id) on delete restrict,
  request_data jsonb not null default '{}'::jsonb
    check (jsonb_typeof(request_data) = 'object'),
  reason text not null check (length(trim(reason)) between 1 and 2000),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  requested_by uuid not null references public.staff_profiles(id),
  reviewed_by uuid references public.staff_profiles(id),
  reviewed_at timestamptz,
  decision_notes text,
  created_prescription_item_id uuid
    references public.prescription_items(id) on delete set null,
  created_lab_order_id uuid
    references public.lab_orders(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint clinical_request_target check (
    (request_type = 'medication_change'
      and prescription_item_id is not null and lab_test_id is null)
    or (request_type = 'lab_test'
      and prescription_item_id is null and lab_test_id is not null)
  ),
  constraint clinical_request_review_state check (
    (status = 'pending' and reviewed_by is null and reviewed_at is null)
    or (status <> 'pending' and reviewed_by is not null and reviewed_at is not null)
  )
);

create index nursing_vitals_encounter_time_idx
  on public.nursing_vitals(encounter_id, recorded_at desc);
create index nursing_notes_encounter_time_idx
  on public.nursing_notes(encounter_id, recorded_at desc);
create index nursing_fluid_entries_encounter_time_idx
  on public.nursing_fluid_entries(encounter_id, recorded_at desc);
create index medication_administrations_encounter_time_idx
  on public.medication_administrations(encounter_id, recorded_at desc);
create index clinical_order_requests_encounter_status_idx
  on public.clinical_order_requests(encounter_id, status, created_at desc);

alter table public.nursing_vitals enable row level security;
alter table public.nursing_notes enable row level security;
alter table public.nursing_fluid_entries enable row level security;
alter table public.medication_administrations enable row level security;
alter table public.clinical_order_requests enable row level security;

create or replace function public.is_clinical_staff_assigned_encounter(
  target_encounter uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.encounters as e
    join public.admissions as a
      on a.encounter_id = e.id
      and a.patient_id = e.patient_id
      and a.status = 'admitted'
    join public.beds as b on b.id = a.bed_id
    join public.rooms as r on r.id = b.room_id
    where e.id = target_encounter
      and public.is_active_staff()
      and (
        (
          public.current_staff_role() in ('nurse', 'head_nurse')
          and exists (
            select 1
            from public.clinical_staff_assignments as assignment
            where assignment.staff_profile_id = (select auth.uid())
              and assignment.assignment_role = public.current_staff_role()
              and assignment.is_active
              and assignment.ward_id = r.ward_id
              and (
                assignment.wing is null
                or lower(assignment.wing) = lower(coalesce(r.wing, ''))
              )
              and (assignment.room_id is null or assignment.room_id = r.id)
              and (assignment.bed_id is null or assignment.bed_id = b.id)
          )
        )
        or (
          public.current_staff_role() = 'medical_officer'
          and exists (
            select 1
            from public.clinical_staff_assignments as assignment
            join public.doctors as assigned_doctor
              on assigned_doctor.id = assignment.doctor_id
            join public.doctors as encounter_doctor
              on encounter_doctor.id = e.doctor_id
            where assignment.staff_profile_id = (select auth.uid())
              and assignment.assignment_role = 'medical_officer'
              and assignment.is_active
              and assigned_doctor.status = 'active'
              and assigned_doctor.department_id = assignment.department_id
              and encounter_doctor.department_id = assignment.department_id
              and (
                assignment.doctor_id is null
                or assignment.doctor_id = e.doctor_id
              )
          )
        )
      )
  )
$$;

create or replace function public.current_clinical_prescriber_doctor_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when public.current_staff_role() = 'consultant'
      then public.current_doctor_id()
    when public.current_staff_role() = 'medical_officer'
      then (
        select assignment.doctor_id
        from public.clinical_staff_assignments as assignment
        join public.doctors as doctor on doctor.id = assignment.doctor_id
        where assignment.staff_profile_id = (select auth.uid())
          and assignment.assignment_role = 'medical_officer'
          and assignment.is_active
          and doctor.status = 'active'
          and assignment.department_id = doctor.department_id
        limit 1
      )
    else null
  end
$$;

create policy "assigned clinicians read nursing vitals"
  on public.nursing_vitals for select to authenticated
  using (
    public.is_admin()
    or public.is_clinical_staff_assigned_encounter(encounter_id)
    or public.is_assigned_consultant(encounter_id)
  );
create policy "assigned clinicians read nursing notes"
  on public.nursing_notes for select to authenticated
  using (
    public.is_admin()
    or public.is_clinical_staff_assigned_encounter(encounter_id)
    or public.is_assigned_consultant(encounter_id)
  );
create policy "assigned clinicians read nursing fluid entries"
  on public.nursing_fluid_entries for select to authenticated
  using (
    public.is_admin()
    or public.is_clinical_staff_assigned_encounter(encounter_id)
    or public.is_assigned_consultant(encounter_id)
  );
create policy "assigned clinicians read medication administrations"
  on public.medication_administrations for select to authenticated
  using (
    public.is_admin()
    or public.is_clinical_staff_assigned_encounter(encounter_id)
    or public.is_assigned_consultant(encounter_id)
  );
create policy "assigned clinicians read clinical order requests"
  on public.clinical_order_requests for select to authenticated
  using (
    public.is_admin()
    or public.is_clinical_staff_assigned_encounter(encounter_id)
    or public.is_assigned_consultant(encounter_id)
  );

grant select on public.nursing_vitals,
  public.nursing_notes,
  public.nursing_fluid_entries,
  public.medication_administrations,
  public.clinical_order_requests to authenticated;

create or replace function public.list_clinical_staff_encounters()
returns table (
  encounter_id uuid,
  patient_id uuid,
  patient_name text,
  medical_record_number text,
  encounter_type text,
  encounter_status text,
  chief_complaint text,
  admitted_at timestamptz,
  ward_name text,
  wing text,
  room_number text,
  bed_number text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if public.current_staff_role() not in ('nurse', 'head_nurse', 'medical_officer') then
    raise exception 'An active clinical staff account is required';
  end if;

  return query
  select e.id,
    e.patient_id,
    p.full_name,
    p.medical_record_number,
    e.encounter_type,
    e.status,
    e.chief_complaint,
    a.admitted_at,
    w.name,
    r.wing,
    r.room_number,
    b.bed_number
  from public.encounters as e
  join public.patients as p on p.id = e.patient_id
  join public.admissions as a
    on a.encounter_id = e.id
    and a.patient_id = e.patient_id
    and a.status = 'admitted'
  join public.beds as b on b.id = a.bed_id
  join public.rooms as r on r.id = b.room_id
  left join public.wards as w on w.id = r.ward_id
  where public.is_clinical_staff_assigned_encounter(e.id)
  order by a.admitted_at, e.id;
end
$$;

create or replace function public.load_clinical_encounter_workflow(
  target_encounter uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result jsonb;
begin
  if not (
    public.is_clinical_staff_assigned_encounter(target_encounter)
    or public.is_assigned_consultant(target_encounter)
  ) then
    raise exception 'This encounter is outside your clinical assignment';
  end if;

  select jsonb_build_object(
    'encounter', jsonb_build_object(
      'id', e.id,
      'patient_id', e.patient_id,
      'encounter_type', e.encounter_type,
      'status', e.status,
      'chief_complaint', e.chief_complaint
    ),
    'patient', jsonb_build_object(
      'full_name', p.full_name,
      'medical_record_number', p.medical_record_number,
      'gender', p.gender,
      'phone', p.phone
    ),
    'location', jsonb_build_object(
      'admitted_at', a.admitted_at,
      'ward', w.name,
      'wing', r.wing,
      'room', r.room_number,
      'bed', b.bed_number
    ),
    'vitals', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', nv.id,
        'blood_pressure', nv.blood_pressure,
        'pulse_rate', nv.pulse_rate,
        'temperature', nv.temperature,
        'weight_kg', nv.weight_kg,
        'recorded_at', nv.recorded_at,
        'recorded_by', sp.full_name
      ) order by nv.recorded_at desc)
      from public.nursing_vitals as nv
      join public.staff_profiles as sp on sp.id = nv.recorded_by
      where nv.encounter_id = e.id
    ), '[]'::jsonb),
    'notes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', nn.id,
        'note', nn.note,
        'recorded_at', nn.recorded_at,
        'recorded_by', sp.full_name
      ) order by nn.recorded_at desc)
      from public.nursing_notes as nn
      join public.staff_profiles as sp on sp.id = nn.recorded_by
      where nn.encounter_id = e.id
    ), '[]'::jsonb),
    'fluids', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fe.id,
        'flow_type', fe.flow_type,
        'fluid_name', fe.fluid_name,
        'volume_ml', fe.volume_ml,
        'notes', fe.notes,
        'recorded_at', fe.recorded_at,
        'recorded_by', sp.full_name
      ) order by fe.recorded_at desc)
      from public.nursing_fluid_entries as fe
      join public.staff_profiles as sp on sp.id = fe.recorded_by
      where fe.encounter_id = e.id
    ), '[]'::jsonb),
    'medications', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', pi.id,
        'medicine_name', pi.medicine_name,
        'strength_dose', pi.strength_dose,
        'frequency', pi.frequency,
        'route', pi.route,
        'duration', pi.duration,
        'instructions', pi.instructions,
        'administrations', coalesce((
          select jsonb_agg(jsonb_build_object(
            'administration_status', ma.administration_status,
            'dose_given', ma.dose_given,
            'notes', ma.notes,
            'administered_at', ma.administered_at,
            'recorded_at', ma.recorded_at,
            'recorded_by', administrator.full_name
          ) order by ma.recorded_at desc)
          from public.medication_administrations as ma
          join public.staff_profiles as administrator
            on administrator.id = ma.recorded_by
          where ma.prescription_item_id = pi.id
        ), '[]'::jsonb)
      ) order by pr.issued_at desc, pi.created_at)
      from public.prescriptions as pr
      join public.prescription_items as pi on pi.prescription_id = pr.id
      where pr.encounter_id = e.id
        and pi.replaced_by_item_id is null
    ), '[]'::jsonb),
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', request.id,
        'request_type', request.request_type,
        'prescription_item_id', request.prescription_item_id,
        'lab_test_id', request.lab_test_id,
        'request_data', request.request_data,
        'reason', request.reason,
        'status', request.status,
        'requested_by', requester.full_name,
        'reviewed_by', reviewer.full_name,
        'reviewed_at', request.reviewed_at,
        'decision_notes', request.decision_notes,
        'created_at', request.created_at
      ) order by request.created_at desc)
      from public.clinical_order_requests as request
      join public.staff_profiles as requester on requester.id = request.requested_by
      left join public.staff_profiles as reviewer on reviewer.id = request.reviewed_by
      where request.encounter_id = e.id
    ), '[]'::jsonb)
  )
  into result
  from public.encounters as e
  join public.patients as p on p.id = e.patient_id
  join public.admissions as a
    on a.encounter_id = e.id
    and a.patient_id = e.patient_id
    and a.status = 'admitted'
  join public.beds as b on b.id = a.bed_id
  join public.rooms as r on r.id = b.room_id
  left join public.wards as w on w.id = r.ward_id
  where e.id = target_encounter;

  if result is null then
    raise exception 'The active inpatient encounter could not be loaded';
  end if;
  return result;
end
$$;

create or replace function public.record_nursing_vitals(
  target_encounter uuid,
  blood_pressure_value text,
  pulse_rate_value numeric,
  temperature_value numeric,
  weight_kg_value numeric
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted_id uuid;
begin
  if public.current_staff_role() not in ('nurse', 'head_nurse')
      or not public.is_clinical_staff_assigned_encounter(target_encounter) then
    raise exception 'Only assigned nursing staff can record inpatient vitals';
  end if;
  insert into public.nursing_vitals (
    encounter_id, blood_pressure, pulse_rate, temperature, weight_kg, recorded_by
  ) values (
    target_encounter, nullif(trim(blood_pressure_value), ''),
    pulse_rate_value, temperature_value, weight_kg_value, (select auth.uid())
  )
  returning id into inserted_id;
  return inserted_id;
end
$$;

create or replace function public.record_nursing_note(
  target_encounter uuid,
  note_value text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted_id uuid;
begin
  if public.current_staff_role() not in ('nurse', 'head_nurse')
      or not public.is_clinical_staff_assigned_encounter(target_encounter) then
    raise exception 'Only assigned nursing staff can record inpatient notes';
  end if;
  insert into public.nursing_notes (encounter_id, note, recorded_by)
  values (target_encounter, note_value, (select auth.uid()))
  returning id into inserted_id;
  return inserted_id;
end
$$;

create or replace function public.record_nursing_fluid_entry(
  target_encounter uuid,
  flow_type_value text,
  fluid_name_value text,
  volume_ml_value numeric,
  notes_value text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted_id uuid;
begin
  if public.current_staff_role() not in ('nurse', 'head_nurse')
      or not public.is_clinical_staff_assigned_encounter(target_encounter) then
    raise exception 'Only assigned nursing staff can record inpatient fluid entries';
  end if;
  insert into public.nursing_fluid_entries (
    encounter_id, flow_type, fluid_name, volume_ml, notes, recorded_by
  ) values (
    target_encounter, flow_type_value, fluid_name_value, volume_ml_value,
    nullif(trim(notes_value), ''), (select auth.uid())
  )
  returning id into inserted_id;
  return inserted_id;
end
$$;

create or replace function public.record_medication_administration(
  target_encounter uuid,
  target_prescription_item uuid,
  status_value text,
  dose_given_value text,
  notes_value text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted_id uuid;
begin
  if public.current_staff_role() not in ('nurse', 'head_nurse')
      or not public.is_clinical_staff_assigned_encounter(target_encounter) then
    raise exception 'Only assigned nursing staff can record medication administration';
  end if;
  if not exists (
    select 1
    from public.prescription_items as item
    join public.prescriptions as prescription
      on prescription.id = item.prescription_id
    where item.id = target_prescription_item
      and item.replaced_by_item_id is null
      and prescription.encounter_id = target_encounter
  ) then
    raise exception 'Medication must be part of an active prescription for this encounter';
  end if;

  insert into public.medication_administrations (
    encounter_id, prescription_item_id, administration_status, dose_given,
    notes, administered_at, recorded_by
  ) values (
    target_encounter, target_prescription_item, status_value,
    nullif(trim(dose_given_value), ''), nullif(trim(notes_value), ''),
    case when status_value = 'administered' then now() else null end,
    (select auth.uid())
  )
  returning id into inserted_id;
  return inserted_id;
end
$$;

create or replace function public.create_clinical_order_request(
  target_encounter uuid,
  request_type_value text,
  target_prescription_item uuid,
  target_lab_test uuid,
  request_data_value jsonb,
  reason_value text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted_id uuid;
begin
  if public.current_staff_role() <> 'head_nurse'
      or not public.is_clinical_staff_assigned_encounter(target_encounter) then
    raise exception 'Only an assigned Head Nurse can submit clinical order requests';
  end if;
  if request_type_value = 'medication_change' then
    if not exists (
      select 1
      from public.prescription_items as item
      join public.prescriptions as prescription
        on prescription.id = item.prescription_id
      where item.id = target_prescription_item
        and item.replaced_by_item_id is null
        and prescription.encounter_id = target_encounter
    ) then
      raise exception 'Select an active medication prescribed for this encounter';
    end if;
    if nullif(trim(request_data_value ->> 'medicine_name'), '') is null
        or nullif(trim(request_data_value ->> 'strength_dose'), '') is null
        or nullif(trim(request_data_value ->> 'frequency'), '') is null
        or nullif(trim(request_data_value ->> 'route'), '') is null
        or nullif(trim(request_data_value ->> 'duration'), '') is null then
      raise exception 'Provide the proposed medication details for prescriber review';
    end if;
  elsif request_type_value = 'lab_test' then
    if target_lab_test is null or not exists (
      select 1 from public.lab_tests as test
      where test.id = target_lab_test and test.status = 'active'
    ) then
      raise exception 'Select an active laboratory test';
    end if;
  else
    raise exception 'Unsupported clinical order request type';
  end if;

  insert into public.clinical_order_requests (
    encounter_id, request_type, prescription_item_id, lab_test_id,
    request_data, reason, requested_by
  ) values (
    target_encounter, request_type_value, target_prescription_item,
    target_lab_test, coalesce(request_data_value, '{}'::jsonb),
    reason_value, (select auth.uid())
  )
  returning id into inserted_id;
  return inserted_id;
end
$$;

create or replace function public.review_clinical_order_request(
  target_request uuid,
  approve boolean,
  decision_notes_value text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  selected_request public.clinical_order_requests%rowtype;
  ordering_doctor uuid;
  new_prescription uuid;
  new_item uuid;
  existing_lab_order uuid;
begin
  select * into selected_request
  from public.clinical_order_requests
  where id = target_request
  for update;
  if not found or selected_request.status <> 'pending' then
    raise exception 'This clinical request is no longer pending';
  end if;
  if public.current_staff_role() = 'consultant' then
    if not public.is_assigned_consultant(selected_request.encounter_id) then
      raise exception 'This request is outside your assigned patients';
    end if;
  elsif public.current_staff_role() = 'medical_officer' then
    if not public.is_clinical_staff_assigned_encounter(selected_request.encounter_id) then
      raise exception 'This request is outside your assigned department or ward';
    end if;
  else
    raise exception 'Only an assigned Consultant or Medical Officer can review requests';
  end if;
  if not approve and nullif(trim(decision_notes_value), '') is null then
    raise exception 'Provide a reason when rejecting a clinical request';
  end if;

  ordering_doctor := public.current_clinical_prescriber_doctor_id();
  if approve and ordering_doctor is null then
    raise exception 'A linked active doctor profile is required to approve orders';
  end if;

  if approve and selected_request.request_type = 'medication_change' then
    insert into public.prescriptions (encounter_id, doctor_id)
    values (selected_request.encounter_id, ordering_doctor)
    returning id into new_prescription;

    insert into public.prescription_items (
      prescription_id, medicine_name, strength_dose, frequency, route,
      duration, instructions
    ) values (
      new_prescription,
      trim(selected_request.request_data ->> 'medicine_name'),
      trim(selected_request.request_data ->> 'strength_dose'),
      trim(selected_request.request_data ->> 'frequency'),
      trim(selected_request.request_data ->> 'route'),
      trim(selected_request.request_data ->> 'duration'),
      nullif(trim(selected_request.request_data ->> 'instructions'), '')
    )
    returning id into new_item;

    update public.prescription_items
    set replaced_by_item_id = new_item
    where id = selected_request.prescription_item_id
      and replaced_by_item_id is null;
    if not found then
      raise exception 'The original prescription item was already replaced';
    end if;
  elsif approve and selected_request.request_type = 'lab_test' then
    select id into existing_lab_order
    from public.lab_orders
    where encounter_id = selected_request.encounter_id
      and lab_test_id = selected_request.lab_test_id
      and status <> 'cancelled'
    limit 1;
    if existing_lab_order is not null then
      raise exception 'An active or completed order already exists for this test';
    end if;
    insert into public.lab_orders (encounter_id, lab_test_id, ordered_by)
    values (
      selected_request.encounter_id, selected_request.lab_test_id, ordering_doctor
    )
    on conflict (encounter_id, lab_test_id) where status <> 'cancelled'
    do nothing
    returning id into existing_lab_order;
    if existing_lab_order is null then
      raise exception 'An active or completed order already exists for this test';
    end if;
  end if;

  update public.clinical_order_requests
  set status = case when approve then 'approved' else 'rejected' end,
      reviewed_by = (select auth.uid()),
      reviewed_at = now(),
      decision_notes = nullif(trim(decision_notes_value), ''),
      created_prescription_item_id = new_item,
      created_lab_order_id = existing_lab_order
  where id = target_request;
end
$$;

revoke all on function public.is_clinical_staff_assigned_encounter(uuid) from public;
revoke all on function public.current_clinical_prescriber_doctor_id() from public;
revoke all on function public.list_clinical_staff_encounters() from public;
revoke all on function public.load_clinical_encounter_workflow(uuid) from public;
revoke all on function public.record_nursing_vitals(uuid, text, numeric, numeric, numeric) from public;
revoke all on function public.record_nursing_note(uuid, text) from public;
revoke all on function public.record_nursing_fluid_entry(uuid, text, text, numeric, text) from public;
revoke all on function public.record_medication_administration(uuid, uuid, text, text, text) from public;
revoke all on function public.create_clinical_order_request(uuid, text, uuid, uuid, jsonb, text) from public;
revoke all on function public.review_clinical_order_request(uuid, boolean, text) from public;

grant execute on function public.is_clinical_staff_assigned_encounter(uuid) to authenticated;
grant execute on function public.current_clinical_prescriber_doctor_id() to authenticated;
grant execute on function public.list_clinical_staff_encounters() to authenticated;
grant execute on function public.load_clinical_encounter_workflow(uuid) to authenticated;
grant execute on function public.record_nursing_vitals(uuid, text, numeric, numeric, numeric) to authenticated;
grant execute on function public.record_nursing_note(uuid, text) to authenticated;
grant execute on function public.record_nursing_fluid_entry(uuid, text, text, numeric, text) to authenticated;
grant execute on function public.record_medication_administration(uuid, uuid, text, text, text) to authenticated;
grant execute on function public.create_clinical_order_request(uuid, text, uuid, uuid, jsonb, text) to authenticated;
grant execute on function public.review_clinical_order_request(uuid, boolean, text) to authenticated;

comment on table public.nursing_fluid_entries is
  'Append-only inpatient fluid input/output chart; volumes are stored in millilitres.';
comment on table public.medication_administrations is
  'Append-only administration record for an active, prescriber-authored medication item.';
comment on table public.clinical_order_requests is
  'Head Nurse requests; medication changes and lab tests require Consultant or Medical Officer review.';
