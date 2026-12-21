-- Patient registration, encounters, triage, consultation, and prescriptions.

create table public.patients (
  id uuid primary key default gen_random_uuid(),
  medical_record_number text not null unique default (
    'MR-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10))
  ),
  full_name text not null,
  guardian_name text not null,
  guardian_relation text not null,
  national_id text not null unique,
  phone text not null,
  gender text not null check (gender in ('male', 'female', 'other')),
  city text not null,
  address text not null,
  created_by uuid not null references public.staff_profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.encounters (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients(id) on delete restrict,
  doctor_id uuid references public.doctors(id) on delete set null,
  receptionist_id uuid not null references public.staff_profiles(id),
  encounter_type text not null check (encounter_type in ('opd', 'emergency', 'inpatient')),
  token_number text unique,
  chief_complaint text not null,
  status text not null default 'waiting'
    check (status in ('waiting', 'in_consultation', 'admitted', 'completed', 'discharged', 'cancelled')),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create sequence public.encounter_token_seq;

create or replace function public.assign_encounter_token()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.token_number is null and new.encounter_type in ('opd', 'emergency') then
    new.token_number := 'T-' || lpad(nextval('public.encounter_token_seq')::text, 4, '0');
  end if;
  return new;
end;
$$;

revoke all on function public.assign_encounter_token() from public;

create trigger encounters_assign_token
  before insert on public.encounters
  for each row execute function public.assign_encounter_token();

create table public.triage_vitals (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null unique references public.encounters(id) on delete cascade,
  blood_pressure text not null,
  pulse_rate numeric not null check (pulse_rate > 0),
  temperature numeric not null check (temperature > 0),
  weight_kg numeric not null check (weight_kg > 0),
  recorded_by uuid not null references public.staff_profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.consultation_notes (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null unique references public.encounters(id) on delete cascade,
  doctor_id uuid not null references public.doctors(id),
  medical_history text,
  clinical_examination text not null,
  provisional_diagnosis text not null,
  treatment_plan text not null,
  follow_up_remarks text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.prescriptions (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  doctor_id uuid not null references public.doctors(id),
  issued_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.prescription_items (
  id uuid primary key default gen_random_uuid(),
  prescription_id uuid not null references public.prescriptions(id) on delete cascade,
  medicine_name text not null,
  strength_dose text not null,
  frequency text not null,
  route text not null,
  duration text not null,
  instructions text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index patients_name_idx on public.patients using btree (full_name);
create index patients_phone_idx on public.patients(phone);
create index encounters_patient_started_idx on public.encounters(patient_id, started_at desc);
create index encounters_doctor_status_idx on public.encounters(doctor_id, status);
create index encounters_status_started_idx on public.encounters(status, started_at);
create index encounters_receptionist_idx on public.encounters(receptionist_id, started_at desc);

create or replace function public.is_assigned_consultant(target_encounter uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.encounters as e
    join public.doctors as d on d.id = e.doctor_id
    where e.id = target_encounter
      and d.staff_profile_id = (select auth.uid())
      and public.current_staff_role() = 'consultant'
  )
$$;

create or replace function public.is_assigned_patient(target_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.encounters as e
    join public.doctors as d on d.id = e.doctor_id
    where e.patient_id = target_patient
      and d.staff_profile_id = (select auth.uid())
      and public.current_staff_role() = 'consultant'
  )
$$;

revoke all on function public.is_assigned_consultant(uuid) from public;
revoke all on function public.is_assigned_patient(uuid) from public;
grant execute on function public.is_assigned_consultant(uuid) to authenticated;
grant execute on function public.is_assigned_patient(uuid) to authenticated;

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'patients', 'encounters', 'triage_vitals', 'consultation_notes',
    'prescriptions', 'prescription_items'
  ]
  loop
    execute format(
      'create trigger %I before update on public.%I for each row execute function public.set_updated_at()',
      table_name || '_set_updated_at',
      table_name
    );
    execute format('alter table public.%I enable row level security', table_name);
  end loop;
end;
$$;

create policy "patients accessible to authorized roles"
  on public.patients for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or public.is_assigned_patient(id)
  );
create policy "receptionists create patients"
  on public.patients for insert to authenticated
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist' and created_by = (select auth.uid()))
  );
create policy "receptionists update patients"
  on public.patients for update to authenticated
  using (public.is_admin() or public.current_staff_role() = 'receptionist')
  with check (public.is_admin() or public.current_staff_role() = 'receptionist');
create policy "admins delete patients"
  on public.patients for delete to authenticated
  using (public.is_admin());

create policy "encounters accessible to assigned roles"
  on public.encounters for select to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist')
    or receptionist_id = (select auth.uid())
    or public.is_assigned_consultant(id)
  );
create policy "receptionists create encounters"
  on public.encounters for insert to authenticated
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist' and receptionist_id = (select auth.uid()))
  );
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
create policy "admins delete encounters"
  on public.encounters for delete to authenticated using (public.is_admin());

create policy "authorized staff read triage"
  on public.triage_vitals for select to authenticated
  using (public.is_admin() or public.current_staff_role() = 'receptionist' or public.is_assigned_consultant(encounter_id));
create policy "receptionists record triage"
  on public.triage_vitals for insert to authenticated
  with check (public.is_admin() or (public.current_staff_role() = 'receptionist' and recorded_by = (select auth.uid())));
create policy "authorized staff update triage"
  on public.triage_vitals for update to authenticated
  using (public.is_admin() or public.current_staff_role() = 'receptionist')
  with check (public.is_admin() or public.current_staff_role() = 'receptionist');
create policy "admins delete triage"
  on public.triage_vitals for delete to authenticated using (public.is_admin());

create policy "assigned clinicians read consultation notes"
  on public.consultation_notes for select to authenticated
  using (public.is_admin() or public.is_assigned_consultant(encounter_id));
create policy "assigned clinicians manage consultation notes"
  on public.consultation_notes for all to authenticated
  using (public.is_admin() or public.is_assigned_consultant(encounter_id))
  with check (public.is_admin() or public.is_assigned_consultant(encounter_id));

create policy "assigned clinicians read prescriptions"
  on public.prescriptions for select to authenticated
  using (public.is_admin() or public.is_assigned_consultant(encounter_id));
create policy "assigned clinicians manage prescriptions"
  on public.prescriptions for all to authenticated
  using (public.is_admin() or public.is_assigned_consultant(encounter_id))
  with check (public.is_admin() or public.is_assigned_consultant(encounter_id));

create policy "prescription item access follows prescription"
  on public.prescription_items for all to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.prescriptions as p
      where p.id = prescription_id and public.is_assigned_consultant(p.encounter_id)
    )
  )
  with check (
    public.is_admin()
    or exists (
      select 1 from public.prescriptions as p
      where p.id = prescription_id and public.is_assigned_consultant(p.encounter_id)
    )
  );

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'encounters'
     ) then
    alter publication supabase_realtime add table public.encounters;
  end if;
end;
$$;
