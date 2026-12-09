-- Disposable database after 017. All synthetic staff, visits and results roll back.
begin;
insert into auth.users(id) values ('71000000-0000-4000-8000-000000000001'),
  ('71000000-0000-4000-8000-000000000002');
insert into public.staff_profiles(id, username, full_name, role) values
  ('71000000-0000-4000-8000-000000000001','test_shared_lab_a','Test Lab A','lab'),
  ('71000000-0000-4000-8000-000000000002','test_shared_lab_b','Test Lab B','lab');
insert into public.doctors(id,full_name,category,specialization)
values ('72000000-0000-4000-8000-000000000001','Test doctor','consultant','Test');
insert into public.doctor_registry_private(doctor_id)
values ('72000000-0000-4000-8000-000000000001');
insert into public.patients(id,full_name,guardian_name,guardian_relation,gender,city,address,created_by)
values ('73000000-0000-4000-8000-000000000001','Synthetic','Test','father','other','Test','Test',
  '71000000-0000-4000-8000-000000000001');
insert into public.encounters(id,patient_id,receptionist_id,encounter_type,chief_complaint)
values ('74000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001',
  '71000000-0000-4000-8000-000000000001','inpatient','Test');
insert into public.lab_tests(id,code,name) values
  ('75000000-0000-4000-8000-000000000001','test_017','Synthetic laboratory test'),
  ('75000000-0000-4000-8000-000000000002','test_017_other','Second synthetic test');
insert into public.lab_test_parameters(id,lab_test_id,name)
values ('75100000-0000-4000-8000-000000000001','75000000-0000-4000-8000-000000000002','Test only');
-- Dimensionless synthetic limits solely for checking the flag calculation.
insert into public.lab_test_parameters(id,lab_test_id,name,unit,reference_high,clinical_verification_required)
values ('75100000-0000-4000-8000-000000000002','75000000-0000-4000-8000-000000000001','Fixture','test units',10,false);
insert into public.fee_schedules(id,fee_code,service_name,amount,effective_from)
values('75200000-0000-4000-8000-000000000001','test-lab-price','Synthetic test fee',75,current_date-1);
update public.lab_tests set fee_schedule_id='75200000-0000-4000-8000-000000000001' where code='test_017';
insert into public.lab_orders(id,encounter_id,lab_test_id,ordered_by,assigned_lab_staff_id)
values ('76000000-0000-4000-8000-000000000001','74000000-0000-4000-8000-000000000001',
  '75000000-0000-4000-8000-000000000001','72000000-0000-4000-8000-000000000001',
  '71000000-0000-4000-8000-000000000002');

set local role authenticated;
set local request.jwt.claim.sub = '71000000-0000-4000-8000-000000000001';
do $$
declare
  order_id uuid := '76000000-0000-4000-8000-000000000001';
begin
  update public.lab_orders set status='completed' where id=order_id;
  if found then raise exception 'Lab direct order writes are enabled'; end if;
  begin
    perform public.save_lab_order_results(order_id,
      '[{"lab_test_parameter_id":"75100000-0000-4000-8000-000000000001","result_value":"synthetic"}]');
    raise exception 'Result accepted a parameter from another test';
  exception when raise_exception then
    if sqlerrm <> 'The parameter does not belong to this test' then raise; end if;
  end;
  begin
    perform public.save_lab_order_results(order_id,'[{"lab_test_parameter_id":"75100000-0000-4000-8000-000000000002","result_value":"NaN"}]');
    raise exception 'Non-finite result accepted';
  exception when raise_exception then if sqlerrm not like 'Non-finite numeric%' then raise; end if; end;
  perform public.save_lab_order_results(order_id, '[{"lab_test_parameter_id":"75100000-0000-4000-8000-000000000002","result_value":"11"}]');
  perform public.log_lab_output(order_id,'print','test-print-event-001');
  perform public.log_lab_output(order_id,'print','test-print-event-001');
  perform public.log_lab_output(order_id,'share','test-share-event-001');
  if not exists (select from public.lab_results where lab_order_id=order_id
    and entered_by=auth.uid() and result_value='11' and flag='high' and reference_snapshot->>'reference_high'='10') then
    raise exception 'Shared queue result attribution failed';
  end if;
  update public.lab_results set observations='test' where lab_order_id=order_id;
  if found then raise exception 'Lab direct result writes are enabled'; end if;
  begin
    perform public.save_lab_order_results(order_id, '[{"result_value":"second submission"}]');
    raise exception 'Completed order accepted another submission';
  exception when raise_exception then
    if sqlerrm not like 'The order is no longer open%' then raise; end if;
  end;
end;
$$;

reset role;
update public.lab_test_parameters set reference_high=12 where id='75100000-0000-4000-8000-000000000002';
do $$
begin
  if not exists(select from public.lab_results where lab_order_id='76000000-0000-4000-8000-000000000001'
    and reference_snapshot->>'reference_high'='10') then raise exception 'Historical range changed'; end if;
  if not exists(select from public.invoice_items where lab_order_id='76000000-0000-4000-8000-000000000001' and line_total=75)
  then raise exception 'Lab order invoice missing'; end if;
  if (select count(distinct output_type) from public.print_logs where
    lab_order_id='76000000-0000-4000-8000-000000000001' and printed_by='71000000-0000-4000-8000-000000000001')<>2
    or (select count(*) from public.print_logs where lab_order_id='76000000-0000-4000-8000-000000000001')<>2
    then raise exception 'Output audit missing or duplicated'; end if;
end;
$$;
insert into public.critical_alerts(id,lab_order_id,lab_result_id,message)
select '77000000-0000-4000-8000-000000000001',lab_order_id,id,'Synthetic alert'
from public.lab_results where lab_order_id='76000000-0000-4000-8000-000000000001';
set local role authenticated;
set local request.jwt.claim.sub = '71000000-0000-4000-8000-000000000002';
do $$
declare
  alert uuid := '77000000-0000-4000-8000-000000000001';
begin
  if not public.acknowledge_critical_alert(alert) then raise exception 'Acknowledgement failed'; end if;
  if public.acknowledge_critical_alert(alert) then raise exception 'Duplicate acknowledgement'; end if;
  if not exists (select from public.critical_alerts where id=alert and acknowledged_by=auth.uid()
    and acknowledged_at is not null) then raise exception 'Alert attribution missing'; end if;
end;
$$;
reset role;
do $$
begin
  if not exists (select from public.audit_logs where table_name='doctor_registry_private'
    and record_id='72000000-0000-4000-8000-000000000001' and action='INSERT')
    or not exists (select from public.audit_logs where table_name='lab_results'
    and actor_id='71000000-0000-4000-8000-000000000001' and action='INSERT')
    or not exists (select from public.audit_logs where table_name='critical_alerts'
    and actor_id='71000000-0000-4000-8000-000000000002' and action='UPDATE')
    then raise exception 'Clinical or lab audit event missing'; end if;
end;
$$;
rollback;
