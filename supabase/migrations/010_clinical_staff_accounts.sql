-- Clinical staff account metadata and assignments.

alter table public.roles
  drop constraint roles_name_check;

alter table public.roles
  add constraint roles_name_check
  check (name in (
    'admin',
    'receptionist',
    'consultant',
    'lab',
    'nurse',
    'head_nurse',
    'medical_officer'
  ));

insert into public.roles (name, display_name)
values
  ('nurse', 'Nurse'),
  ('head_nurse', 'Head Nurse'),
  ('medical_officer', 'Medical Officer')
on conflict (name) do update
set display_name = excluded.display_name;

alter table public.staff_profiles
  add column if not exists contact_phone text;

create table public.clinical_staff_assignments (
  id uuid primary key default gen_random_uuid(),
  staff_profile_id uuid not null
    references public.staff_profiles(id) on delete cascade,
  assignment_role text not null
    check (assignment_role in ('nurse', 'head_nurse', 'medical_officer')),
  department_id uuid references public.departments(id) on delete set null,
  ward_id uuid references public.wards(id) on delete set null,
  wing text,
  room_id uuid references public.rooms(id) on delete set null,
  bed_id uuid references public.beds(id) on delete set null,
  reporting_head_nurse_id uuid
    references public.staff_profiles(id) on delete restrict,
  doctor_id uuid references public.doctors(id) on delete set null,
  shift_name text,
  shift_start time,
  shift_end time,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint clinical_staff_room_requires_ward
    check (room_id is null or ward_id is not null),
  constraint clinical_staff_bed_requires_room
    check (bed_id is null or room_id is not null),
  constraint clinical_staff_shift_pair
    check ((shift_start is null) = (shift_end is null)),
  constraint clinical_staff_role_fields check (
    (assignment_role = 'nurse'
      and ward_id is not null
      and reporting_head_nurse_id is not null
      and department_id is null
      and doctor_id is null)
    or
    (assignment_role = 'head_nurse'
      and ward_id is not null
      and reporting_head_nurse_id is null
      and department_id is null
      and doctor_id is null)
    or
    (assignment_role = 'medical_officer'
      and department_id is not null
      and reporting_head_nurse_id is null)
  )
);

create index clinical_staff_assignments_staff_idx
  on public.clinical_staff_assignments(staff_profile_id, is_active);
create index clinical_staff_assignments_scope_idx
  on public.clinical_staff_assignments(ward_id, wing, room_id, bed_id)
  where is_active;
create index clinical_staff_assignments_head_nurse_idx
  on public.clinical_staff_assignments(reporting_head_nurse_id)
  where is_active;
create index clinical_staff_assignments_department_idx
  on public.clinical_staff_assignments(department_id)
  where is_active;
create unique index clinical_staff_active_doctor_link_idx
  on public.clinical_staff_assignments(doctor_id)
  where doctor_id is not null and is_active;

create or replace function public.validate_clinical_staff_assignment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  staff_role text;
  room_ward uuid;
  room_status text;
  bed_room uuid;
  bed_status text;
  head_scope record;
begin
  select sp.role into staff_role
  from public.staff_profiles as sp
  where sp.id = new.staff_profile_id;

  if staff_role is distinct from new.assignment_role then
    raise exception 'Assignment role must match an active staff profile';
  end if;

  if new.room_id is not null then
    select r.ward_id, r.status into room_ward, room_status
    from public.rooms as r
    where r.id = new.room_id;
    if not found or room_ward is distinct from new.ward_id then
      raise exception 'Room must belong to the assigned ward';
    end if;
    if room_status in ('maintenance', 'inactive') then
      raise exception 'A room under maintenance or inactive cannot be assigned';
    end if;
  end if;

  if new.bed_id is not null then
    select b.room_id, b.status into bed_room, bed_status
    from public.beds as b
    where b.id = new.bed_id;
    if not found or bed_room is distinct from new.room_id then
      raise exception 'Bed must belong to the assigned room';
    end if;
    if bed_status in ('maintenance', 'inactive') then
      raise exception 'A bed under maintenance or inactive cannot be assigned';
    end if;
  end if;

  if new.assignment_role = 'nurse' then
    select a.ward_id, a.wing, a.room_id, a.is_active
      into head_scope
    from public.clinical_staff_assignments as a
    join public.staff_profiles as sp on sp.id = a.staff_profile_id
    where a.staff_profile_id = new.reporting_head_nurse_id
      and a.assignment_role = 'head_nurse'
      and a.is_active
      and sp.status = 'active'
      and a.ward_id = new.ward_id
      and (a.wing is null or lower(a.wing) = lower(coalesce(new.wing, '')))
      and (a.room_id is null or a.room_id = new.room_id)
    limit 1;
    if not found then
      raise exception 'Reporting Head Nurse must supervise this ward and scope';
    end if;
  end if;

  if new.assignment_role = 'head_nurse' and new.is_active then
    perform pg_advisory_xact_lock(
      hashtext('clinical-head-nurse:' || new.ward_id::text)
    );
    if exists (
      select 1
      from public.clinical_staff_assignments as a
      where a.id <> new.id
        and a.assignment_role = 'head_nurse'
        and a.is_active
        and a.ward_id = new.ward_id
        and (a.wing is null or new.wing is null
          or lower(a.wing) = lower(new.wing))
        and (a.room_id is null or new.room_id is null
          or a.room_id = new.room_id)
    ) then
      raise exception 'An active Head Nurse already owns an overlapping scope';
    end if;
  end if;

  if new.assignment_role = 'nurse' and new.is_active then
    if exists (
      select 1
      from public.clinical_staff_assignments as a
      where a.id <> new.id
        and a.staff_profile_id = new.staff_profile_id
        and a.assignment_role = 'nurse'
        and a.is_active
        and a.ward_id = new.ward_id
        and (a.wing is null or new.wing is null
          or lower(a.wing) = lower(new.wing))
        and (a.room_id is null or new.room_id is null
          or a.room_id = new.room_id)
        and (a.bed_id is null or new.bed_id is null
          or a.bed_id = new.bed_id)
    ) then
      raise exception 'Nurse already has an overlapping active assignment';
    end if;
  end if;

  if new.assignment_role = 'medical_officer'
      and not exists (
        select 1 from public.departments as dep
        where dep.id = new.department_id
          and dep.status = 'active'
      ) then
    raise exception 'Medical Officer must be assigned to an active department';
  end if;

  if new.assignment_role = 'medical_officer'
      and new.doctor_id is not null
      and not exists (
        select 1 from public.doctors as d
        where d.id = new.doctor_id
          and d.department_id = new.department_id
      ) then
    raise exception 'Linked doctor profile must belong to the selected department';
  end if;

  return new;
end;
$$;

create trigger clinical_staff_assignment_validate
  before insert or update on public.clinical_staff_assignments
  for each row execute function public.validate_clinical_staff_assignment();

create or replace function public.prevent_head_nurse_scope_orphan()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  proposed_ward uuid;
  proposed_wing text;
  proposed_room uuid;
  proposed_active boolean;
begin
  if old.assignment_role <> 'head_nurse' or not old.is_active then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    proposed_ward := new.ward_id;
    proposed_wing := new.wing;
    proposed_room := new.room_id;
    proposed_active := new.is_active;
  end if;

  if exists (
    select 1
    from public.clinical_staff_assignments as nurse
    where nurse.assignment_role = 'nurse'
      and nurse.is_active
      and nurse.reporting_head_nurse_id = old.staff_profile_id
      and (
        proposed_active is distinct from true
        or proposed_ward is distinct from nurse.ward_id
        or (proposed_wing is not null
          and lower(proposed_wing) <> lower(coalesce(nurse.wing, '')))
        or (proposed_room is not null
          and proposed_room is distinct from nurse.room_id)
      )
      and not exists (
        select 1
        from public.clinical_staff_assignments as alternate
        where alternate.staff_profile_id = old.staff_profile_id
          and alternate.assignment_role = 'head_nurse'
          and alternate.is_active
          and alternate.id <> old.id
          and alternate.ward_id = nurse.ward_id
          and (alternate.wing is null
            or lower(alternate.wing) = lower(coalesce(nurse.wing, '')))
          and (alternate.room_id is null
            or alternate.room_id = nurse.room_id)
      )
  ) then
    raise exception
      'Reassign supervised nurses before removing or changing this Head Nurse scope';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger clinical_staff_head_nurse_scope_delete_guard
  before delete on public.clinical_staff_assignments
  for each row execute function public.prevent_head_nurse_scope_orphan();
create trigger clinical_staff_head_nurse_scope_update_guard
  before update of ward_id, wing, room_id, is_active
  on public.clinical_staff_assignments
  for each row execute function public.prevent_head_nurse_scope_orphan();

create trigger clinical_staff_assignments_set_updated_at
  before update on public.clinical_staff_assignments
  for each row execute function public.set_updated_at();

alter table public.clinical_staff_assignments enable row level security;

create policy "admins manage clinical staff assignments"
  on public.clinical_staff_assignments for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy "staff read own clinical assignments"
  on public.clinical_staff_assignments for select to authenticated
  using (
    staff_profile_id = (select auth.uid())
    and public.is_active_staff()
  );

create policy "head nurses read supervised nurse assignments"
  on public.clinical_staff_assignments for select to authenticated
  using (
    assignment_role = 'nurse'
    and reporting_head_nurse_id = (select auth.uid())
    and public.current_staff_role() = 'head_nurse'
    and public.is_active_staff()
  );

create policy "head nurses read supervised nurse profiles"
  on public.staff_profiles for select to authenticated
  using (
    role = 'nurse'
    and public.current_staff_role() = 'head_nurse'
    and public.is_active_staff()
    and exists (
      select 1
      from public.clinical_staff_assignments as a
      where a.staff_profile_id = staff_profiles.id
        and a.assignment_role = 'nurse'
        and a.reporting_head_nurse_id = (select auth.uid())
        and a.is_active
    )
  );

create policy "admins update staff profiles"
  on public.staff_profiles for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

grant select, insert, update, delete
  on public.clinical_staff_assignments to authenticated;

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
begin
  if not public.is_admin() then
    raise exception 'An active administrator account is required';
  end if;

  if coalesce(jsonb_typeof(assignment_data), '') <> 'array' then
    raise exception 'Assignments must be an array';
  end if;
  if jsonb_array_length(assignment_data) = 0 then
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
      is_active boolean
    )
  loop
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
      );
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
        and staff_profile_id = target_staff;
      if not found then
        raise exception 'Assignment does not belong to this staff account';
      end if;
    end if;
  end loop;
end;
$$;

revoke all on function public.validate_clinical_staff_assignment() from public;
revoke all on function public.prevent_head_nurse_scope_orphan() from public;
revoke all on function public.save_clinical_staff_assignments(uuid, jsonb, jsonb)
  from public;
grant execute on function public.save_clinical_staff_assignments(uuid, jsonb, jsonb)
  to authenticated;
