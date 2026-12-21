-- Private doctor credentials and recurring clinical-staff schedules.

create table public.doctor_registry_private (
  doctor_id uuid primary key
    references public.doctors(id) on delete cascade,
  date_of_birth date,
  cnic text unique check (
    cnic is null or length(trim(cnic)) between 5 and 40
  ),
  license_document_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.doctor_registry_private enable row level security;
grant select, insert, update, delete on public.doctor_registry_private
  to authenticated;

create policy "admins manage private doctor registry records"
  on public.doctor_registry_private for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

insert into storage.buckets (
  id, name, public, file_size_limit, allowed_mime_types
) values (
  'doctor-licenses',
  'doctor-licenses',
  false,
  10485760,
  array['application/pdf', 'image/jpeg', 'image/png']
)
on conflict (id) do update
set public = false,
    file_size_limit = 10485760,
    allowed_mime_types = array['application/pdf', 'image/jpeg', 'image/png'];

drop policy if exists "admins manage doctor license documents" on storage.objects;
create policy "admins manage doctor license documents"
  on storage.objects for all to authenticated
  using (
    bucket_id = 'doctor-licenses'
    and public.is_admin()
  )
  with check (
    bucket_id = 'doctor-licenses'
    and public.is_admin()
  );

create table public.clinical_staff_shifts (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null
    references public.clinical_staff_assignments(id) on delete cascade,
  weekday smallint not null check (weekday between 1 and 7),
  shift_name text not null check (length(trim(shift_name)) between 1 and 80),
  starts_at time not null,
  ends_at time not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint clinical_staff_shift_time_differs check (starts_at <> ends_at),
  constraint clinical_staff_shift_assignment_weekday_unique
    unique (assignment_id, weekday)
);

create index clinical_staff_shifts_assignment_weekday_idx
  on public.clinical_staff_shifts(assignment_id, weekday);
alter table public.clinical_staff_shifts enable row level security;
grant select on public.clinical_staff_shifts to authenticated;

create policy "admins read clinical staff shifts"
  on public.clinical_staff_shifts for select to authenticated
  using (public.is_admin());
create policy "assigned staff read own shifts"
  on public.clinical_staff_shifts for select to authenticated
  using (
    exists (
      select 1
      from public.clinical_staff_assignments as assignment
      where assignment.id = assignment_id
        and assignment.staff_profile_id = (select auth.uid())
        and assignment.is_active
    )
  );

create or replace function public.save_clinical_staff_assignments(
  target_staff uuid,
  staff_data jsonb,
  assignment_data jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_role text;
  assignment record;
  saved_assignment_id uuid;
  shift record;
begin
  if not public.is_admin() then
    raise exception 'An active administrator account is required';
  end if;
  if coalesce(jsonb_typeof(assignment_data), '') <> 'array'
      or jsonb_array_length(assignment_data) = 0 then
    raise exception 'At least one clinical assignment is required';
  end if;
  if coalesce(jsonb_typeof(staff_data), '') <> 'object' then
    raise exception 'Staff details must be an object';
  end if;

  select role into target_role
  from public.staff_profiles
  where id = target_staff;
  if target_role is null
      or target_role not in ('nurse', 'head_nurse', 'medical_officer') then
    raise exception 'Target must be a clinical staff account';
  end if;

  update public.staff_profiles
  set full_name = coalesce(nullif(trim(staff_data ->> 'full_name'), ''), full_name),
      contact_phone = nullif(trim(staff_data ->> 'contact_phone'), ''),
      department_id = nullif(staff_data ->> 'department_id', '')::uuid
  where id = target_staff;

  delete from public.clinical_staff_assignments as existing
  where existing.staff_profile_id = target_staff
    and not exists (
      select 1
      from jsonb_array_elements(assignment_data) as submitted(value)
      where nullif(submitted.value ->> 'id', '')::uuid = existing.id
    );

  for assignment in
    select * from jsonb_to_recordset(assignment_data) as a(
      id uuid,
      department_id text,
      ward_id text,
      wing text,
      room_id text,
      bed_id text,
      reporting_head_nurse_id text,
      doctor_id text,
      shift_name text,
      shift_start text,
      shift_end text,
      is_active boolean,
      shifts jsonb
    )
  loop
    if assignment.shifts is not null
        and jsonb_typeof(assignment.shifts) <> 'array' then
      raise exception 'Weekly shifts must be an array';
    end if;

    if assignment.id is null then
      insert into public.clinical_staff_assignments (
        staff_profile_id, assignment_role, department_id, ward_id, wing,
        room_id, bed_id, reporting_head_nurse_id, doctor_id, shift_name,
        shift_start, shift_end, is_active
      ) values (
        target_staff, target_role,
        nullif(assignment.department_id, '')::uuid,
        nullif(assignment.ward_id, '')::uuid,
        nullif(trim(assignment.wing), ''),
        nullif(assignment.room_id, '')::uuid,
        nullif(assignment.bed_id, '')::uuid,
        nullif(assignment.reporting_head_nurse_id, '')::uuid,
        nullif(assignment.doctor_id, '')::uuid,
        nullif(trim(assignment.shift_name), ''),
        nullif(assignment.shift_start, '')::time,
        nullif(assignment.shift_end, '')::time,
        coalesce(assignment.is_active, true)
      )
      returning id into saved_assignment_id;
    else
      update public.clinical_staff_assignments
      set department_id = nullif(assignment.department_id, '')::uuid,
          ward_id = nullif(assignment.ward_id, '')::uuid,
          wing = nullif(trim(assignment.wing), ''),
          room_id = nullif(assignment.room_id, '')::uuid,
          bed_id = nullif(assignment.bed_id, '')::uuid,
          reporting_head_nurse_id =
            nullif(assignment.reporting_head_nurse_id, '')::uuid,
          doctor_id = nullif(assignment.doctor_id, '')::uuid,
          shift_name = nullif(trim(assignment.shift_name), ''),
          shift_start = nullif(assignment.shift_start, '')::time,
          shift_end = nullif(assignment.shift_end, '')::time,
          is_active = coalesce(assignment.is_active, true)
      where id = assignment.id
        and staff_profile_id = target_staff
      returning id into saved_assignment_id;
      if not found then
        raise exception 'Assignment does not belong to this staff account';
      end if;
    end if;

    delete from public.clinical_staff_shifts
    where assignment_id = saved_assignment_id;

    for shift in
      select * from jsonb_to_recordset(
        coalesce(assignment.shifts, '[]'::jsonb)
      ) as s(
        weekday smallint,
        shift_name text,
        starts_at text,
        ends_at text,
        is_active boolean
      )
    loop
      insert into public.clinical_staff_shifts (
        assignment_id, weekday, shift_name, starts_at, ends_at, is_active
      ) values (
        saved_assignment_id, shift.weekday, trim(shift.shift_name),
        shift.starts_at::time, shift.ends_at::time,
        coalesce(shift.is_active, true)
      );
    end loop;
  end loop;
end;
$$;

revoke all on function public.save_clinical_staff_assignments(uuid, jsonb, jsonb)
  from public;
grant execute on function public.save_clinical_staff_assignments(uuid, jsonb, jsonb)
  to authenticated;

create or replace function public.enforce_doctor_consultant_link()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_role text;
begin
  if new.staff_profile_id is null then
    return new;
  end if;
  expected_role := case
    when lower(trim(new.category)) in ('mo', 'medical officer')
      then 'medical_officer'
    else 'consultant'
  end;
  if not exists (
    select 1
    from public.staff_profiles as sp
    where sp.id = new.staff_profile_id
      and sp.role = expected_role
  ) then
    raise exception 'Doctor type requires a matching staff account role';
  end if;
  return new;
end;
$$;

drop trigger if exists doctors_require_consultant_account on public.doctors;
create trigger doctors_require_consultant_account
  before insert or update of staff_profile_id, category on public.doctors
  for each row execute function public.enforce_doctor_consultant_link();

create or replace function public.prevent_role_change_for_linked_doctor()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1
    from public.doctors as d
    where d.staff_profile_id = new.id
      and new.role is distinct from case
        when lower(trim(d.category)) in ('mo', 'medical officer')
          then 'medical_officer'
        else 'consultant'
      end
  ) then
    raise exception 'Unlink the doctor profile before changing this account role';
  end if;
  return new;
end;
$$;

revoke all on function public.enforce_doctor_consultant_link() from public;
revoke all on function public.prevent_role_change_for_linked_doctor() from public;

notify pgrst, 'reload schema';
