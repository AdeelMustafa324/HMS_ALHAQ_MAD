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
