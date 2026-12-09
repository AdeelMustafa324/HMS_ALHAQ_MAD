begin;
insert into auth.users(id) values('10000000-0000-4000-8000-000000000001');
insert into public.staff_profiles(id,username,full_name,role) values
('10000000-0000-4000-8000-000000000001','test_cashier','Synthetic cashier','receptionist');
set local role authenticated;
set local request.jwt.claim.sub='10000000-0000-4000-8000-000000000001';
do $$
declare patient uuid; bill uuid; receipt uuid;
begin
  insert into public.patients(full_name,guardian_name,guardian_relation,gender,city,address,created_by)
  values('Synthetic billing','Test','father','other','Test','Test',auth.uid()) returning id into patient;
  insert into public.invoices(invoice_number,patient_id,created_by,subtotal,total)
  values('TEST-BILL',patient,auth.uid(),100,100) returning id into bill;
  receipt:=public.settle_invoice(bill,'test-cash-payment-01','payment',40,'cash');
  if public.settle_invoice(bill,'test-cash-payment-01','payment',40,'cash')<>receipt
    or not exists(select from public.cashier_invoices where id=bill and balance=60 and status='partially_paid')
  then raise exception 'Partial payment or replay failed'; end if;
  begin
    perform public.settle_invoice(bill,'test-over-payment-01','payment',61,'cash');
    raise exception 'Allowed overpayment';
  exception when raise_exception then if sqlerrm not like 'Amount exceeds%' then raise; end if; end;
  perform public.settle_invoice(bill,'test-card-payment-02','payment',60,'card');
  if not exists(select from public.invoices where id=bill and status='paid') then raise exception 'Settlement failed'; end if;
  perform public.settle_invoice(bill,'test-cash-refund-001','refund',10,'cash');
  if not exists(select from public.cashier_invoices where id=bill and balance=10 and collected=90)
    or (select count(*) from public.payments where invoice_id=bill)<>3 then raise exception 'Refund failed'; end if;
  begin
    perform public.settle_invoice(bill,'test-cash-refund-002','refund',31,'cash');
    raise exception 'Allowed excessive refund';
  exception when raise_exception then if sqlerrm not like 'Amount exceeds%' then raise; end if; end;
  begin
    update public.invoices set status='paid' where id=bill;
    raise exception 'Allowed manual settlement';
  exception when raise_exception then if sqlerrm not like 'Invoice totals%' then raise; end if; end;
  insert into public.invoices(invoice_number,patient_id,created_by,subtotal,total)
  values('TEST-MANUAL',patient,auth.uid(),50,50) returning id into bill;
  receipt:=public.add_manual_charge(bill,'test-medicine-charge','Manual medicine',15);
  if public.add_manual_charge(bill,'test-medicine-charge','Manual medicine',15)<>receipt
    or not exists(select from public.cashier_invoices where id=bill and balance=65)
    or (select sum(line_total) from public.invoice_items where invoice_id=bill)<>65
  then raise exception 'Manual item or replay failed'; end if;
end;
$$;
rollback;
