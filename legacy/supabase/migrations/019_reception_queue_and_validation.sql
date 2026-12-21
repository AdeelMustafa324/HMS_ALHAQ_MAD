begin;
create function public.active_reception_queue() returns jsonb
language sql stable security invoker set search_path='' as $$
  select coalesce(jsonb_agg(to_jsonb(q) order by q.started_at,q.id),'[]'::jsonb)
  from (
    select e.id,e.patient_id,e.doctor_id,e.token_number,e.status,e.encounter_type,e.started_at,
      p.full_name as patient_name,p.medical_record_number,d.full_name as doctor_name
    from public.encounters e join public.patients p on p.id=e.patient_id
    left join public.doctors d on d.id=e.doctor_id
    where public.current_staff_role() in ('receptionist','admin') and e.status in ('waiting','in_consultation')
      and e.encounter_type in ('opd','emergency')
      and e.started_at >= (date_trunc('day',now() at time zone 'Asia/Karachi') at time zone 'Asia/Karachi')
      and e.started_at < ((date_trunc('day',now() at time zone 'Asia/Karachi') + interval '1 day') at time zone 'Asia/Karachi')
  ) q;
$$;
revoke all on function public.active_reception_queue() from public,anon;
grant execute on function public.active_reception_queue() to authenticated;
alter table public.triage_vitals add constraint triage_measurements_finite check (
  pulse_rate<'Infinity'::numeric and temperature<'Infinity'::numeric and weight_kg<'Infinity'::numeric
);
alter table public.admissions drop constraint admissions_discharge_time,
  add column cancelled_at timestamptz,
  add column closed_by uuid references public.staff_profiles(id) on delete set null;
update public.admissions set cancelled_at=discharged_at,discharged_at=null where status='cancelled';
create function public.stamp_admission_closure() returns trigger language plpgsql set search_path='' as $$
begin
  if tg_op='UPDATE' and old.status in ('cancelled','discharged') then
    if (new.status,new.cancelled_at,new.discharged_at,new.closed_by) is distinct from
       (old.status,old.cancelled_at,old.discharged_at,old.closed_by)
    then raise exception 'This admission is already closed'; end if;
    return new;
  end if;
  if new.status='cancelled' then
    new.cancelled_at:=now(); new.discharged_at:=null;
  end if;
  new.closed_by:=case when new.status<>'admitted' then auth.uid() end;
  return new;
end;
$$;
create trigger admissions_record_closure before insert or update on public.admissions
for each row execute function public.stamp_admission_closure();
create function public.close_inpatient_encounter() returns trigger language plpgsql security definer set search_path='' as $$
begin
  update public.encounters set status=new.status, completed_at=coalesce(new.cancelled_at,new.discharged_at)
  where id=new.encounter_id and patient_id=new.patient_id and encounter_type='inpatient' and status='admitted';
  return null;
end;
$$;
create trigger admissions_close_visit after update of status on public.admissions
for each row when (old.status='admitted' and new.status in ('cancelled','discharged'))
execute function public.close_inpatient_encounter();
alter table public.admissions add constraint admissions_closure_time check (
  (status='admitted' and discharged_at is null and cancelled_at is null) or
  (status='discharged' and discharged_at is not null and discharged_at>=admitted_at and cancelled_at is null) or
  (status='cancelled' and cancelled_at is not null and cancelled_at>=admitted_at and discharged_at is null)
);
alter table public.wards add constraint wards_supported_type check(lower(trim(ward_type)) in ('general','room ward'));
create function public.validate_ward_layout() returns trigger language plpgsql security definer set search_path='' as $$
declare room_count integer; bed_count integer; largest_room integer;
begin
  select count(*),coalesce(sum(n),0),coalesce(max(n),0) into room_count,bed_count,largest_room
  from (select r.id,count(b.id) n from public.rooms r left join public.beds b on b.room_id=r.id
    where r.ward_id=new.id group by r.id) rooms;
  if bed_count>50 or (lower(trim(new.ward_type))='general' and room_count>1)
    or (lower(trim(new.ward_type))='room ward' and (room_count>10 or largest_room>2))
  then raise exception 'Existing rooms or beds exceed capacity for this ward type'; end if;
  return new;
end;
$$;
create trigger wards_validate_layout before update of ward_type on public.wards
for each row execute function public.validate_ward_layout();
-- Validate populated wards as well as future type changes.
do $$
begin
  if exists (select from public.wards w join public.rooms r on r.ward_id=w.id
    left join public.beds b on b.room_id=r.id group by w.id
    having count(b.id)>50 or count(distinct r.id)>case lower(trim(w.ward_type)) when 'general' then 1 else 10 end)
    or exists(select from public.wards w join public.rooms r on r.ward_id=w.id
      join public.beds b on b.room_id=r.id where lower(trim(w.ward_type))='room ward'
      group by r.id having count(*)>2)
  then raise exception 'Review existing ward capacity before migration 019'; end if;
end;
$$;
alter table public.print_logs add column lab_order_id uuid references public.lab_orders(id) on delete restrict,
  add column output_type text check(output_type in ('print','share')),
  add column output_key text, add constraint print_logs_output_unique unique(printed_by,output_key);
alter policy "active staff create print logs" on public.print_logs with check(
  public.is_active_staff() and printed_by=(select auth.uid())
  and lab_order_id is null and output_key is null and output_type is null);
create function public.log_lab_output(target_order uuid, output_kind text, event_key text)
returns void language plpgsql security definer set search_path='' as $$
begin
  if public.current_staff_role() is distinct from 'lab' or output_kind is null or output_kind not in ('print','share')
    or event_key is null or length(event_key) not between 16 and 128 then raise exception 'Invalid laboratory output event'; end if;
  insert into public.print_logs(lab_order_id,patient_id,encounter_id,printed_by,document_type,output_type,output_key)
  select o.id,e.patient_id,e.id,auth.uid(),'lab_report',output_kind,event_key
  from public.lab_orders o join public.encounters e on e.id=o.encounter_id where o.id=target_order and o.status='completed'
  on conflict on constraint print_logs_output_unique do nothing;
  if not found and not exists(select from public.lab_orders where id=target_order and status='completed')
  then raise exception 'Completed laboratory order required'; end if;
end;
$$;
revoke all on function public.log_lab_output(uuid,text,text) from public,anon;
grant execute on function public.log_lab_output(uuid,text,text) to authenticated;
notify pgrst,'reload schema';
commit;
