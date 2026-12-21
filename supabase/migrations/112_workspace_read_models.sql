-- Read models use the current staff member's grants and RLS. No view bypasses assignment.
begin;
set local lock_timeout='5s';
create view clinical.item_board with (security_invoker=true) as
 select i.*,o.status as order_status,o.order_type,o.ordered_by,o.encounter_id,p.full_name,p.mr_number,
        s.name as service_name, m.starts_at,m.ends_at,m.interval_minutes
 from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
 join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
 left join hospital.services s on s.id=i.service_id
 left join clinical.medication_schedules m on m.order_item_id=i.id;
create view clinical.medication_history with (security_invoker=true) as
 select a.*,b.encounter_id,b.medication_name,b.dose as prescribed_dose,b.route,b.full_name,b.mr_number
 from clinical.medication_administrations a join clinical.item_board b on b.id=a.order_item_id;

create view laboratory.specimen_board with (security_invoker=true) as
 select sp.*,o.encounter_id,p.full_name,p.mr_number,h.name as test_name,
        (sp.barcode||' / '||h.name||' / '||p.mr_number) as display_name,
        exists(select 1 from laboratory.lab_results r where r.specimen_id=sp.id) as has_result
 from laboratory.lab_specimens sp join clinical.clinical_order_items i on i.id=sp.order_item_id
 join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id
 join patient.patients p on p.id=e.patient_id join hospital.services h on h.id=i.service_id;
create view laboratory.result_board with (security_invoker=true) as
 select r.*,sp.encounter_id,sp.full_name,sp.mr_number,sp.test_name,sp.barcode,
        sp.display_name||' / v'||r.version_number::text as display_name
 from laboratory.lab_results r join laboratory.specimen_board sp on sp.id=r.specimen_id;
create view laboratory.component_board with (security_invoker=true) as
 select v.*,r.test_name,r.full_name,r.mr_number,r.version_number,r.entered_by,r.status as result_status
 from laboratory.lab_result_values v join laboratory.result_board r on r.id=v.result_id;
create view finance.receipt_board with (security_invoker=true) as
 select r.*,p.full_name,p.mr_number,coalesce(a.used,0) as allocated,r.amount-coalesce(a.used,0) as advance
 from finance.payments r join patient.patients p on p.id=r.patient_id
 left join lateral(select sum(amount) as used from finance.payment_allocations where payment_id=r.id) a on true;
create view finance.line_board with (security_invoker=true) as
 select i.*,inv.invoice_number,inv.status as invoice_status,inv.encounter_id,
        round(i.quantity*i.unit_price,2)-i.discount+i.tax as line_total
 from finance.invoice_items i join finance.invoices inv on inv.id=i.invoice_id;
create view common.document_board with (security_invoker=true) as
 select d.id,d.encounter_id,d.order_item_id,d.lab_result_id,d.document_type,d.uploaded_by,d.uploaded_at,d.released_at,
        d.file_path,p.mr_number,p.full_name
 from common.patient_documents d join patient.encounters e on e.id=d.encounter_id
 join patient.patients p on p.id=e.patient_id;
create view security.nurse_directory with (security_invoker=true) as
 select * from security.staff_directory where 'nurse'=any(roles);
create view security.head_nurse_directory with (security_invoker=true) as
 select * from security.staff_directory where 'head_nurse'=any(roles);
do $$ declare v regclass;begin
 foreach v in array array['clinical.item_board','clinical.medication_history','laboratory.specimen_board',
    'laboratory.result_board','laboratory.component_board','finance.receipt_board','finance.line_board',
    'common.document_board','security.nurse_directory','security.head_nurse_directory']::regclass[] loop
  execute format('revoke all on %s from public, anon, authenticated',v);
  execute format('grant select on %s to authenticated',v);
 end loop;
end$$;
notify pgrst,'reload schema';
commit;
