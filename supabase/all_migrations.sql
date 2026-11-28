-- Combined Supabase schema; generated in migration order for a fresh test project.
-- Do not run this together with the individual migrations.

-- BEGIN 001_core_identity.sql
-- Core identity, role, department, and doctor registry tables.
-- Staff credentials live only in Supabase Auth; staff_profiles stores no passwords.

create extension if not exists pgcrypto with schema extensions;

create table public.roles (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  display_name text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint roles_name_check check (name in ('admin', 'receptionist', 'consultant', 'lab'))
);

insert into public.roles (name, display_name)
values
  ('admin', 'Administrator'),
  ('receptionist', 'Receptionist'),
  ('consultant', 'Consultant'),
  ('lab', 'Laboratory')
on conflict (name) do nothing;

create table public.departments (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  description text,
  status text not null default 'active'
    check (status in ('active', 'disabled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.staff_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique,
  full_name text not null,
  role text not null references public.roles(name),
  department_id uuid references public.departments(id) on delete set null,
  status text not null default 'active'
    check (status in ('active', 'disabled')),
  must_change_password boolean not null default false,
  last_login_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint staff_profiles_username_lowercase check (username = lower(username))
);

create table public.doctors (
  id uuid primary key default gen_random_uuid(),
  staff_profile_id uuid unique references public.staff_profiles(id) on delete set null,
  department_id uuid references public.departments(id) on delete set null,
  full_name text not null,
  category text not null,
  specialization text not null,
  status text not null default 'active'
    check (status in ('active', 'on_leave', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index staff_profiles_role_status_idx on public.staff_profiles(role, status);
create index staff_profiles_full_name_idx on public.staff_profiles using btree (full_name);
create index doctors_name_status_idx on public.doctors(full_name, status);
create index doctors_department_status_idx on public.doctors(department_id, status);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.current_staff_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select sp.role
  from public.staff_profiles as sp
  where sp.id = (select auth.uid())
    and sp.status = 'active'
$$;

create or replace function public.is_active_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.staff_profiles as sp
    where sp.id = (select auth.uid())
      and sp.status = 'active'
  )
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.current_staff_role() = 'admin', false)
$$;

revoke all on function public.current_staff_role() from public;
revoke all on function public.is_active_staff() from public;
revoke all on function public.is_admin() from public;
grant execute on function public.current_staff_role() to authenticated;
grant execute on function public.is_active_staff() to authenticated;
grant execute on function public.is_admin() to authenticated;

do $$
declare
  table_name text;
begin
  foreach table_name in array array['roles', 'departments', 'staff_profiles', 'doctors']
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

create policy "active staff can read roles"
  on public.roles for select to authenticated
  using (public.is_active_staff());
create policy "admins manage roles"
  on public.roles for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff can read departments"
  on public.departments for select to authenticated
  using (public.is_active_staff());
create policy "admins manage departments"
  on public.departments for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "staff read own profile"
  on public.staff_profiles for select to authenticated
  using (id = (select auth.uid()) and status = 'active');
create policy "admins read all staff profiles"
  on public.staff_profiles for select to authenticated
  using (public.is_admin());

create policy "active staff can read doctors"
  on public.doctors for select to authenticated
  using (public.is_active_staff());
create policy "admins manage doctors"
  on public.doctors for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

comment on table public.staff_profiles is
  'Public staff metadata linked to auth.users. Passwords are never stored here.';

-- END 001_core_identity.sql

-- BEGIN 002_patients_and_encounters.sql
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

-- END 002_patients_and_encounters.sql

-- BEGIN 003_laboratory.sql
-- Laboratory catalogue, orders, reference ranges, results, and critical alerts.

create table public.lab_tests (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null unique,
  specimen text not null default '',
  status text not null default 'active' check (status in ('active', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.lab_test_parameters (
  id uuid primary key default gen_random_uuid(),
  lab_test_id uuid not null references public.lab_tests(id) on delete cascade,
  name text not null,
  unit text,
  reference_low numeric,
  reference_high numeric,
  critical_low numeric,
  critical_high numeric,
  clinical_verification_required boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_test_parameters_name_unique unique (lab_test_id, name),
  constraint lab_test_parameters_reference_order check (
    reference_low is null or reference_high is null or reference_low <= reference_high
  ),
  constraint lab_test_parameters_critical_order check (
    critical_low is null or critical_high is null or critical_low <= critical_high
  )
);

comment on column public.lab_test_parameters.reference_low is
  'TODO: clinically verify and approve values before entering. No ranges are seeded.';
comment on column public.lab_test_parameters.reference_high is
  'TODO: clinically verify and approve values before entering. No ranges are seeded.';
comment on column public.lab_test_parameters.critical_low is
  'TODO: clinically verify and approve values before entering. No ranges are seeded.';
comment on column public.lab_test_parameters.critical_high is
  'TODO: clinically verify and approve values before entering. No ranges are seeded.';

create table public.lab_orders (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  lab_test_id uuid not null references public.lab_tests(id) on delete restrict,
  ordered_by uuid not null references public.doctors(id),
  assigned_lab_staff_id uuid references public.staff_profiles(id) on delete set null,
  priority text not null default 'routine' check (priority in ('routine', 'stat')),
  status text not null default 'pending'
    check (status in ('pending', 'in_progress', 'completed', 'cancelled')),
  ordered_at timestamptz not null default now(),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_orders_encounter_test_unique unique (encounter_id, lab_test_id)
);

create table public.lab_results (
  id uuid primary key default gen_random_uuid(),
  lab_order_id uuid not null references public.lab_orders(id) on delete cascade,
  lab_test_parameter_id uuid references public.lab_test_parameters(id) on delete set null,
  parameter_name text not null,
  result_value text not null,
  flag text not null default 'unverified'
    check (flag in ('unverified', 'normal', 'low', 'high', 'critical_low', 'critical_high')),
  observations text,
  entered_by uuid not null references public.staff_profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_results_order_parameter_unique unique (lab_order_id, parameter_name)
);

create table public.critical_alerts (
  id uuid primary key default gen_random_uuid(),
  lab_order_id uuid not null references public.lab_orders(id) on delete cascade,
  lab_result_id uuid not null unique references public.lab_results(id) on delete cascade,
  message text not null,
  acknowledged_by uuid references public.staff_profiles(id) on delete set null,
  acknowledged_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.lab_tests (code, name)
values
  ('cbc', 'Blood Complete Picture (Blood CP)'),
  ('hba1c', 'HbA1c & Sugar Fasting'),
  ('urine', 'Urine Complete Examination (Urine RE)'),
  ('lft', 'Liver Function Tests (LFT)'),
  ('renal', 'Serum Creatinine / Renal Profile'),
  ('hcg', 'Serum Beta HCG (Pregnancy)'),
  ('lipid', 'Lipid Profile (Fasting)'),
  ('thyroid', 'Thyroid Profile (T3, T4, TSH)')
on conflict (code) do nothing;

create index lab_tests_name_status_idx on public.lab_tests(name, status);
create index lab_parameters_test_idx on public.lab_test_parameters(lab_test_id);
create index lab_orders_status_priority_time_idx on public.lab_orders(status, priority, ordered_at);
create index lab_orders_assignee_status_idx on public.lab_orders(assigned_lab_staff_id, status);
create index lab_orders_encounter_idx on public.lab_orders(encounter_id);
create index lab_results_order_idx on public.lab_results(lab_order_id);
create index critical_alerts_acknowledged_idx on public.critical_alerts(acknowledged_at, created_at desc);

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'lab_tests', 'lab_test_parameters', 'lab_orders', 'lab_results', 'critical_alerts'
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

create policy "active staff read test catalogue"
  on public.lab_tests for select to authenticated using (public.is_active_staff());
create policy "admins manage test catalogue"
  on public.lab_tests for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff read test parameters"
  on public.lab_test_parameters for select to authenticated using (public.is_active_staff());
create policy "admins manage test parameters"
  on public.lab_test_parameters for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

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
create policy "consultants create assigned lab orders"
  on public.lab_orders for insert to authenticated
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'consultant'
      and public.is_assigned_consultant(encounter_id))
  );
create policy "lab staff update assigned lab orders"
  on public.lab_orders for update to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and (assigned_lab_staff_id is null or assigned_lab_staff_id = (select auth.uid())))
  )
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and (assigned_lab_staff_id is null or assigned_lab_staff_id = (select auth.uid())))
  );
create policy "admins delete lab orders"
  on public.lab_orders for delete to authenticated using (public.is_admin());

create or replace function public.is_lab_assigned_encounter(target_encounter uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_staff_role() = 'lab'
    and exists (
      select 1
      from public.lab_orders as lo
      where lo.encounter_id = target_encounter
        and lo.status <> 'cancelled'
        and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid()))
    )
$$;

create or replace function public.is_lab_assigned_patient(target_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_staff_role() = 'lab'
    and exists (
      select 1
      from public.lab_orders as lo
      join public.encounters as e on e.id = lo.encounter_id
      where e.patient_id = target_patient
        and lo.status <> 'cancelled'
        and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid()))
    )
$$;

revoke all on function public.is_lab_assigned_encounter(uuid) from public;
revoke all on function public.is_lab_assigned_patient(uuid) from public;
grant execute on function public.is_lab_assigned_encounter(uuid) to authenticated;
grant execute on function public.is_lab_assigned_patient(uuid) to authenticated;

create policy "lab staff read patients for their orders"
  on public.patients for select to authenticated
  using (public.is_lab_assigned_patient(id));
create policy "lab staff read encounters for their orders"
  on public.encounters for select to authenticated
  using (public.is_lab_assigned_encounter(id));

create policy "authorized roles read lab results"
  on public.lab_results for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.lab_orders as lo
      where lo.id = lab_order_id
        and (
          (public.current_staff_role() = 'lab'
            and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid())))
          or (public.current_staff_role() = 'consultant'
            and public.is_assigned_consultant(lo.encounter_id))
        )
    )
  );
create policy "lab staff manage lab results"
  on public.lab_results for all to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.lab_orders as lo
      where lo.id = lab_order_id
        and public.current_staff_role() = 'lab'
        and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid()))
    )
  )
  with check (
    public.is_admin()
    or exists (
      select 1 from public.lab_orders as lo
      where lo.id = lab_order_id
        and public.current_staff_role() = 'lab'
        and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid()))
        and entered_by = (select auth.uid())
    )
  );

create policy "authorized roles read critical alerts"
  on public.critical_alerts for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.lab_orders as lo
      where lo.id = lab_order_id
        and (
          (public.current_staff_role() = 'lab'
            and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid())))
          or (public.current_staff_role() = 'consultant'
            and public.is_assigned_consultant(lo.encounter_id))
        )
    )
  );
create policy "lab staff create critical alerts"
  on public.critical_alerts for insert to authenticated
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and exists (
        select 1 from public.lab_orders as lo
        where lo.id = lab_order_id
          and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid()))
      ))
  );
create policy "authorized roles acknowledge critical alerts"
  on public.critical_alerts for update to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'consultant'
      and exists (
        select 1 from public.lab_orders as lo
        where lo.id = lab_order_id and public.is_assigned_consultant(lo.encounter_id)
      ))
    or (public.current_staff_role() = 'lab'
      and (exists (
        select 1 from public.lab_orders as lo
        where lo.id = lab_order_id
          and (lo.assigned_lab_staff_id is null or lo.assigned_lab_staff_id = (select auth.uid()))
      )))
  )
  with check (public.is_admin() or acknowledged_by = (select auth.uid()));
create policy "admins delete critical alerts"
  on public.critical_alerts for delete to authenticated using (public.is_admin());

do $$
declare
  table_name text;
begin
  foreach table_name in array array['lab_orders', 'lab_results']
  loop
    if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
       and not exists (
         select 1 from pg_publication_tables
         where pubname = 'supabase_realtime'
           and schemaname = 'public'
           and tablename = table_name
       ) then
      execute format('alter publication supabase_realtime add table public.%I', table_name);
    end if;
  end loop;
end;
$$;

-- END 003_laboratory.sql

-- BEGIN 004_rooms_and_admissions.sql
-- Physical capacity, wards, room/bed availability, and patient admissions.

create table public.wards (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  ward_type text not null,
  status text not null default 'active'
    check (status in ('active', 'inactive', 'maintenance')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  ward_id uuid references public.wards(id) on delete set null,
  room_number text not null unique,
  room_type text not null,
  daily_rate numeric(12, 2) not null default 0 check (daily_rate >= 0),
  status text not null default 'available'
    check (status in ('available', 'occupied', 'maintenance', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.beds (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete restrict,
  bed_number text not null,
  status text not null default 'available'
    check (status in ('available', 'occupied', 'maintenance', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint beds_room_number_unique unique (room_id, bed_number)
);

create table public.admissions (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null unique references public.encounters(id) on delete restrict,
  patient_id uuid not null references public.patients(id) on delete restrict,
  bed_id uuid not null references public.beds(id) on delete restrict,
  admitted_by uuid not null references public.staff_profiles(id),
  admission_reason text not null,
  status text not null default 'admitted'
    check (status in ('admitted', 'discharged', 'cancelled')),
  admitted_at timestamptz not null default now(),
  discharged_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint admissions_discharge_time check (
    (status = 'admitted' and discharged_at is null)
    or (status <> 'admitted' and discharged_at is not null)
  )
);

create unique index admissions_one_active_per_bed_idx
  on public.admissions(bed_id) where status = 'admitted';
create index rooms_ward_status_idx on public.rooms(ward_id, status);
create index beds_status_room_idx on public.beds(status, room_id);
create index admissions_patient_status_idx on public.admissions(patient_id, status);
create index admissions_admitted_at_idx on public.admissions(admitted_at desc);

create or replace function public.sync_bed_status_from_admission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  selected_bed_status text;
begin
  if tg_op = 'INSERT' and new.status = 'admitted' then
    select b.status into selected_bed_status
    from public.beds as b
    where b.id = new.bed_id
    for update;
    if selected_bed_status is distinct from 'available' then
      raise exception 'Selected bed is not available';
    end if;
    update public.beds set status = 'occupied' where id = new.bed_id;
  elsif tg_op = 'UPDATE' then
    if old.status = 'admitted' and (new.status <> 'admitted' or new.bed_id <> old.bed_id) then
      update public.beds set status = 'available' where id = old.bed_id and status = 'occupied';
    end if;
    if new.status = 'admitted' and (old.status <> 'admitted' or new.bed_id <> old.bed_id) then
      select b.status into selected_bed_status
      from public.beds as b
      where b.id = new.bed_id
      for update;
      if selected_bed_status is distinct from 'available' then
        raise exception 'Selected bed is not available';
      end if;
      update public.beds set status = 'occupied' where id = new.bed_id;
    end if;
  end if;
  return new;
end;
$$;

do $$
declare
  table_name text;
begin
  foreach table_name in array array['wards', 'rooms', 'beds', 'admissions']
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

create trigger admissions_sync_bed_status
  before insert or update on public.admissions
  for each row execute function public.sync_bed_status_from_admission();

create or replace function public.release_bed_after_admission_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status = 'admitted' then
    update public.beds set status = 'available'
    where id = old.bed_id and status = 'occupied';
  end if;
  return old;
end;
$$;

create trigger admissions_release_bed_after_delete
  after delete on public.admissions
  for each row execute function public.release_bed_after_admission_delete();

create policy "active staff read wards"
  on public.wards for select to authenticated using (public.is_active_staff());
create policy "admins manage wards"
  on public.wards for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff read rooms"
  on public.rooms for select to authenticated using (public.is_active_staff());
create policy "admins manage rooms"
  on public.rooms for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff read beds"
  on public.beds for select to authenticated using (public.is_active_staff());
create policy "admins manage beds"
  on public.beds for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "authorized staff read admissions"
  on public.admissions for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or (public.current_staff_role() = 'consultant'
      and public.is_assigned_consultant(encounter_id))
  );
create policy "receptionists create admissions"
  on public.admissions for insert to authenticated
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist' and admitted_by = (select auth.uid()))
  );
create policy "receptionists update admissions"
  on public.admissions for update to authenticated
  using (public.is_admin() or public.current_staff_role() = 'receptionist')
  with check (public.is_admin() or public.current_staff_role() = 'receptionist');
create policy "admins delete admissions"
  on public.admissions for delete to authenticated using (public.is_admin());

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'beds'
     ) then
    alter publication supabase_realtime add table public.beds;
  end if;
end;
$$;

-- END 004_rooms_and_admissions.sql

-- BEGIN 005_billing_and_insurance.sql
-- Fee schedules, invoices, payments, insurance plans, claims, and claim files.

create table public.insurance_providers (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  contact_info text not null default '',
  status text not null default 'active' check (status in ('active', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.insurance_plans (
  id uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.insurance_providers(id) on delete cascade,
  name text not null,
  plan_type text not null,
  annual_limit numeric(12, 2) check (annual_limit is null or annual_limit >= 0),
  status text not null default 'active' check (status in ('active', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint insurance_plans_provider_name_unique unique (provider_id, name)
);

create table public.insurance_required_documents (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.insurance_plans(id) on delete cascade,
  document_name text not null,
  required boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint insurance_documents_plan_name_unique unique (plan_id, document_name)
);

create table public.fee_schedules (
  id uuid primary key default gen_random_uuid(),
  fee_code text not null unique,
  service_name text not null,
  department_id uuid references public.departments(id) on delete set null,
  amount numeric(12, 2) not null check (amount >= 0),
  effective_from date not null,
  effective_until date,
  status text not null default 'active' check (status in ('active', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint fee_schedule_date_order check (effective_until is null or effective_until >= effective_from)
);

create table public.invoices (
  id uuid primary key default gen_random_uuid(),
  invoice_number text not null unique,
  patient_id uuid not null references public.patients(id) on delete restrict,
  encounter_id uuid references public.encounters(id) on delete set null,
  insurance_claim_id uuid,
  created_by uuid not null references public.staff_profiles(id),
  subtotal numeric(12, 2) not null default 0 check (subtotal >= 0),
  discount numeric(12, 2) not null default 0 check (discount >= 0),
  total numeric(12, 2) not null check (total >= 0),
  status text not null default 'unpaid'
    check (status in ('unpaid', 'partially_paid', 'paid', 'void')),
  issued_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.invoice_items (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.invoices(id) on delete cascade,
  fee_schedule_id uuid references public.fee_schedules(id) on delete set null,
  description text not null,
  quantity numeric(10, 2) not null default 1 check (quantity > 0),
  unit_amount numeric(12, 2) not null check (unit_amount >= 0),
  line_total numeric(12, 2) not null check (line_total >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.invoices(id) on delete restrict,
  received_by uuid not null references public.staff_profiles(id),
  amount numeric(12, 2) not null check (amount > 0),
  payment_mode text not null check (payment_mode in ('cash', 'card', 'bank_transfer', 'insurance')),
  reference_number text,
  status text not null default 'completed' check (status in ('pending', 'completed', 'reversed')),
  paid_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.insurance_claims (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients(id) on delete restrict,
  encounter_id uuid not null references public.encounters(id) on delete restrict,
  plan_id uuid not null references public.insurance_plans(id) on delete restrict,
  invoice_id uuid references public.invoices(id) on delete set null,
  claim_number text not null unique,
  requested_amount numeric(12, 2) not null check (requested_amount > 0),
  status text not null default 'draft'
    check (status in ('draft', 'submitted', 'under_review', 'verified', 'approved', 'rejected', 'paid')),
  submitted_by uuid not null references public.staff_profiles(id),
  submitted_at timestamptz,
  reviewed_by uuid references public.staff_profiles(id),
  reviewed_at timestamptz,
  review_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.invoices
  add constraint invoices_insurance_claim_fk
  foreign key (insurance_claim_id) references public.insurance_claims(id) on delete set null;

create table public.claim_documents (
  id uuid primary key default gen_random_uuid(),
  claim_id uuid not null references public.insurance_claims(id) on delete cascade,
  required_document_id uuid references public.insurance_required_documents(id) on delete set null,
  document_name text not null,
  storage_path text not null,
  verification_status text not null default 'pending'
    check (verification_status in ('pending', 'verified', 'rejected')),
  verified_by uuid references public.staff_profiles(id),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint claim_documents_storage_path_unique unique (storage_path)
);

create index insurance_providers_name_status_idx on public.insurance_providers(name, status);
create index insurance_plans_provider_status_idx on public.insurance_plans(provider_id, status);
create index fee_schedules_department_status_idx on public.fee_schedules(department_id, status);
create index fee_schedules_effective_idx on public.fee_schedules(effective_from, effective_until);
create index invoices_patient_issued_idx on public.invoices(patient_id, issued_at desc);
create index invoices_status_issued_idx on public.invoices(status, issued_at desc);
create index payments_invoice_paid_idx on public.payments(invoice_id, paid_at desc);
create index claims_patient_status_idx on public.insurance_claims(patient_id, status);
create index claims_encounter_idx on public.insurance_claims(encounter_id);
create index claim_documents_claim_status_idx on public.claim_documents(claim_id, verification_status);

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'insurance_providers', 'insurance_plans', 'insurance_required_documents',
    'fee_schedules', 'invoices', 'invoice_items', 'payments',
    'insurance_claims', 'claim_documents'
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

create policy "active staff read insurance providers"
  on public.insurance_providers for select to authenticated using (public.is_active_staff());
create policy "admins manage insurance providers"
  on public.insurance_providers for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff read insurance plans"
  on public.insurance_plans for select to authenticated using (public.is_active_staff());
create policy "admins manage insurance plans"
  on public.insurance_plans for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff read insurance document requirements"
  on public.insurance_required_documents for select to authenticated using (public.is_active_staff());
create policy "admins manage insurance document requirements"
  on public.insurance_required_documents for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff read fee schedules"
  on public.fee_schedules for select to authenticated using (public.is_active_staff());
create policy "admins manage fee schedules"
  on public.fee_schedules for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "authorized staff read invoices"
  on public.invoices for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or (public.current_staff_role() = 'consultant'
      and encounter_id is not null
      and public.is_assigned_consultant(encounter_id))
  );
create policy "receptionists create invoices"
  on public.invoices for insert to authenticated
  with check (public.is_admin() or (public.current_staff_role() = 'receptionist' and created_by = (select auth.uid())));
create policy "receptionists update invoices"
  on public.invoices for update to authenticated
  using (public.is_admin() or public.current_staff_role() = 'receptionist')
  with check (public.is_admin() or public.current_staff_role() = 'receptionist');
create policy "admins delete invoices"
  on public.invoices for delete to authenticated using (public.is_admin());

create policy "authorized staff read invoice items"
  on public.invoice_items for select to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist'
      and exists (select 1 from public.invoices i where i.id = invoice_id))
    or (public.current_staff_role() = 'consultant'
      and exists (
        select 1 from public.invoices i
        where i.id = invoice_id
          and i.encounter_id is not null
          and public.is_assigned_consultant(i.encounter_id)
      ))
  );
create policy "receptionists manage invoice items"
  on public.invoice_items for all to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist'
      and exists (select 1 from public.invoices i where i.id = invoice_id))
  )
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'receptionist'
      and exists (select 1 from public.invoices i where i.id = invoice_id))
  );

create policy "authorized staff read payments"
  on public.payments for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or (public.current_staff_role() = 'consultant'
      and exists (
        select 1
        from public.invoices i
        where i.id = invoice_id
          and i.encounter_id is not null
          and public.is_assigned_consultant(i.encounter_id)
      ))
  );
create policy "receptionists create payments"
  on public.payments for insert to authenticated
  with check (public.is_admin() or (public.current_staff_role() = 'receptionist' and received_by = (select auth.uid())));
create policy "admins manage payments"
  on public.payments for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "authorized staff read insurance claims"
  on public.insurance_claims for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or (public.current_staff_role() = 'consultant'
      and public.is_assigned_consultant(encounter_id))
  );
create policy "receptionists create insurance claims"
  on public.insurance_claims for insert to authenticated
  with check (public.is_admin() or (public.current_staff_role() = 'receptionist' and submitted_by = (select auth.uid())));
create policy "receptionists update insurance claims"
  on public.insurance_claims for update to authenticated
  using (public.is_admin() or public.current_staff_role() = 'receptionist')
  with check (public.is_admin() or public.current_staff_role() = 'receptionist');
create policy "admins delete insurance claims"
  on public.insurance_claims for delete to authenticated using (public.is_admin());

create policy "authorized staff read claim documents"
  on public.claim_documents for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or (public.current_staff_role() = 'consultant'
      and exists (
        select 1
        from public.insurance_claims c
        where c.id = claim_id
          and public.is_assigned_consultant(c.encounter_id)
      ))
  );
create policy "receptionists manage claim documents"
  on public.claim_documents for all to authenticated
  using (public.is_admin() or public.current_staff_role() = 'receptionist')
  with check (public.is_admin() or public.current_staff_role() = 'receptionist');

-- END 005_billing_and_insurance.sql

-- BEGIN 006_operations_audit_and_views.sql
-- Procedure operations, document/print history, audit trail, and live summaries.

create table public.procedure_checklists (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  procedure_name text not null unique,
  department_id uuid references public.departments(id) on delete set null,
  status text not null default 'active' check (status in ('active', 'inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.procedure_checklist_items (
  id uuid primary key default gen_random_uuid(),
  checklist_id uuid not null references public.procedure_checklists(id) on delete cascade,
  description text not null,
  sort_order integer not null default 0,
  required boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint procedure_checklist_item_order_unique unique (checklist_id, sort_order)
);

create table public.procedure_cases (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete restrict,
  checklist_id uuid references public.procedure_checklists(id) on delete set null,
  procedure_name text not null,
  scheduled_at timestamptz,
  status text not null default 'scheduled'
    check (status in ('scheduled', 'in_progress', 'completed', 'cancelled')),
  assigned_to uuid references public.staff_profiles(id) on delete set null,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.procedure_case_checklist_items (
  id uuid primary key default gen_random_uuid(),
  procedure_case_id uuid not null references public.procedure_cases(id) on delete cascade,
  checklist_item_id uuid references public.procedure_checklist_items(id) on delete set null,
  description text not null,
  completed boolean not null default false,
  completed_by uuid references public.staff_profiles(id) on delete set null,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint procedure_case_item_unique unique (procedure_case_id, checklist_item_id)
);

create table public.generated_documents (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients(id) on delete restrict,
  encounter_id uuid references public.encounters(id) on delete set null,
  document_type text not null,
  title text not null,
  storage_path text not null unique,
  generated_by uuid not null references public.staff_profiles(id),
  generated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.print_logs (
  id uuid primary key default gen_random_uuid(),
  generated_document_id uuid references public.generated_documents(id) on delete set null,
  patient_id uuid references public.patients(id) on delete set null,
  encounter_id uuid references public.encounters(id) on delete set null,
  document_type text not null,
  printed_by uuid not null references public.staff_profiles(id),
  printed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.staff_profiles(id) on delete set null,
  actor_username text,
  action text not null check (action in ('INSERT', 'UPDATE', 'DELETE')),
  table_name text not null,
  record_id uuid not null,
  changed_columns text[] not null default '{}',
  occurred_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.audit_logs is
  'Append-only audit metadata; stores changed column names, never row values or passwords.';

create index procedure_cases_status_time_idx on public.procedure_cases(status, scheduled_at);
create index procedure_cases_encounter_idx on public.procedure_cases(encounter_id);
create index generated_documents_patient_date_idx on public.generated_documents(patient_id, generated_at desc);
create index print_logs_patient_date_idx on public.print_logs(patient_id, printed_at desc);
create index print_logs_actor_date_idx on public.print_logs(printed_by, printed_at desc);
create index audit_logs_table_record_time_idx on public.audit_logs(table_name, record_id, occurred_at desc);
create index audit_logs_actor_time_idx on public.audit_logs(actor_id, occurred_at desc);

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'procedure_checklists', 'procedure_checklist_items', 'procedure_cases',
    'procedure_case_checklist_items', 'generated_documents', 'print_logs', 'audit_logs'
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

create policy "active staff read procedure checklists"
  on public.procedure_checklists for select to authenticated using (public.is_active_staff());
create policy "admins manage procedure checklists"
  on public.procedure_checklists for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "active staff read procedure checklist items"
  on public.procedure_checklist_items for select to authenticated using (public.is_active_staff());
create policy "admins manage procedure checklist items"
  on public.procedure_checklist_items for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "authorized staff read procedure cases"
  on public.procedure_cases for select to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'consultant' and public.is_assigned_consultant(encounter_id))
    or public.current_staff_role() = 'receptionist'
  );
create policy "authorized clinicians manage procedure cases"
  on public.procedure_cases for all to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'consultant' and public.is_assigned_consultant(encounter_id))
    or public.current_staff_role() = 'receptionist'
  )
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'consultant' and public.is_assigned_consultant(encounter_id))
    or public.current_staff_role() = 'receptionist'
  );

create policy "authorized staff read case checklist items"
  on public.procedure_case_checklist_items for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.procedure_cases pc
      where pc.id = procedure_case_id
        and (
          public.current_staff_role() = 'receptionist'
          or (public.current_staff_role() = 'consultant' and public.is_assigned_consultant(pc.encounter_id))
        )
    )
  );
create policy "authorized staff manage case checklist items"
  on public.procedure_case_checklist_items for all to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.procedure_cases pc
      where pc.id = procedure_case_id
        and (
          public.current_staff_role() = 'receptionist'
          or (public.current_staff_role() = 'consultant' and public.is_assigned_consultant(pc.encounter_id))
        )
    )
  )
  with check (
    public.is_admin()
    or exists (
      select 1 from public.procedure_cases pc
      where pc.id = procedure_case_id
        and (
          public.current_staff_role() = 'receptionist'
          or (public.current_staff_role() = 'consultant' and public.is_assigned_consultant(pc.encounter_id))
        )
    )
  );

create policy "authorized staff read generated documents"
  on public.generated_documents for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'receptionist'
    or (public.current_staff_role() = 'consultant'
      and encounter_id is not null
      and public.is_assigned_consultant(encounter_id))
  );
create policy "authorized staff create generated documents"
  on public.generated_documents for insert to authenticated
  with check (
    public.is_admin()
    or (generated_by = (select auth.uid())
      and (public.current_staff_role() = 'receptionist'
        or (public.current_staff_role() = 'consultant'
          and encounter_id is not null
          and public.is_assigned_consultant(encounter_id))))
  );
create policy "admins manage generated documents"
  on public.generated_documents for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy "admins delete generated documents"
  on public.generated_documents for delete to authenticated using (public.is_admin());

create policy "admins read print logs"
  on public.print_logs for select to authenticated using (public.is_admin());
create policy "active staff create print logs"
  on public.print_logs for insert to authenticated
  with check (public.is_active_staff() and printed_by = (select auth.uid()));
create policy "admins manage print logs"
  on public.print_logs for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "admins read audit logs"
  on public.audit_logs for select to authenticated using (public.is_admin());

create or replace function public.audit_row_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_row jsonb;
  new_row jsonb;
  record_uuid uuid;
  changed text[];
  actor uuid;
  actor_name text;
begin
  actor := auth.uid();
  if tg_op = 'INSERT' then
    new_row := to_jsonb(new);
    record_uuid := (new_row ->> 'id')::uuid;
    changed := array(select jsonb_object_keys(new_row));
  elsif tg_op = 'DELETE' then
    old_row := to_jsonb(old);
    record_uuid := (old_row ->> 'id')::uuid;
    changed := array(select jsonb_object_keys(old_row));
  else
    old_row := to_jsonb(old);
    new_row := to_jsonb(new);
    record_uuid := (new_row ->> 'id')::uuid;
    select coalesce(array_agg(keys.key), '{}')
      into changed
      from jsonb_each(new_row) as keys(key, value)
      where old_row -> keys.key is distinct from keys.value;
  end if;

  select sp.username into actor_name
  from public.staff_profiles as sp
  where sp.id = actor;

  insert into public.audit_logs (
    actor_id, actor_username, action, table_name, record_id, changed_columns
  )
  values (actor, actor_name, tg_op, tg_table_name, record_uuid, changed);

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

revoke all on function public.audit_row_change() from public;

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'roles', 'staff_profiles', 'departments', 'doctors', 'patients', 'encounters',
    'triage_vitals', 'consultation_notes', 'prescriptions', 'prescription_items',
    'lab_tests', 'lab_test_parameters', 'lab_orders', 'lab_results', 'critical_alerts',
    'wards', 'rooms', 'beds', 'admissions', 'insurance_providers',
    'insurance_plans', 'insurance_required_documents', 'fee_schedules',
    'invoices', 'invoice_items', 'payments', 'insurance_claims', 'claim_documents',
    'procedure_checklists', 'procedure_checklist_items', 'procedure_cases',
    'procedure_case_checklist_items', 'generated_documents', 'print_logs'
  ]
  loop
    execute format(
      'create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row_change()',
      table_name || '_audit_row_change',
      table_name
    );
  end loop;
end;
$$;

create or replace view public.admin_dashboard_summary
with (security_invoker = true)
as
select
  (select count(*) from public.patients p
    where p.created_at >= date_trunc('day', now())) as registrations_today,
  case
    when (select count(*) from public.beds b where b.status in ('available', 'occupied')) = 0 then 0::numeric
    else round(
      100.0 * (select count(*) from public.beds b where b.status = 'occupied')
      / (select count(*) from public.beds b where b.status in ('available', 'occupied')),
      2
    )
  end as occupancy_rate,
  coalesce((select sum(p.amount) from public.payments p
    where p.status = 'completed' and p.paid_at >= date_trunc('day', now())), 0) as revenue_today,
  (select count(*) from public.procedure_cases pc
    where pc.status = 'in_progress') as active_ot_cases
where public.is_admin();

create or replace view public.admin_doctor_load
with (security_invoker = true)
as
select
  d.id as doctor_id,
  d.full_name as doctor_name,
  d.category,
  count(e.id) filter (
    where e.started_at >= date_trunc('day', now())
  ) as encounters_today
from public.doctors d
left join public.encounters e on e.doctor_id = d.id
where d.status = 'active'
  and public.is_admin()
group by d.id, d.full_name, d.category;

create or replace view public.admin_operational_report_summary
with (security_invoker = true)
as
with encounter_payments as (
  select i.encounter_id, sum(p.amount) as collected_amount
  from public.invoices i
  join public.payments p on p.invoice_id = i.id and p.status = 'completed'
  where i.encounter_id is not null
  group by i.encounter_id
), encounter_labs as (
  select lo.encounter_id, count(*) as lab_order_count
  from public.lab_orders lo
  group by lo.encounter_id
)
select
  date_trunc('day', e.started_at)::date as report_date,
  count(*) as encounter_count,
  coalesce(sum(ep.collected_amount), 0) as collected_amount,
  coalesce(sum(el.lab_order_count), 0) as lab_order_count
from public.encounters e
left join encounter_payments ep on ep.encounter_id = e.id
left join encounter_labs el on el.encounter_id = e.id
where public.is_admin()
group by date_trunc('day', e.started_at)::date;

grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.admin_dashboard_summary,
  public.admin_doctor_load,
  public.admin_operational_report_summary to authenticated;

-- END 006_operations_audit_and_views.sql
