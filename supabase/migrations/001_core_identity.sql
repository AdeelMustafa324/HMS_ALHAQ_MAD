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
