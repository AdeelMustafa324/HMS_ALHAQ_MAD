-- Incremental upgrade after 114. Existing beds and allocations are retained.
begin;
set local lock_timeout='5s';
select security.command_lock();

create function hospital.infer_department_type(n text,c text) returns text
language sql immutable set search_path='' as $$
 select case
   when concat_ws(' ',n,c) ~* '\m(labs?|laborator(y|ies)|pathology|microbiology|biochemistry|haematology|hematology)\M' then 'laboratory'
   when concat_ws(' ',n,c) ~* '\m(billing|finance|admin|administration|pharmacy|accounts|hr|imaging|radiology|maintenance|reception|support)\M' then 'support'
   else 'clinical' end
$$;
alter table hospital.departments add column department_type text not null default 'clinical'
  check (department_type in ('clinical','laboratory','support'));
update hospital.departments set department_type=hospital.infer_department_type(name,code)
  where hospital.infer_department_type(name,code)<>'clinical';
alter table hospital.rooms add column bed_capacity integer not null default 4;
update hospital.rooms r set bed_capacity=b.n from (
  select room_id,count(*)::integer n from hospital.beds group by room_id having count(*)>4
) b where b.room_id=r.id;
-- An installation with rooms over the setup limit needs explicit review.
alter table hospital.rooms add constraint room_capacity_range check (bed_capacity between 1 and 50);

create function hospital.guard_setup() returns trigger
language plpgsql security definer set search_path='' as $$
declare obj jsonb:=to_jsonb(new); v text; kind text; capacity integer;
begin
  if tg_table_name in ('departments','services','wards') then
    if length(new.name) not between 2 and 80 or new.name !~ '[[:alpha:]]'
        or new.name ~* '([[:alpha:]])\1{3,}' or new.name ~ '[^[:space:]]{33}'
        or new.name ~ '[[:cntrl:]]' then raise exception 'Check the name and use 2 to 80 characters.'; end if;
    if tg_table_name in ('departments','services') then
      v:=obj->>'code';
      if length(v)>16 or v !~ '^[A-Za-z0-9]+([-_][A-Za-z0-9]+)*$' or v ~* '([a-z])\1{3,}' then
        raise exception 'Enter a short code such as LAB-01.';
      end if;
    end if;
  end if;
  if tg_table_name='departments' then
    kind:=hospital.infer_department_type(new.name,new.code);
    if kind<>'clinical' then new.department_type:=kind; end if;
    if (new.department_type<>'clinical' or new.status<>'active') and exists(
      select from hospital.wards w where w.department_id=new.id and w.status='active'
    ) then raise exception 'Move or deactivate active wards before changing this department.'; end if;
  elsif tg_table_name in ('wards','services') then
    select department_type into kind from hospital.departments where id=new.department_id and status='active' for update;
    if kind is null then raise exception 'Choose an active department.';end if;
    if tg_table_name='wards' then
      if kind<>'clinical' and new.status='active' then raise exception 'Wards require an active clinical department.';end if;
    else
      if new.price not between 0 and 9999999.99 then raise exception 'Check the service price.';end if;
      if (new.type='lab' and kind<>'laboratory') or (new.type in ('consultation','procedure') and kind<>'clinical')
        then raise exception 'Choose a department matching the service type.';end if;
    end if;
  elsif tg_table_name='rooms' then
    if new.room_number !~ '^[A-Za-z]{1,3}$|^([A-Za-z]{1,5}-?)?[0-9]{1,4}[A-Za-z]?$'
        or new.room_number ~ '^0+$' or length(new.room_number)>10 or new.room_number ~* '([a-z])\1{3,}'
        then raise exception 'Choose a short room number.';end if;
    if new.category not in ('general','private','semi_private','isolation','icu','hdu','emergency','other')
        then raise exception 'Choose a valid room category.';end if;
    if new.daily_rate not between 0 and 999999.99 then raise exception 'Check the daily rate.';end if;
    if not exists(select from hospital.wards w join hospital.departments d on d.id=w.department_id
       where w.id=new.ward_id and w.status='active' and d.status='active' and d.department_type='clinical')
       then raise exception 'Choose an active clinical ward.'; end if;
    if tg_op='UPDATE' and (select count(*) from hospital.beds where room_id=new.id)>new.bed_capacity
       then raise exception 'Move beds before reducing room capacity.'; end if;
    if exists(select from hospital.rooms r where r.ward_id=new.ward_id and r.id<>new.id and upper(r.room_number)=upper(new.room_number))
       then raise exception 'Room number already in use in this ward.';end if;
  elsif tg_table_name='beds' then
    if new.bed_number !~ '^[A-Za-z]{1,3}$|^([A-Za-z]{1,5}-?)?[0-9]{1,3}[A-Za-z]?$'
        or new.bed_number ~ '^0+$' or length(new.bed_number)>8 or new.bed_number ~* '([a-z])\1{3,}'
        then raise exception 'Choose a short bed number.';end if;
    -- Serialize both inserts and moves on the destination row. An upsert
    -- must exclude its own ID, even in the BEFORE INSERT part of a retry.
    select r.bed_capacity into capacity from hospital.rooms r
      join hospital.wards w on w.id=r.ward_id join hospital.departments d on d.id=w.department_id
      where r.id=new.room_id and r.status='active' and w.status='active'
        and d.status='active' and d.department_type='clinical' for update of r;
    if capacity is null then raise exception 'Choose a room in an active clinical ward.';end if;
    if (select count(*) from hospital.beds where room_id=new.room_id and id<>new.id)>=capacity
       then raise exception 'Room full. Choose another room.';end if;
    if exists(select from hospital.beds where room_id=new.room_id and id<>new.id and upper(bed_number)=upper(new.bed_number))
       then raise exception 'Bed number already in use in this room.';end if;
  end if;
  return new;
end;
$$;
create trigger department_setup before insert or update of name,code,status,department_type on hospital.departments for each row execute function hospital.guard_setup();
create trigger service_setup before insert or update of name,code,price,type,department_id,status on hospital.services for each row execute function hospital.guard_setup();
create trigger ward_setup before insert or update on hospital.wards for each row execute function hospital.guard_setup();
create trigger room_setup before insert or update on hospital.rooms for each row execute function hospital.guard_setup();
create trigger bed_setup before insert or update on hospital.beds for each row execute function hospital.guard_setup();

-- Keep the existing dispatcher, including its permissions, idempotency and audit.
create or replace function hospital.hms_command(p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare saved jsonb; prior boolean; target uuid; cap integer; kind text;
begin
  if p_action not in ('save_room','save_department') then
    return security.execute_command('hospital',p_action,p_payload);
  end if;
  perform security.command_lock();
  perform security.require_role(array['admin']);
  select exists(select from security.audit_logs where user_id=auth.uid()
    and action='command' and record_key=p_payload->>'request_id') into prior;
  saved:=security.execute_command('hospital',p_action,p_payload);
  target:=(saved->>'id')::uuid;
  if p_action='save_room' then
    if not prior and p_payload ? 'bed_capacity' then
      if coalesce(p_payload->>'bed_capacity','') !~ '^([1-9]|[1-4][0-9]|50)$' then
        raise exception 'Use 1 to 50 beds per room.';
      end if;
      cap:=(p_payload->>'bed_capacity')::integer;
      update hospital.rooms set bed_capacity=cap where id=target and bed_capacity<>cap;
    end if;
    return saved||jsonb_build_object('bed_capacity',(select bed_capacity from hospital.rooms where id=target));
  end if;
  if not prior and p_payload ? 'department_type' then
    kind:=p_payload->>'department_type';
    if kind is null or kind not in ('clinical','laboratory','support') or
       hospital.infer_department_type(p_payload->>'name',p_payload->>'code') not in ('clinical',kind) then
      raise exception 'Choose a matching department type.';
    end if;
    update hospital.departments set department_type=kind where id=target and department_type<>kind;
  end if;
  return saved||jsonb_build_object('department_type',(select department_type from hospital.departments where id=target));
end;
$$;
revoke all on function hospital.guard_setup(),hospital.infer_department_type(text,text) from public,anon,authenticated;
revoke all on function hospital.hms_command(text,jsonb) from public,anon;
grant execute on function hospital.hms_command(text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
