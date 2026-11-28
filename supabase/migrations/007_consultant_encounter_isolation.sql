-- Limit consultant clinical access to the doctor linked to the active staff account.
create or replace function public.current_doctor_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select d.id
  from public.doctors as d
  join public.staff_profiles as sp on sp.id = d.staff_profile_id
  where d.staff_profile_id = (select auth.uid())
    and d.status = 'active'
    and sp.role = 'consultant'
    and sp.status = 'active'
$$;

revoke all on function public.current_doctor_id() from public;
grant execute on function public.current_doctor_id() to authenticated;

create or replace function public.is_assigned_consultant(target_encounter uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_staff_role() = 'consultant'
    and public.current_doctor_id() is not null
    and exists (
      select 1
      from public.encounters as e
      where e.id = target_encounter
        and e.doctor_id = public.current_doctor_id()
    )
$$;

revoke all on function public.is_assigned_consultant(uuid) from public;
grant execute on function public.is_assigned_consultant(uuid) to authenticated;

create or replace function public.is_assigned_patient(target_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_staff_role() = 'consultant'
    and public.current_doctor_id() is not null
    and exists (
      select 1
      from public.encounters as e
      where e.patient_id = target_patient
        and e.doctor_id = public.current_doctor_id()
    )
$$;

revoke all on function public.is_assigned_patient(uuid) from public;
grant execute on function public.is_assigned_patient(uuid) to authenticated;

-- Recreate these policies so earlier permissive policies cannot broaden access.
drop policy if exists "encounters accessible to assigned roles" on public.encounters;
create policy "encounters accessible to assigned roles"
  on public.encounters for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or public.is_assigned_consultant(id)
  );

drop policy if exists "authorized staff update encounters" on public.encounters;
create policy "authorized staff update encounters"
  on public.encounters for update to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or public.is_assigned_consultant(id)
  )
  with check (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or public.is_assigned_consultant(id)
  );

drop policy if exists "authorized staff read triage" on public.triage_vitals;
create policy "authorized staff read triage"
  on public.triage_vitals for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or public.is_assigned_consultant(encounter_id)
  );

drop policy if exists "receptionists record triage" on public.triage_vitals;
create policy "staff record triage for authorized encounters"
  on public.triage_vitals for insert to authenticated
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist'
      and recorded_by = (select auth.uid()))
    or (public.is_assigned_consultant(encounter_id)
      and recorded_by = (select auth.uid()))
  );

drop policy if exists "authorized staff update triage" on public.triage_vitals;
create policy "authorized staff update triage"
  on public.triage_vitals for update to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or public.is_assigned_consultant(encounter_id)
  )
  with check (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or public.is_assigned_consultant(encounter_id)
  );

drop policy if exists "assigned clinicians read consultation notes" on public.consultation_notes;
create policy "assigned clinicians read consultation notes"
  on public.consultation_notes for select to authenticated
  using (public.is_admin() or public.is_assigned_consultant(encounter_id));

drop policy if exists "assigned clinicians manage consultation notes" on public.consultation_notes;
create policy "assigned clinicians manage consultation notes"
  on public.consultation_notes for all to authenticated
  using (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  )
  with check (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  );

drop policy if exists "assigned clinicians read prescriptions" on public.prescriptions;
create policy "assigned clinicians read prescriptions"
  on public.prescriptions for select to authenticated
  using (public.is_admin() or public.is_assigned_consultant(encounter_id));

drop policy if exists "assigned clinicians manage prescriptions" on public.prescriptions;
create policy "assigned clinicians manage prescriptions"
  on public.prescriptions for all to authenticated
  using (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  )
  with check (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  );

drop policy if exists "prescription item access follows prescription" on public.prescription_items;
create policy "prescription item access follows prescription"
  on public.prescription_items for all to authenticated
  using (
    public.is_admin()
    or exists (
      select 1
      from public.prescriptions as p
      where p.id = prescription_id
        and p.doctor_id = public.current_doctor_id()
        and public.is_assigned_consultant(p.encounter_id)
    )
  )
  with check (
    public.is_admin()
    or exists (
      select 1
      from public.prescriptions as p
      where p.id = prescription_id
        and p.doctor_id = public.current_doctor_id()
        and public.is_assigned_consultant(p.encounter_id)
    )
  );

drop policy if exists "authorized roles read lab orders" on public.lab_orders;
create policy "authorized roles read lab orders"
  on public.lab_orders for select to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and (assigned_lab_staff_id is null or assigned_lab_staff_id = (select auth.uid())))
    or (public.current_staff_role() = 'consultant'
      and public.is_assigned_consultant(encounter_id))
    or public.current_staff_role() = 'receptionist'
  );

drop policy if exists "consultants create assigned lab orders" on public.lab_orders;
create policy "consultants create assigned lab orders"
  on public.lab_orders for insert to authenticated
  with check (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and ordered_by = public.current_doctor_id())
  );

create policy "consultants update assigned lab orders"
  on public.lab_orders for update to authenticated
  using (
    public.is_assigned_consultant(encounter_id)
    and ordered_by = public.current_doctor_id()
  )
  with check (
    public.is_assigned_consultant(encounter_id)
    and ordered_by = public.current_doctor_id()
  );

drop policy if exists "authorized roles read lab results" on public.lab_results;
create policy "authorized roles read lab results"
  on public.lab_results for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.lab_orders as lo
      where lo.id = lab_order_id
        and (
          (public.current_staff_role() = 'lab'
            and (lo.assigned_lab_staff_id is null
              or lo.assigned_lab_staff_id = (select auth.uid())))
          or (public.current_staff_role() = 'consultant'
            and public.is_assigned_consultant(lo.encounter_id))
          or public.current_staff_role() = 'receptionist'
        )
    )
  );

create table public.consultant_encounter_decisions (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null unique references public.encounters(id) on delete cascade,
  doctor_id uuid not null references public.doctors(id),
  fee_schedule_id uuid references public.fee_schedules(id) on delete restrict,
  fee_waived boolean not null default false,
  routing_decision text not null
    check (routing_decision in ('discharge', 'admit', 'ot', 'referral')),
  room_id uuid references public.rooms(id) on delete restrict,
  reason text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint consultant_decision_fee_required
    check (fee_waived or fee_schedule_id is not null),
  constraint consultant_decision_room_required
    check (routing_decision not in ('admit', 'ot') or room_id is not null)
);

create table public.consultant_documents (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  doctor_id uuid not null references public.doctors(id),
  document_type text not null check (document_type in ('referral', 'discharge')),
  content text not null check (length(trim(content)) > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint consultant_documents_encounter_type_unique
    unique (encounter_id, document_type)
);

create index consultant_documents_doctor_type_idx
  on public.consultant_documents(doctor_id, document_type);

create trigger consultant_decisions_set_updated_at
  before update on public.consultant_encounter_decisions
  for each row execute function public.set_updated_at();
create trigger consultant_documents_set_updated_at
  before update on public.consultant_documents
  for each row execute function public.set_updated_at();

alter table public.consultant_encounter_decisions enable row level security;
alter table public.consultant_documents enable row level security;

create policy "consultants manage assigned encounter decisions"
  on public.consultant_encounter_decisions for all to authenticated
  using (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  )
  with check (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  );

create policy "consultants manage assigned documents"
  on public.consultant_documents for all to authenticated
  using (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  )
  with check (
    public.is_admin()
    or (public.is_assigned_consultant(encounter_id)
      and doctor_id = public.current_doctor_id())
  );

create or replace function public.save_consultation(
  target_encounter uuid,
  vitals_data jsonb,
  note_data jsonb
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if not public.is_assigned_consultant(target_encounter) then
    raise exception 'Encounter is not assigned to this consultant';
  end if;

  insert into public.triage_vitals (
    encounter_id, blood_pressure, pulse_rate, temperature, weight_kg, recorded_by
  ) values (
    target_encounter,
    vitals_data ->> 'blood_pressure',
    (vitals_data ->> 'pulse_rate')::numeric,
    (vitals_data ->> 'temperature')::numeric,
    (vitals_data ->> 'weight_kg')::numeric,
    (select auth.uid())
  )
  on conflict (encounter_id) do update set
    blood_pressure = excluded.blood_pressure,
    pulse_rate = excluded.pulse_rate,
    temperature = excluded.temperature,
    weight_kg = excluded.weight_kg;

  insert into public.consultation_notes (
    encounter_id, doctor_id, medical_history, clinical_examination,
    provisional_diagnosis, treatment_plan, follow_up_remarks
  ) values (
    target_encounter,
    public.current_doctor_id(),
    nullif(note_data ->> 'medical_history', ''),
    note_data ->> 'clinical_examination',
    note_data ->> 'provisional_diagnosis',
    note_data ->> 'treatment_plan',
    nullif(note_data ->> 'follow_up_remarks', '')
  )
  on conflict (encounter_id) do update set
    doctor_id = excluded.doctor_id,
    medical_history = excluded.medical_history,
    clinical_examination = excluded.clinical_examination,
    provisional_diagnosis = excluded.provisional_diagnosis,
    treatment_plan = excluded.treatment_plan,
    follow_up_remarks = excluded.follow_up_remarks;
end;
$$;

create or replace function public.save_consultant_prescription(
  target_encounter uuid,
  items_data jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  new_prescription_id uuid;
begin
  if not public.is_assigned_consultant(target_encounter) then
    raise exception 'Encounter is not assigned to this consultant';
  end if;
  if coalesce(jsonb_typeof(items_data), '') <> 'array' then
    raise exception 'Prescription items must be an array';
  end if;
  if jsonb_array_length(items_data) = 0 then
    raise exception 'At least one prescription item is required';
  end if;

  insert into public.prescriptions (encounter_id, doctor_id)
  values (target_encounter, public.current_doctor_id())
  returning id into new_prescription_id;

  insert into public.prescription_items (
    prescription_id, medicine_name, strength_dose, frequency, route, duration
  )
  select
    new_prescription_id,
    item.medicine_name,
    item.strength_dose,
    item.frequency,
    item.route,
    item.duration
  from jsonb_to_recordset(items_data) as item(
    medicine_name text,
    strength_dose text,
    frequency text,
    route text,
    duration text
  );

  return new_prescription_id;
end;
$$;

revoke all on function public.save_consultation(uuid, jsonb, jsonb) from public;
revoke all on function public.save_consultant_prescription(uuid, jsonb) from public;
grant execute on function public.save_consultation(uuid, jsonb, jsonb) to authenticated;
grant execute on function public.save_consultant_prescription(uuid, jsonb) to authenticated;
