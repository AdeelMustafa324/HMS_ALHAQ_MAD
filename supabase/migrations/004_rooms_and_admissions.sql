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
