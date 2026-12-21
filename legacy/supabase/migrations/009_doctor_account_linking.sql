-- Enforce consultant-to-doctor ownership and add optional doctor registry details.
alter table public.doctors
  add column if not exists qualification text,
  add column if not exists registration_number text,
  add column if not exists consultation_fee numeric,
  add column if not exists contact_phone text,
  add column if not exists availability text;

create unique index if not exists doctors_staff_profile_id_unique
  on public.doctors (staff_profile_id)
  where staff_profile_id is not null;

create or replace function public.enforce_doctor_consultant_link()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.staff_profile_id is not null and not exists (
    select 1
    from public.staff_profiles as sp
    where sp.id = new.staff_profile_id
      and sp.role = 'consultant'
  ) then
    raise exception 'A doctor profile can only link to a consultant account';
  end if;
  return new;
end;
$$;

create or replace function public.prevent_role_change_for_linked_doctor()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.role <> 'consultant' and exists (
    select 1
    from public.doctors as d
    where d.staff_profile_id = new.id
  ) then
    raise exception 'Unlink the doctor profile before changing this account role';
  end if;
  return new;
end;
$$;

drop trigger if exists doctors_require_consultant_account on public.doctors;
create trigger doctors_require_consultant_account
  before insert or update of staff_profile_id on public.doctors
  for each row execute function public.enforce_doctor_consultant_link();

drop trigger if exists staff_role_preserve_doctor_link on public.staff_profiles;
create trigger staff_role_preserve_doctor_link
  before update of role on public.staff_profiles
  for each row execute function public.prevent_role_change_for_linked_doctor();

revoke all on function public.enforce_doctor_consultant_link() from public;
revoke all on function public.prevent_role_change_for_linked_doctor() from public;

create or replace function public.admin_doctor_columns()
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result text[];
begin
  if not public.is_admin() then
    raise exception 'An active administrator account is required';
  end if;
  select array_agg(column_name::text order by ordinal_position)
    into result
  from information_schema.columns
  where table_schema = 'public'
    and table_name = 'doctors';
  return coalesce(result, array[]::text[]);
end;
$$;

revoke all on function public.admin_doctor_columns() from public;
grant execute on function public.admin_doctor_columns() to authenticated;
