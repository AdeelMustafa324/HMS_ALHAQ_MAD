-- Ward setup with bounded bed capacity and per-bed daily rates.

alter table public.beds
  add column if not exists daily_rate numeric(12, 2) not null default 0
    check (daily_rate >= 0);

update public.beds as bed
set daily_rate = room.daily_rate
from public.rooms as room
where bed.room_id = room.id
  and bed.daily_rate = 0
  and room.daily_rate > 0;

alter table public.admissions
  add column if not exists daily_bed_rate numeric(12, 2)
    check (daily_bed_rate is null or daily_bed_rate >= 0);

alter table public.invoice_items
  add column if not exists admission_id uuid
    references public.admissions(id) on delete restrict;

create unique index if not exists invoice_items_admission_unique
  on public.invoice_items(admission_id)
  where admission_id is not null;

create or replace function public.validate_ward_room_capacity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_type text;
  room_count integer;
begin
  if new.ward_id is null then
    return new;
  end if;

  select lower(trim(ward_type))
    into target_type
  from public.wards
  where id = new.ward_id
  for update;
  if not found then
    raise exception 'Room ward does not exist';
  end if;

  if tg_op = 'UPDATE' and old.ward_id = new.ward_id then
    return new;
  end if;

  select count(*) into room_count
  from public.rooms
  where ward_id = new.ward_id
    and id is distinct from new.id;

  if target_type = 'room ward' and room_count >= 10 then
    raise exception 'A Room Ward cannot have more than 10 rooms';
  end if;
  if target_type = 'general' and room_count >= 1 then
    raise exception 'General ward beds are managed as one ward capacity';
  end if;
  return new;
end;
$$;

create or replace function public.validate_ward_bed_capacity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_ward_id uuid;
  target_type text;
  total_beds integer;
  room_beds integer;
begin
  select ward_id into target_ward_id
  from public.rooms
  where id = new.room_id;
  if target_ward_id is null then
    return new;
  end if;

  select lower(trim(ward_type))
    into target_type
  from public.wards
  where id = target_ward_id
  for update;

  if tg_op = 'UPDATE' and old.room_id = new.room_id then
    select count(*) into total_beds
    from public.beds as bed
    join public.rooms as room on room.id = bed.room_id
    where room.ward_id = target_ward_id
      and bed.id is distinct from new.id;
  else
    select count(*) into total_beds
    from public.beds as bed
    join public.rooms as room on room.id = bed.room_id
    where room.ward_id = target_ward_id;
  end if;

  if total_beds >= 50 then
    raise exception 'A ward cannot have more than 50 beds';
  end if;

  if target_type = 'room ward' then
    if tg_op = 'UPDATE' and old.room_id = new.room_id then
      select count(*) into room_beds
      from public.beds
      where room_id = new.room_id
        and id is distinct from new.id;
    else
      select count(*) into room_beds
      from public.beds
      where room_id = new.room_id;
    end if;
    if room_beds >= 2 then
      raise exception 'A Room Ward room cannot have more than 2 beds';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists rooms_enforce_ward_capacity on public.rooms;
create trigger rooms_enforce_ward_capacity
  before insert or update of ward_id on public.rooms
  for each row execute function public.validate_ward_room_capacity();

drop trigger if exists beds_enforce_ward_capacity on public.beds;
create trigger beds_enforce_ward_capacity
  before insert or update of room_id on public.beds
  for each row execute function public.validate_ward_bed_capacity();

create or replace function public.sync_room_bed_daily_rate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.daily_rate is distinct from old.daily_rate then
    update public.beds
    set daily_rate = new.daily_rate
    where room_id = new.id
      and daily_rate is distinct from new.daily_rate;
  end if;
  return new;
end;
$$;

drop trigger if exists rooms_sync_bed_daily_rate on public.rooms;
create trigger rooms_sync_bed_daily_rate
  after update of daily_rate on public.rooms
  for each row execute function public.sync_room_bed_daily_rate();

create or replace function public.admin_create_ward_with_capacity(
  ward_data jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_ward_id uuid;
  room_row record;
  new_room_id uuid;
  room_number text;
  room_bed_count integer;
  bed_count integer;
  daily_bed_fee numeric;
  ward_type text;
  ward_name text;
  ward_status text;
  total_beds integer := 0;
  bed_index integer;
begin
  if not public.is_admin() then
    raise exception 'An active administrator account is required';
  end if;
  if coalesce(jsonb_typeof(ward_data), '') <> 'object' then
    raise exception 'Ward details must be an object';
  end if;

  ward_name := nullif(trim(ward_data ->> 'name'), '');
  ward_type := lower(trim(coalesce(ward_data ->> 'ward_type', '')));
  ward_status := coalesce(nullif(ward_data ->> 'status', ''), 'active');
  if ward_name is null or length(ward_name) > 120 then
    raise exception 'Ward name is required and must be 120 characters or fewer';
  end if;
  if ward_type not in ('general', 'room ward') then
    raise exception 'Ward type must be General or Room Ward';
  end if;
  if ward_status not in ('active', 'inactive', 'maintenance') then
    raise exception 'Ward status is invalid';
  end if;

  insert into public.wards (name, ward_type, status)
  values (
    ward_name,
    case when ward_type = 'room ward' then 'Room Ward' else 'General' end,
    ward_status
  )
  returning id into new_ward_id;

  if ward_type = 'general' then
    if coalesce(jsonb_typeof(ward_data -> 'bed_count'), '') <> 'number'
        or coalesce(jsonb_typeof(ward_data -> 'daily_bed_fee'), '') <> 'number' then
      raise exception 'General wards require a bed count and daily bed fee';
    end if;
    bed_count := (ward_data ->> 'bed_count')::integer;
    daily_bed_fee := (ward_data ->> 'daily_bed_fee')::numeric;
    if bed_count < 1 or bed_count > 50 then
      raise exception 'A General ward must have between 1 and 50 beds';
    end if;
    if daily_bed_fee < 0 then
      raise exception 'Daily bed fee cannot be negative';
    end if;

    insert into public.rooms (
      ward_id, room_number, room_type, daily_rate, status
    ) values (
      new_ward_id,
      'WARD-' || upper(substr(replace(new_ward_id::text, '-', ''), 1, 8)),
      'General ward beds',
      daily_bed_fee,
      case when ward_status = 'active' then 'available' else ward_status end
    )
    returning id into new_room_id;

    for bed_index in 1..bed_count loop
      insert into public.beds (
        room_id, bed_number, daily_rate, status
      ) values (
        new_room_id,
        'B' || lpad(bed_index::text, 2, '0'),
        daily_bed_fee,
        case when ward_status = 'active' then 'available' else ward_status end
      );
    end loop;
    return new_ward_id;
  end if;

  if coalesce(jsonb_typeof(ward_data -> 'rooms'), '') <> 'array' then
    raise exception 'Room Ward requires a list of rooms';
  end if;
  if jsonb_array_length(ward_data -> 'rooms') < 1
      or jsonb_array_length(ward_data -> 'rooms') > 10 then
    raise exception 'A Room Ward must have between 1 and 10 rooms';
  end if;

  for room_row in
    select * from jsonb_to_recordset(ward_data -> 'rooms') as r(
      room_number text,
      bed_count integer,
      daily_bed_fee numeric
    )
  loop
    room_number := nullif(trim(room_row.room_number), '');
    room_bed_count := room_row.bed_count;
    daily_bed_fee := room_row.daily_bed_fee;
    if room_number is null or length(room_number) > 80 then
      raise exception 'Each room requires a name of 80 characters or fewer';
    end if;
    if room_bed_count is null or room_bed_count < 1 or room_bed_count > 2 then
      raise exception 'Each room must have one or two beds';
    end if;
    if daily_bed_fee is null or daily_bed_fee < 0 then
      raise exception 'Each room requires a non-negative daily bed fee';
    end if;
    total_beds := total_beds + room_bed_count;
    if total_beds > 50 then
      raise exception 'A ward cannot have more than 50 beds';
    end if;

    insert into public.rooms (
      ward_id, room_number, room_type, daily_rate, status
    ) values (
      new_ward_id, room_number, 'Patient room', daily_bed_fee,
      case when ward_status = 'active' then 'available' else ward_status end
    )
    returning id into new_room_id;

    for bed_index in 1..room_bed_count loop
      insert into public.beds (
        room_id, bed_number, daily_rate, status
      ) values (
        new_room_id,
        'B' || lpad(bed_index::text, 2, '0'),
        daily_bed_fee,
        case when ward_status = 'active' then 'available' else ward_status end
      );
    end loop;
  end loop;

  return new_ward_id;
end;
$$;

revoke all on function public.admin_create_ward_with_capacity(jsonb)
  from public;
grant execute on function public.admin_create_ward_with_capacity(jsonb)
  to authenticated;
revoke all on function public.validate_ward_room_capacity() from public;
revoke all on function public.validate_ward_bed_capacity() from public;
revoke all on function public.sync_room_bed_daily_rate() from public;

create or replace function public.guard_admission_bed_billing()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_bed_rate numeric(12, 2);
begin
  if tg_op = 'INSERT' then
    if new.status = 'discharged' then
      raise exception 'Create an admission first, then discharge it to bill the bed stay';
    end if;
    if new.status = 'admitted' then
      select daily_rate into current_bed_rate
      from public.beds
      where id = new.bed_id;
      new.daily_bed_rate := current_bed_rate;
    end if;
    return new;
  end if;

  if old.status = 'discharged' then
    if exists (
      select 1
      from public.invoice_items
      where admission_id = old.id
    ) and (
      new.status is distinct from old.status
      or new.bed_id is distinct from old.bed_id
      or new.patient_id is distinct from old.patient_id
      or new.encounter_id is distinct from old.encounter_id
      or new.admitted_at is distinct from old.admitted_at
      or new.discharged_at is distinct from old.discharged_at
    ) then
      raise exception 'A billed discharge cannot be changed; request a billing correction';
    end if;
    if new.status = 'admitted' then
      select daily_rate into current_bed_rate
      from public.beds
      where id = new.bed_id;
      new.daily_bed_rate := current_bed_rate;
    else
      new.daily_bed_rate := old.daily_bed_rate;
    end if;
    return new;
  end if;

  if new.status = 'discharged' then
    if old.status <> 'admitted' then
      raise exception 'Only an active admission can be discharged and billed';
    end if;
    new.discharged_at := coalesce(new.discharged_at, now());
    if new.discharged_at < new.admitted_at then
      raise exception 'Discharge time cannot be earlier than admission time';
    end if;
    select daily_rate into current_bed_rate
    from public.beds
    where id = new.bed_id;
    new.daily_bed_rate := coalesce(old.daily_bed_rate, current_bed_rate);
  elsif new.status = 'admitted' and old.status <> 'admitted' then
    select daily_rate into current_bed_rate
    from public.beds
    where id = new.bed_id;
    new.daily_bed_rate := current_bed_rate;
  else
    new.daily_bed_rate := old.daily_bed_rate;
  end if;
  return new;
end;
$$;

drop trigger if exists admissions_00_billing_guard on public.admissions;
create trigger admissions_00_billing_guard
  before insert or update on public.admissions
  for each row execute function public.guard_admission_bed_billing();

create or replace function public.create_admission_bed_invoice()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  stay_days integer;
  bed_rate numeric(12, 2);
  charge_total numeric(12, 2);
  new_invoice_id uuid;
  invoice_code text;
  bed_label text;
  room_label text;
  ward_label text;
  admitted_date date;
  discharged_date date;
begin
  if tg_op <> 'UPDATE'
      or old.status <> 'admitted'
      or new.status <> 'discharged' then
    return new;
  end if;

  admitted_date := (new.admitted_at at time zone 'Asia/Karachi')::date;
  discharged_date := (new.discharged_at at time zone 'Asia/Karachi')::date;
  stay_days := greatest(1, discharged_date - admitted_date + 1);
  bed_rate := coalesce(new.daily_bed_rate, 0);
  charge_total := round(bed_rate * stay_days, 2);
  invoice_code := 'BED-' || upper(replace(new.id::text, '-', ''));

  select bed.bed_number, room.room_number, ward.name
    into bed_label, room_label, ward_label
  from public.beds as bed
  join public.rooms as room on room.id = bed.room_id
  left join public.wards as ward on ward.id = room.ward_id
  where bed.id = new.bed_id;

  insert into public.invoices (
    invoice_number, patient_id, encounter_id, created_by,
    subtotal, discount, total, status, issued_at
  ) values (
    invoice_code, new.patient_id, new.encounter_id, new.admitted_by,
    charge_total, 0, charge_total, 'unpaid', now()
  )
  returning id into new_invoice_id;

  insert into public.invoice_items (
    invoice_id, admission_id, description, quantity, unit_amount, line_total
  ) values (
    new_invoice_id,
    new.id,
    format(
      'Bed stay: %s / %s / %s, %s to %s (%s day(s))',
      coalesce(ward_label, 'Ward'),
      coalesce(room_label, 'Room'),
      coalesce(bed_label, 'Bed'),
      admitted_date,
      discharged_date,
      stay_days
    ),
    stay_days,
    bed_rate,
    charge_total
  );
  return new;
end;
$$;

drop trigger if exists admissions_create_bed_invoice on public.admissions;
create trigger admissions_create_bed_invoice
  after update on public.admissions
  for each row execute function public.create_admission_bed_invoice();

revoke all on function public.guard_admission_bed_billing() from public;
revoke all on function public.create_admission_bed_invoice() from public;

notify pgrst, 'reload schema';
