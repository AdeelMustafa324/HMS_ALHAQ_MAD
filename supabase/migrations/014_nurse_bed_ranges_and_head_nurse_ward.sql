-- Nurse assignments cover an inclusive, ward-wide bed range. Each ward has
-- at most one active Head Nurse.

alter table public.clinical_staff_assignments
  add column bed_range_start_id uuid
    references public.beds(id),
  add column bed_range_end_id uuid
    references public.beds(id),
  add constraint clinical_staff_bed_range_pair
    check ((bed_range_start_id is null) = (bed_range_end_id is null)),
  add constraint clinical_staff_bed_range_role
    check (
      assignment_role = 'nurse'
      or (bed_range_start_id is null and bed_range_end_id is null)
    );

create index clinical_staff_assignments_bed_range_idx
  on public.clinical_staff_assignments(
    ward_id, bed_range_start_id, bed_range_end_id
  )
  where is_active and assignment_role = 'nurse';

create unique index clinical_staff_one_active_head_nurse_per_ward_idx
  on public.clinical_staff_assignments(ward_id)
  where is_active
    and assignment_role = 'head_nurse'
    and ward_id is not null;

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
begin
  select sp.role into staff_role
  from public.staff_profiles as sp
  where sp.id = new.staff_profile_id;

  if staff_role is distinct from new.assignment_role then
    raise exception 'Assignment role must match the staff profile';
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
    if not exists (
      select 1
      from public.clinical_staff_assignments as a
      join public.staff_profiles as sp on sp.id = a.staff_profile_id
      where a.staff_profile_id = new.reporting_head_nurse_id
        and a.assignment_role = 'head_nurse'
        and a.is_active
        and sp.status = 'active'
        and a.ward_id = new.ward_id
    ) then
      raise exception 'Reporting Head Nurse must be assigned to this ward';
    end if;
  end if;

  if new.assignment_role = 'head_nurse' and new.is_active then
    perform pg_advisory_xact_lock(
      hashtext('clinical-head-nurse:' || new.ward_id::text)
    );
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

create or replace function public.validate_nurse_bed_range()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  start_ward uuid;
  end_ward uuid;
  start_status text;
  end_status text;
  start_room_status text;
  end_room_status text;
  start_position bigint;
  end_position bigint;
  target_bed record;
begin
  if new.assignment_role <> 'nurse' then
    if new.bed_range_start_id is not null
        or new.bed_range_end_id is not null then
      raise exception 'Only Nurses can have a bed range';
    end if;
    return new;
  end if;

  if new.bed_range_start_id is null or new.bed_range_end_id is null then
    if new.is_active then
      raise exception 'An active Nurse requires a start and end bed';
    end if;
    return new;
  end if;

  select r.ward_id, b.status, r.status
    into start_ward, start_status, start_room_status
  from public.beds as b
  join public.rooms as r on r.id = b.room_id
  where b.id = new.bed_range_start_id;
  if not found or start_ward is distinct from new.ward_id then
    raise exception 'Range start bed must belong to the assigned ward';
  end if;

  select r.ward_id, b.status, r.status
    into end_ward, end_status, end_room_status
  from public.beds as b
  join public.rooms as r on r.id = b.room_id
  where b.id = new.bed_range_end_id;
  if not found or end_ward is distinct from new.ward_id then
    raise exception 'Range end bed must belong to the assigned ward';
  end if;

  if start_status in ('maintenance', 'inactive')
      or end_status in ('maintenance', 'inactive')
      or start_room_status in ('maintenance', 'inactive')
      or end_room_status in ('maintenance', 'inactive') then
    raise exception 'Range endpoints must be in active beds and rooms';
  end if;

  if not new.is_active then
    return new;
  end if;

  perform pg_advisory_xact_lock(
    hashtext('clinical-nurse-range:' || new.ward_id::text)
  );

  with ordered_beds as (
    select
      b.id,
      row_number() over (
        order by
          coalesce(
            nullif(regexp_replace(r.room_number, '[^0-9]', '', 'g'), '')::integer,
            0
          ),
          r.room_number,
          coalesce(
            nullif(regexp_replace(b.bed_number, '[^0-9]', '', 'g'), '')::integer,
            0
          ),
          b.bed_number,
          b.id
      ) as position
    from public.beds as b
    join public.rooms as r on r.id = b.room_id
    where r.ward_id = new.ward_id
  )
  select
    max(position) filter (where id = new.bed_range_start_id),
    max(position) filter (where id = new.bed_range_end_id)
  into start_position, end_position
  from ordered_beds;

  if start_position is null or end_position is null
      or start_position > end_position then
    raise exception 'Bed range must be ordered within the assigned ward';
  end if;

  for target_bed in
    with ordered_beds as (
      select
        b.id,
        row_number() over (
          order by
            coalesce(
              nullif(regexp_replace(r.room_number, '[^0-9]', '', 'g'), '')::integer,
              0
            ),
            r.room_number,
            coalesce(
              nullif(regexp_replace(b.bed_number, '[^0-9]', '', 'g'), '')::integer,
              0
            ),
            b.bed_number,
            b.id
        ) as position
      from public.beds as b
      join public.rooms as r on r.id = b.room_id
      where r.ward_id = new.ward_id
    )
    select
      a.id,
      min(ordered_beds.position) filter (
        where ordered_beds.id = a.bed_range_start_id
      ) as existing_start,
      max(ordered_beds.position) filter (
        where ordered_beds.id = a.bed_range_end_id
      ) as existing_end
    from public.clinical_staff_assignments as a
    left join ordered_beds
      on ordered_beds.id in (
        a.bed_range_start_id,
        a.bed_range_end_id
      )
    where a.id <> new.id
      and a.assignment_role = 'nurse'
      and a.is_active
      and a.ward_id = new.ward_id
    group by a.id, a.bed_range_start_id, a.bed_range_end_id
  loop
    if target_bed.existing_start is null
        or target_bed.existing_end is null
        or (
          start_position <= target_bed.existing_end
          and target_bed.existing_start <= end_position
        ) then
      raise exception
        'Nurse bed ranges cannot overlap; resolve existing ward assignments first';
    end if;
  end loop;

  return new;
end;
$$;

create trigger clinical_staff_assignment_range_validate
  before insert or update on public.clinical_staff_assignments
  for each row execute function public.validate_nurse_bed_range();

create or replace function public.is_bed_in_clinical_staff_range(
  target_assignment uuid,
  target_bed uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with assignment as (
    select *
    from public.clinical_staff_assignments
    where id = target_assignment
      and is_active
      and assignment_role = 'nurse'
  ),
  ordered_beds as (
    select
      b.id,
      r.id as room_id,
      r.ward_id,
      row_number() over (
        partition by r.ward_id
        order by
          coalesce(
            nullif(regexp_replace(r.room_number, '[^0-9]', '', 'g'), '')::integer,
            0
          ),
          r.room_number,
          coalesce(
            nullif(regexp_replace(b.bed_number, '[^0-9]', '', 'g') , '')::integer,
            0
          ),
          b.bed_number,
          b.id
      ) as position
    from public.beds as b
    join public.rooms as r on r.id = b.room_id
  )
  select exists (
    select 1
    from assignment as a
    join ordered_beds as target on target.id = target_bed
      and target.ward_id = a.ward_id
    left join ordered_beds as range_start
      on range_start.id = a.bed_range_start_id
      and range_start.ward_id = a.ward_id
    left join ordered_beds as range_end
      on range_end.id = a.bed_range_end_id
      and range_end.ward_id = a.ward_id
    where case
      when a.bed_range_start_id is not null
        then target.position between range_start.position and range_end.position
      else (a.room_id is null or a.room_id = target.room_id)
        and (a.bed_id is null or a.bed_id = target.id)
    end
  )
$$;

create or replace function public.is_clinical_staff_assigned_encounter(
  target_encounter uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.encounters as e
    join public.admissions as a
      on a.encounter_id = e.id
      and a.patient_id = e.patient_id
      and a.status = 'admitted'
    join public.beds as b on b.id = a.bed_id
    join public.rooms as r on r.id = b.room_id
    where e.id = target_encounter
      and public.is_active_staff()
      and (
        (
          public.current_staff_role() in ('nurse', 'head_nurse')
          and exists (
            select 1
            from public.clinical_staff_assignments as assignment
            where assignment.staff_profile_id = (select auth.uid())
              and assignment.assignment_role = public.current_staff_role()
              and assignment.is_active
              and assignment.ward_id = r.ward_id
              and (
                assignment.wing is null
                or lower(assignment.wing) = lower(coalesce(r.wing, ''))
              )
              and (assignment.room_id is null or assignment.room_id = r.id)
              and (
                assignment.assignment_role = 'head_nurse'
                or public.is_bed_in_clinical_staff_range(
                  assignment.id,
                  b.id
                )
              )
          )
        )
        or (
          public.current_staff_role() = 'medical_officer'
          and exists (
            select 1
            from public.clinical_staff_assignments as assignment
            join public.doctors as assigned_doctor
              on assigned_doctor.id = assignment.doctor_id
            join public.doctors as encounter_doctor
              on encounter_doctor.id = e.doctor_id
            where assignment.staff_profile_id = (select auth.uid())
              and assignment.assignment_role = 'medical_officer'
              and assignment.is_active
              and assigned_doctor.status = 'active'
              and assigned_doctor.department_id = assignment.department_id
              and encounter_doctor.department_id = assignment.department_id
              and (
                assignment.doctor_id is null
                or assignment.doctor_id = e.doctor_id
              )
          )
        )
      )
  )
$$;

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
      bed_range_start_id text,
      bed_range_end_id text,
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
        room_id, bed_id, bed_range_start_id, bed_range_end_id,
        reporting_head_nurse_id, doctor_id, shift_name, shift_start,
        shift_end, is_active
      ) values (
        target_staff, target_role,
        nullif(assignment.department_id, '')::uuid,
        nullif(assignment.ward_id, '')::uuid,
        nullif(trim(assignment.wing), ''),
        nullif(assignment.room_id, '')::uuid,
        nullif(assignment.bed_id, '')::uuid,
        nullif(assignment.bed_range_start_id, '')::uuid,
        nullif(assignment.bed_range_end_id, '')::uuid,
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
          bed_range_start_id =
            nullif(assignment.bed_range_start_id, '')::uuid,
          bed_range_end_id =
            nullif(assignment.bed_range_end_id, '')::uuid,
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

revoke all on function public.is_bed_in_clinical_staff_range(uuid, uuid)
  from public;

notify pgrst, 'reload schema';
