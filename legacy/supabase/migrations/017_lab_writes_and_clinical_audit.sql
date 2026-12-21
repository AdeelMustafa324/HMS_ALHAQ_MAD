-- Preserve the shared laboratory queue. Lab staff submit results through
-- save_lab_order_results and acknowledge alerts through the attributed RPC.
begin;

drop policy "lab staff update assigned lab orders" on public.lab_orders;
create policy "admins update lab orders" on public.lab_orders for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy "lab staff manage lab results" on public.lab_results;
create policy "admins manage lab results" on public.lab_results for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy "lab staff create critical alerts" on public.critical_alerts;
drop policy "authorized roles acknowledge critical alerts" on public.critical_alerts;
create policy "admins create critical alerts" on public.critical_alerts for insert to authenticated
  with check (public.is_admin());
create policy "admins update critical alerts" on public.critical_alerts for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Serialize submissions on the order. The first completion closes result entry.
create or replace function public.save_lab_order_results(
  target_order uuid,
  result_data jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  selected_test uuid;
  test_name text;
  item jsonb;
  parameter_id uuid;
  parameter_name text;
  result_value text;
  result_number numeric;
  observations_text text;
  reference_low numeric;
  reference_high numeric;
  critical_low numeric;
  critical_high numeric;
  result_flag text;
  result_row_id uuid;
begin
  if public.current_staff_role() <> 'lab' or not public.is_active_staff() then
    raise exception 'An active laboratory account is required';
  end if;
  if coalesce(jsonb_typeof(result_data), '') <> 'array'
     or jsonb_array_length(result_data) = 0 then
    raise exception 'At least one result is required';
  end if;

  select lo.lab_test_id, lt.name
    into selected_test, test_name
  from public.lab_orders as lo
  join public.lab_tests as lt on lt.id = lo.lab_test_id
  where lo.id = target_order
    and lo.status in ('pending', 'in_progress')
  for update of lo;
  if selected_test is null then
    raise exception 'The order is no longer open for result entry; refresh the queue';
  end if;

  for item in select value from jsonb_array_elements(result_data)
  loop
    parameter_id := nullif(item ->> 'lab_test_parameter_id', '')::uuid;
    result_value := nullif(trim(item ->> 'result_value'), '');
    observations_text := nullif(trim(item ->> 'observations'), '');
    if result_value is null then
      raise exception 'Each result must have a value';
    end if;

    reference_low := null;
    reference_high := null;
    critical_low := null;
    critical_high := null;
    result_flag := 'unverified';

    if parameter_id is null then
      if exists (
        select 1 from public.lab_test_parameters as ltp
        where ltp.lab_test_id = selected_test
      ) then
        raise exception 'Select a parameter configured for this test';
      end if;
      parameter_name := test_name;
    else
      select ltp.name, ltp.reference_low, ltp.reference_high,
             ltp.critical_low, ltp.critical_high
        into parameter_name, reference_low, reference_high,
             critical_low, critical_high
      from public.lab_test_parameters as ltp
      where ltp.id = parameter_id
        and ltp.lab_test_id = selected_test;
      if parameter_name is null then
        raise exception 'The parameter does not belong to this test';
      end if;
    end if;

    result_number := null;
    begin
      result_number := result_value::numeric;
    exception when invalid_text_representation then
      result_number := null;
    end;

    if result_number is not null then
      if critical_low is not null and result_number < critical_low then
        result_flag := 'critical_low';
      elsif critical_high is not null and result_number > critical_high then
        result_flag := 'critical_high';
      elsif reference_low is not null and result_number < reference_low then
        result_flag := 'low';
      elsif reference_high is not null and result_number > reference_high then
        result_flag := 'high';
      elsif reference_low is not null or reference_high is not null then
        result_flag := 'normal';
      end if;
    end if;

    insert into public.lab_results (
      lab_order_id, lab_test_parameter_id, parameter_name,
      result_value, flag, observations, entered_by
    ) values (
      target_order, parameter_id, parameter_name,
      result_value, result_flag, observations_text, (select auth.uid())
    )
    on conflict on constraint lab_results_order_parameter_unique do update set
      lab_test_parameter_id = excluded.lab_test_parameter_id,
      result_value = excluded.result_value,
      flag = excluded.flag,
      observations = excluded.observations,
      entered_by = excluded.entered_by
    returning id into result_row_id;

    if result_flag in ('critical_low', 'critical_high') then
      insert into public.critical_alerts (lab_order_id, lab_result_id, message)
      values (
        target_order,
        result_row_id,
        'Critical result for ' || parameter_name || ': ' || result_value
      )
      on conflict (lab_result_id) do update set
        message = excluded.message,
        acknowledged_by = null,
        acknowledged_at = null;
    else
      delete from public.critical_alerts
      where lab_result_id = result_row_id;
    end if;
  end loop;

  update public.lab_orders
  set status = 'completed',
      completed_at = now()
  where id = target_order;
end;
$$;

create function public.acknowledge_critical_alert(target_alert uuid)
returns boolean language plpgsql security definer set search_path = ''
as $$
begin
  update public.critical_alerts as a
  set acknowledged_by = (select auth.uid()), acknowledged_at = now()
  from public.lab_orders as o
  where a.id = target_alert and a.lab_order_id = o.id and a.acknowledged_at is null
    and (public.is_admin()
      or (public.current_staff_role() = 'lab' and o.status <> 'cancelled')
      or public.is_assigned_consultant(o.encounter_id));
  return found;
end;
$$;
revoke all on function public.acknowledge_critical_alert(uuid) from public, anon;
grant execute on function public.acknowledge_critical_alert(uuid) to authenticated;

-- Use the existing changed-column audit format. The private registry uses
-- doctor_id as its primary key. Values of clinical notes and CNICs stay out
-- of the audit payload.
create or replace function public.audit_row_change()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  record_data jsonb;
  changed text[];
  actor uuid := auth.uid();
  actor_name text;
begin
  if tg_op = 'DELETE' then
    record_data := to_jsonb(old);
  else
    record_data := to_jsonb(new);
  end if;
  if tg_op = 'UPDATE' then
    select coalesce(array_agg(k.key), '{}') into changed
    from jsonb_each(record_data) k where to_jsonb(old) -> k.key is distinct from k.value;
  else
    changed := array(select jsonb_object_keys(record_data));
  end if;
  select username into actor_name from public.staff_profiles where id = actor;
  insert into public.audit_logs(actor_id, actor_username, action, table_name, record_id, changed_columns)
  values (actor, actor_name, tg_op, tg_table_name,
    (record_data ->> coalesce(tg_argv[0], 'id'))::uuid, changed);
  return null; -- All installations are AFTER row triggers.
end;
$$;

do $$
declare
  target text;
begin
  foreach target in array array['consultant_encounter_decisions','consultant_documents',
    'clinical_staff_assignments','nursing_vitals','nursing_notes','nursing_fluid_entries',
    'medication_administrations','clinical_order_requests','clinical_staff_shifts']
  loop
    execute format('create trigger %I after insert or update or delete on public.%I
      for each row execute function public.audit_row_change()', target || '_audit_row_change', target);
  end loop;
end;
$$;
create trigger doctor_registry_private_audit_row_change
  after insert or update or delete on public.doctor_registry_private
  for each row execute function public.audit_row_change('doctor_id');

notify pgrst, 'reload schema';
commit;
