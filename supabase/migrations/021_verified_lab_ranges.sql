begin;
alter table public.lab_results add column reference_snapshot jsonb;
alter table public.lab_test_parameters add constraint lab_thresholds_are_finite check (
  (reference_low is null or (reference_low > '-Infinity'::numeric and reference_low < 'Infinity'::numeric))
  and (reference_high is null or (reference_high > '-Infinity'::numeric and reference_high < 'Infinity'::numeric))
  and (critical_low is null or (critical_low > '-Infinity'::numeric and critical_low < 'Infinity'::numeric))
  and (critical_high is null or (critical_high > '-Infinity'::numeric and critical_high < 'Infinity'::numeric))
  and (critical_low is null or reference_low is null or critical_low<=reference_low)
  and (critical_high is null or reference_high is null or critical_high>=reference_high)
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
  unit_label text;
  needs_review boolean;
  configured_count integer;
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

  select count(*) into configured_count from public.lab_test_parameters where lab_test_id=selected_test;
  if jsonb_array_length(result_data) <> greatest(1,configured_count) or exists (
    select from jsonb_array_elements(result_data) x group by x->>'lab_test_parameter_id' having count(*)>1
  ) then raise exception 'Enter exactly one result per configured parameter'; end if;
  for item in select value from jsonb_array_elements(result_data)
  loop
    parameter_id := nullif(item ->> 'lab_test_parameter_id', '')::uuid;
    result_value := nullif(trim(item ->> 'result_value'), '');
    observations_text := nullif(trim(item ->> 'observations'), '');
    if result_value is null then
      raise exception 'Each result must have a value';
    end if;

    unit_label := null;
    needs_review := true;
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
             ltp.critical_low, ltp.critical_high, ltp.unit, ltp.clinical_verification_required
        into parameter_name, reference_low, reference_high,
             critical_low, critical_high, unit_label, needs_review
      from public.lab_test_parameters as ltp
      where ltp.id = parameter_id
        and ltp.lab_test_id = selected_test;
      if parameter_name is null then
        raise exception 'The parameter does not belong to this test';
      end if;
    end if;

    if needs_review then
      reference_low:=null; reference_high:=null; critical_low:=null; critical_high:=null;
    end if;
    result_number := null;
    begin
      result_number := result_value::numeric;
    exception when invalid_text_representation then
      result_number := null;
    end;

    if result_number is not null and not (result_number > '-Infinity'::numeric and result_number < 'Infinity'::numeric)
      then raise exception 'Non-finite numeric results are invalid'; end if;
    if result_number is null and num_nonnulls(reference_low,reference_high,critical_low,critical_high)>0 then
      raise exception 'This parameter requires a numeric result';
    end if;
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
      result_value, flag, observations, entered_by, reference_snapshot
    ) values (
      target_order, parameter_id, parameter_name,
      result_value, result_flag, observations_text, (select auth.uid()),
      jsonb_build_object('unit',unit_label,'reference_low',reference_low,'reference_high',reference_high,
        'critical_low',critical_low,'critical_high',critical_high,'clinical_verification_required',needs_review)
    )
    on conflict on constraint lab_results_order_parameter_unique do update set
      lab_test_parameter_id = excluded.lab_test_parameter_id,
      result_value = excluded.result_value,
      flag = excluded.flag,
      observations = excluded.observations,
      reference_snapshot = excluded.reference_snapshot,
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

notify pgrst,'reload schema';
commit;
