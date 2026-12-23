-- Read-only after revision 126. Run as the migration owner on a restored
-- copy. Zero exceptions are expected on a fresh baseline. Investigate legacy
-- issues alongside BILLING_UPGRADE_CHECK.sql. No names or IDs are returned.
begin transaction read only;
with changes as (
  select payment_id, invoice_id, sum(amount) as corrections,
    sum(case when kind in ('refund','reversal') then amount else 0 end) as reductions
  from finance.approvals where status='approved' and payment_id is not null
  group by payment_id,invoice_id
), net as (
  select a.payment_id,a.invoice_id,a.amount-coalesce(c.corrections,0) as applied,
    coalesce(c.reductions,0) as reductions
  from finance.payment_allocations a left join changes c using(payment_id,invoice_id)
), by_receipt as (
  select payment_id,sum(applied) as allocated,sum(reductions) as reductions from net group by payment_id
), by_invoice as (
  select invoice_id,sum(applied) as paid from net group by invoice_id
), lines as (
  select invoice_id,sum(round(quantity*unit_price,2)-discount+tax) as total
  from finance.invoice_items group by invoice_id
), checks(finding,exceptions) as (
  select 'invoice balance disagrees with source entries',count(*)
    from finance.invoices i left join by_invoice a on a.invoice_id=i.id
    left join lines l on l.invoice_id=i.id left join finance.invoice_dues v on v.id=i.id
    where v.id is null or v.total<>coalesce(l.total,0) or v.paid<>coalesce(a.paid,0)
      or v.due<>case when i.status in ('void','abandoned') then 0 else coalesce(l.total,0)-coalesce(a.paid,0) end
      or v.due<0 or v.paid<0 or (i.status<>'issued' and a.paid is not null)
  union all select 'receipt cash or advance disagrees with source entries',count(*)
    from finance.payments r left join by_receipt a on a.payment_id=r.id
    left join finance.receipt_board v on v.id=r.id
    where v.id is null or v.amount<>r.amount or v.allocated<>coalesce(a.allocated,0)
      or v.net_received<>r.amount-coalesce(a.reductions,0) or v.advance<>v.net_received-v.allocated
      or v.advance<0 or v.net_received<0
  union all select 'overcorrected or cross-patient allocation',count(*) from net a
    join finance.invoices i on i.id=a.invoice_id join patient.encounters e on e.id=i.encounter_id
    join finance.payments r on r.id=a.payment_id where a.applied<0 or e.patient_id<>r.patient_id
  union all select 'split assigned to the wrong visit or the original draft',count(*)
    from finance.approvals a join finance.invoices i on i.id=a.invoice_id
    join finance.invoices j on j.id=a.split_invoice_id where i.encounter_id<>j.encounter_id or i.id=j.id
  union all select 'claims inconsistent with invoice state',count(*)
    from finance.invoice_items l join finance.invoices i on i.id=l.invoice_id
    where l.active_claim is distinct from (i.status in ('draft','issued'))
  union all select 'more than one active visit fee',count(*) from (
    select i.encounter_id from finance.invoice_items l join finance.invoices i on i.id=l.invoice_id
    where l.active_claim and l.order_item_id is null and l.bed_allocation_id is null and l.service_id is not null
    group by i.encounter_id having count(*)>1
  ) d
  union all select 'tariff version disagrees with the bound price or service',count(*)
    from finance.invoice_items l left join finance.service_tariffs t on l.tariff_id=t.id
    where l.price_basis='billing' and (t.id is null or t.service_id is distinct from l.service_id
      or t.price<>l.unit_price or l.priced_at is null)
  union all select 'invoice references malformed or shadowing an older alias',count(*)
    from finance.invoices i where i.display_number !~ '^INV-[0-9]{6,19}$' or exists(
      select from finance.invoices j where lower(j.invoice_number)=lower(i.display_number) and i.id<>j.id)
  union all select 'receipt references malformed or shadowing an older alias',count(*)
    from finance.payments r where r.display_number !~ '^RCPT-[0-9]{6,19}$' or exists(
      select from finance.payments s where lower(s.receipt_number)=lower(r.display_number) and s.id<>r.id)
  union all select 'provisional days claimed before Karachi midnight',count(*)
    from finance.invoice_items l where l.bed_allocation_id is not null and l.active_claim
      and l.charge_date>=(now() at time zone 'Asia/Karachi')::date
  union all select 'procedures charged without a single completed unit',count(*)
    from finance.invoice_items l join clinical.clinical_order_items i on i.id=l.order_item_id
    join clinical.clinical_orders o on o.id=i.order_id where o.order_type='procedure' and l.active_claim
      and (i.status<>'completed' or i.performed_at is null or i.performed_by is distinct from o.ordered_by
        or l.quantity<>1 or i.service_id is distinct from l.service_id)
)
select finding,exceptions from checks order by finding;
commit;
