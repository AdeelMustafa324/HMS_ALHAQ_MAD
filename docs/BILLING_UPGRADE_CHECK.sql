-- Run as the database owner on a restored copy of revision 123 before 124–126.
-- Read-only counts. Rows marked inventory are expected on a populated copy.
-- Investigate review rows with the relevant service before enabling writes.
begin transaction read only;
with open_fees as (
  select i.encounter_id from finance.invoices i join finance.invoice_items l on l.invoice_id=i.id
  where i.status in ('draft','issued') and l.service_id is not null
    and l.order_item_id is null and l.bed_allocation_id is null
  group by i.encounter_id having count(*)>1
), checks(category,finding,affected) as (
  select 'inventory','existing invoice references to retain', count(*) from finance.invoices
  union all select 'inventory','existing receipt references to retain', count(*) from finance.payments
  union all select 'inventory','historical service prices without a tariff version',count(*)
    from finance.invoice_items where service_id is not null
  union all select 'inventory','active procedures in active clinical departments',count(*)
    from hospital.services s join hospital.departments d on d.id=s.department_id
    where s.type='procedure' and s.status='active' and d.department_type='clinical' and d.status='active'
  union all select 'inventory','staff available for independent billing review',count(*)
    from security.profiles p join auth.users u on u.id=p.id
    where p.status='active' and 'billing'=any(p.roles)
      and coalesce(u.raw_app_meta_data->>'must_change_password','false')<>'true'
  union all select 'review','visits with multiple consultation or follow-up fees',count(*) from open_fees
  union all select 'review','visits with multiple drafts', count(*) from (
    select encounter_id from finance.invoices where status='draft' group by encounter_id having count(*)>1
  ) d
  union all select 'review','empty drafts',count(*) from finance.invoices i
    where i.status='draft' and not exists(select from finance.invoice_items where invoice_id=i.id)
  union all select 'review','issued invoices without lines',count(*) from finance.invoices i
    where i.status='issued' and not exists(select from finance.invoice_items where invoice_id=i.id)
  union all select 'review','active claim disagrees with invoice state',count(*)
    from finance.invoice_items l join finance.invoices i on i.id=l.invoice_id
    where l.active_claim is distinct from (i.status in ('draft','issued'))
  union all select 'review','receipts with allocations above cash received',count(*)
    from finance.receipt_board where advance<0
  union all select 'review','issued invoices with excess payments',count(*)
    from finance.invoice_dues where status='issued' and due<0
  union all select 'review','allocations on unissued or different patient invoices',count(*)
    from finance.payment_allocations a join finance.payments p on p.id=a.payment_id
    join finance.invoices i on i.id=a.invoice_id join patient.encounters e on e.id=i.encounter_id
    where i.status<>'issued' or e.patient_id<>p.patient_id
  union all select 'review','orders previously using a procedure service',count(*)
    from clinical.clinical_order_items i join hospital.services s on s.id=i.service_id
    where s.type='procedure'
  union all select 'review','orders missing patient identity',count(*)
    from clinical.clinical_orders o left join patient.encounters e on e.id=o.encounter_id
    left join patient.patients p on p.id=e.patient_id
    where nullif(btrim(p.full_name),'') is null or nullif(btrim(p.mr_number),'') is null
  union all select 'review','document records without a matching private object',count(*)
    from common.patient_documents d where not exists(
      select from storage.objects o where o.bucket_id='patient-documents' and o.name=d.file_path)
)
select category,finding,affected from checks order by category,finding;
commit;
