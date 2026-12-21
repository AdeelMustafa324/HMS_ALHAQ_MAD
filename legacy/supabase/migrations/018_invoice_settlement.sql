begin;

-- Existing paid/void balances must agree with the ledger before enforcement.
do $$
begin
  if exists (
    select from public.invoices i left join lateral (
      select coalesce(sum(amount),0) net from public.payments
      where invoice_id=i.id and status='completed'
    ) p on true
    where p.net > i.total or i.total <> i.subtotal-i.discount
      or (i.status='void' and p.net<>0)
      or (i.status<>'void' and i.status <> case when p.net=0 then 'unpaid'
        when p.net=i.total then 'paid' else 'partially_paid' end)
  ) then raise exception 'Reconcile existing invoice totals, statuses and payments before migration 018'; end if;
end;
$$;

alter table public.payments add column request_key text,
  add column event_type text not null default 'payment',
  drop constraint payments_amount_check,
  add constraint settlement_amount check (amount <> 'NaN'::numeric and
    ((event_type='payment' and amount>0) or (event_type='refund' and amount<0))),
  add constraint payments_request_unique unique(received_by,request_key);
revoke insert,update,delete on public.payments from public, anon, authenticated;

create function public.check_invoice_balance() returns trigger
language plpgsql security definer set search_path='' as $$
declare net numeric;
begin
  if tg_op='UPDATE' and (new.patient_id,new.encounter_id,new.invoice_number,new.total,new.discount,new.subtotal)
    is distinct from (old.patient_id,old.encounter_id,old.invoice_number,old.total,old.discount,old.subtotal)
    and exists(select from public.payments where invoice_id=old.id)
  then raise exception 'A settled invoice requires a separate billing correction'; end if;
  select coalesce(sum(amount),0) into net from public.payments where invoice_id=new.id and status='completed';
  if new.total='NaN'::numeric or new.total<>new.subtotal-new.discount or net>new.total
    or (new.status='void' and net<>0)
    or (new.status<>'void' and new.status <> case when net=0 then 'unpaid'
      when net=new.total then 'paid' else 'partially_paid' end)
  then raise exception 'Invoice totals and status must agree with recorded payments'; end if;
  return new;
end;
$$;
create trigger invoices_check_balance before insert or update on public.invoices
for each row execute function public.check_invoice_balance();

create function public.settle_invoice(target_invoice uuid, request_id text, event_kind text,
  entered_amount numeric, tender text) returns uuid
language plpgsql security definer set search_path='' as $$
declare
  bill public.invoices%rowtype;
  previous public.payments%rowtype;
  signed_amount numeric;
  net numeric;
  tender_net numeric;
  receipt uuid;
begin
  if coalesce(public.current_staff_role(),'') not in ('receptionist','admin') then
    raise exception 'Active billing staff required' using errcode='42501';
  end if;
  if request_id is null or length(request_id) not between 16 and 128
    or entered_amount is null or entered_amount<=0 or entered_amount>9999999999.99
    or entered_amount<>round(entered_amount,2) or event_kind is null or event_kind not in ('payment','refund')
    or tender is null or tender not in ('cash','card','bank_transfer') then raise exception 'Invalid settlement details'; end if;
  signed_amount := case when event_kind='refund' then -entered_amount else entered_amount end;
  select * into strict bill from public.invoices where id=target_invoice for update;
  select * into previous from public.payments where received_by=auth.uid() and request_key=request_id;
  if found then
    if previous.invoice_id<>target_invoice or previous.amount<>signed_amount or previous.payment_mode<>tender
    then raise exception 'This receipt key was used for different details'; end if;
    return previous.id;
  end if;
  if bill.status='void' then raise exception 'This invoice is void'; end if;
  select coalesce(sum(amount),0),coalesce(sum(amount) filter(where payment_mode=tender),0)
    into net,tender_net from public.payments where invoice_id=target_invoice and status='completed';
  if net+signed_amount>bill.total or tender_net+signed_amount<0 then
    raise exception 'Amount exceeds the outstanding balance or refundable amount for this method';
  end if;
  insert into public.payments(invoice_id,received_by,amount,payment_mode,event_type,request_key)
    values(target_invoice,auth.uid(),signed_amount,tender,event_kind,request_id) returning id into receipt;
  net := net+signed_amount;
  update public.invoices set status=case when net=0 then 'unpaid' when net=total then 'paid'
    else 'partially_paid' end where id=target_invoice;
  return receipt;
end;
$$;
revoke all on function public.settle_invoice(uuid,text,text,numeric,text) from public,anon;
grant execute on function public.settle_invoice(uuid,text,text,numeric,text) to authenticated;
create view public.cashier_invoices with (security_invoker=true) as
select i.id,i.invoice_number,i.total,i.status,i.issued_at,p.full_name,p.medical_record_number,
  coalesce(sum(t.amount),0) collected,i.total-coalesce(sum(t.amount),0) balance
from public.invoices i join public.patients p on p.id=i.patient_id
left join public.payments t on t.invoice_id=i.id and t.status='completed'
group by i.id,p.id;
grant select on public.cashier_invoices to authenticated;
notify pgrst,'reload schema';
commit;
