-- Lab staff share the full order queue; patients/results remain unavailable to reception.
create or replace function public.is_lab_assigned_encounter(target_encounter uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_staff_role() = 'lab'
    and exists (
      select 1
      from public.lab_orders as lo
      where lo.encounter_id = target_encounter
        and lo.status <> 'cancelled'
    )
$$;

create or replace function public.is_lab_assigned_patient(target_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_staff_role() = 'lab'
    and exists (
      select 1
      from public.lab_orders as lo
      join public.encounters as e on e.id = lo.encounter_id
      where e.patient_id = target_patient
        and lo.status <> 'cancelled'
    )
$$;

revoke all on function public.is_lab_assigned_encounter(uuid) from public;
revoke all on function public.is_lab_assigned_patient(uuid) from public;
grant execute on function public.is_lab_assigned_encounter(uuid) to authenticated;
grant execute on function public.is_lab_assigned_patient(uuid) to authenticated;

drop policy if exists "authorized roles read lab orders" on public.lab_orders;
create policy "authorized roles read lab orders"
  on public.lab_orders for select to authenticated
  using (
    public.is_admin()
    or public.current_staff_role() = 'lab'
    or (public.current_staff_role() = 'consultant'
      and public.is_assigned_consultant(encounter_id))
    or public.current_staff_role() = 'receptionist'
  );

drop policy if exists "lab staff update assigned lab orders" on public.lab_orders;
create policy "lab staff update assigned lab orders"
  on public.lab_orders for update to authenticated
  using (
    public.is_admin() or public.current_staff_role() = 'lab'
  )
  with check (
    public.is_admin() or public.current_staff_role() = 'lab'
  );

drop policy if exists "authorized roles read lab results" on public.lab_results;
create policy "authorized roles read lab results"
  on public.lab_results for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1
      from public.lab_orders as lo
      where lo.id = lab_order_id
        and (
          public.current_staff_role() = 'lab'
          or (public.current_staff_role() = 'consultant'
            and public.is_assigned_consultant(lo.encounter_id))
        )
    )
  );

drop policy if exists "lab staff manage lab results" on public.lab_results;
create policy "lab staff manage lab results"
  on public.lab_results for all to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and public.is_lab_assigned_encounter(
        (select lo.encounter_id
         from public.lab_orders as lo
         where lo.id = lab_order_id)
      ))
  )
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and entered_by = (select auth.uid())
      and public.is_lab_assigned_encounter(
        (select lo.encounter_id
         from public.lab_orders as lo
         where lo.id = lab_order_id)
      ))
  );

drop policy if exists "authorized roles read critical alerts" on public.critical_alerts;
create policy "authorized roles read critical alerts"
  on public.critical_alerts for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1
      from public.lab_orders as lo
      where lo.id = lab_order_id
        and (
          public.current_staff_role() = 'lab'
          or (public.current_staff_role() = 'consultant'
            and public.is_assigned_consultant(lo.encounter_id))
        )
    )
  );

drop policy if exists "lab staff create critical alerts" on public.critical_alerts;
create policy "lab staff create critical alerts"
  on public.critical_alerts for insert to authenticated
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and public.is_lab_assigned_encounter(
        (select lo.encounter_id
         from public.lab_orders as lo
         where lo.id = lab_order_id)
      ))
  );

drop policy if exists "authorized roles acknowledge critical alerts" on public.critical_alerts;
create policy "authorized roles acknowledge critical alerts"
  on public.critical_alerts for update to authenticated
  using (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and public.is_lab_assigned_encounter(
        (select lo.encounter_id
         from public.lab_orders as lo
         where lo.id = lab_order_id)
      ))
    or (public.current_staff_role() = 'consultant'
      and exists (
        select 1 from public.lab_orders as lo
        where lo.id = lab_order_id
          and public.is_assigned_consultant(lo.encounter_id)
      ))
  )
  with check (
    public.is_admin()
    or (public.current_staff_role() = 'lab'
      and public.is_lab_assigned_encounter(
        (select lo.encounter_id
         from public.lab_orders as lo
         where lo.id = lab_order_id)
      ))
    or (public.current_staff_role() = 'consultant'
      and acknowledged_by = (select auth.uid())
      and exists (
        select 1 from public.lab_orders as lo
        where lo.id = lab_order_id
          and public.is_assigned_consultant(lo.encounter_id)
      ))
  );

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
    and lo.status <> 'cancelled';
  if selected_test is null then
    raise exception 'The laboratory order does not exist or is cancelled';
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
    on conflict (lab_order_id, parameter_name) do update set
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

revoke all on function public.save_lab_order_results(uuid, jsonb) from public;
grant execute on function public.save_lab_order_results(uuid, jsonb) to authenticated;
