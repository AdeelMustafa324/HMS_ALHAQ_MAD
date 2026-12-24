-- After 126. Do not guess the meaning of legacy labels or round existing quantities.
begin;
set local lock_timeout='5s';
select security.command_lock();
lock table hospital.rooms, clinical.clinical_order_items, finance.invoice_items in access exclusive mode;

do $$
begin
  if exists(select from hospital.rooms where room_number !~ '^[1-9][0-9]{0,3}$') then
    raise exception 'Resolve nonnumeric, zero-padded or out-of-range room numbers per ward before migration 127.';
  end if;
  if exists(select from (
      select quantity from clinical.clinical_order_items union all select quantity from finance.invoice_items
    ) q where quantity<>round(quantity,4) or abs(quantity)>=10000000000) then
    raise exception 'Review quantities that cannot be represented exactly as numeric(14,4) before migration 127.';
  end if;
end $$;

-- PostgreSQL requires removing dependent views before changing a column type.
-- Snapshot only these known invoker views, in dependency order. No CASCADE.
create temporary table restore_127 on commit drop as
select v.seq, v.name, pg_get_viewdef(c.oid) definition, c.relowner, c.relacl, c.reloptions,
       obj_description(c.oid,'pg_class') description
from unnest(array[
  'patient.bed_board','patient.available_beds','patient.allocation_board',
  'clinical.item_board','clinical.nursing_tasks','clinical.encounter_timeline','clinical.medication_round',
  'finance.line_board','finance.invoice_dues',
  'finance.outstanding_dues','finance.invoice_review','patient.bed_history','patient.bed_choices',
  'clinical.procedure_board','clinical.medication_history','clinical.dose_review_board','clinical.transition_review'
]) with ordinality v(name,seq) join pg_class c on c.oid=v.name::regclass;

do $$
declare v record;
begin
  for v in select * from restore_127 order by seq desc loop
    if v.reloptions is distinct from array['security_invoker=true']
       or v.relowner<>current_user::regrole or exists(
         select from pg_attribute where attrelid=v.name::regclass and attacl is not null
       ) then raise exception 'Review ownership, options and grants for %',v.name; end if;
    execute format('drop view %s',v.name);
  end loop;
end $$;

alter table hospital.rooms alter column room_number type integer using room_number::integer,
  add constraint room_number_range check (room_number between 1 and 9999);
alter table clinical.clinical_order_items alter column quantity type numeric(14,4);
alter table finance.invoice_items alter column quantity type numeric(14,4);

do $$
declare v record; g record;
begin
  for v in select * from restore_127 order by seq loop
    execute format('create view %s with(security_invoker=true) as %s',v.name,v.definition);
    -- Clear any default grants before restoring exactly the original readers.
    for g in select distinct grantee from pg_class c,aclexplode(c.relacl)
             where c.oid=v.name::regclass and grantee<>c.relowner loop
      execute format('revoke all on %s from %s',v.name,
        case when g.grantee=0 then 'public' else g.grantee::regrole::text end);
    end loop;
    for g in select * from aclexplode(v.relacl) where grantee<>v.relowner loop
      if g.privilege_type<>'SELECT' or g.is_grantable or g.grantee=0 or g.grantor<>v.relowner then
        raise exception 'Review nonstandard privileges for %',v.name;
      end if;
      execute format('grant select on %s to %s',v.name,g.grantee::regrole);
    end loop;
    if v.description is not null then execute format('comment on view %s is %L',v.name,v.description); end if;
  end loop;
end $$;

-- Preserve the existing dispatcher, audit, retry and role checks. Require the
-- reviewed source fragments to match before modifying the installed functions.
do $migration$
declare
  src text; marker text; first_pos int; next_pos int;
begin
  src:=pg_get_functiondef('security.execute_command(text,text,jsonb)'::regprocedure);
  marker:='for k,v in select * from jsonb_each(p_payload) loop';
  if strpos(src,marker)=0 then raise exception 'Unexpected input validator'; end if;
  execute replace(src,marker,$patch$
  if p_schema='hospital' and p_action='save_room' then
    if coalesce(p_payload->>'room_number','') !~ '^[1-9][0-9]{0,3}$' then
      raise exception 'Enter a room number from 1 to 9999 without leading zeros.';
    end if;
    -- Older clients send a digit string. Keep one representation for retries.
    p_payload:=jsonb_set(p_payload,'{room_number}',to_jsonb(p_payload->>'room_number'));
  elsif p_schema='clinical' and p_action in ('add_order_item','edit_order_item')
      and p_payload->>'quantity' is not null and
      (p_payload->>'quantity' !~ '^[0-9]{1,10}([.][0-9]{1,4})?$' or (p_payload->>'quantity')::numeric<=0) then
    raise exception 'Use a positive quantity with up to 10 digits and 4 decimal places.';
  end if;
  $patch$||marker);

  src:=pg_get_functiondef('security.execute_command_v1(text,text,jsonb)'::regprocedure);
  marker:='security.required_text(p_payload,''room_number'')';
  if strpos(src,marker)=0 then raise exception 'Unexpected room dispatcher'; end if;
  execute replace(src,marker,marker||'::integer');

  src:=pg_get_functiondef('hospital.guard_setup()'::regprocedure);
  first_pos:=strpos(src,'if new.room_number !~');
  next_pos:=strpos(src,'if new.category not in');
  marker:='upper(r.room_number)=upper(new.room_number)';
  if first_pos=0 or next_pos<=first_pos or strpos(src,marker)=0 then
    raise exception 'Unexpected room setup guard';
  end if;
  -- The NOT NULL and range constraints now replace the old label regex.
  src:=left(src,first_pos-1)||substr(src,next_pos);
  execute replace(src,marker,'r.room_number=new.room_number');
end $migration$;

notify pgrst,'reload schema';
commit;
