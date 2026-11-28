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
