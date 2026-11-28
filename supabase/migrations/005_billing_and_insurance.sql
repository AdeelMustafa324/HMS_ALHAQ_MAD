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
