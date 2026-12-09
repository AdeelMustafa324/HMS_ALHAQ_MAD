begin;
do $$
begin
  if exists(select from public.invoices i join public.invoice_items t on t.invoice_id=i.id
    group by i.id having sum(t.line_total)<>i.subtotal)
  then raise exception 'Reconcile existing itemized invoices before migration 020'; end if;
end;
$$;
alter table public.lab_tests add column fee_schedule_id uuid references public.fee_schedules(id);
alter table public.procedure_checklists add column fee_schedule_id uuid references public.fee_schedules(id);
alter table public.invoice_items
  add column consultation_id uuid unique references public.consultant_encounter_decisions(id) on delete restrict,
  add column lab_order_id uuid unique references public.lab_orders(id) on delete restrict,
  add column procedure_case_id uuid unique references public.procedure_cases(id) on delete restrict,
  add column manual_request text unique,
  add constraint one_service_source check(num_nonnulls(admission_id,consultation_id,lab_order_id,procedure_case_id,manual_request)<=1),
  add constraint invoice_item_arithmetic check(line_total=round(quantity*unit_amount,2) and line_total<'Infinity'::numeric);

-- Source items and manual charges are written only by their trusted workflows.
revoke insert, update, delete on public.invoice_items from public,anon,authenticated;
create function public.protect_itemized_invoice() returns trigger
language plpgsql security definer set search_path='' as $$
declare items_total numeric;
begin
  select sum(line_total) into items_total from public.invoice_items where invoice_id=old.id;
  if items_total is not null then
    if tg_op='DELETE' then raise exception 'An itemized invoice must be retained'; end if;
    if new.subtotal<>items_total or (new.patient_id,new.encounter_id) is distinct from (old.patient_id,old.encounter_id)
    then raise exception 'An itemized invoice must match its charges and original patient'; end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
create trigger invoices_protect_items before delete or update of subtotal,patient_id,encounter_id on public.invoices
for each row execute function public.protect_itemized_invoice();
create function public.bill_completed_service() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  fee_id uuid; fee public.fee_schedules%rowtype; bill uuid;
  consult uuid; lab uuid; procedure_id uuid; prefix text;
begin
  if tg_table_name='consultant_encounter_decisions' then
    if tg_op='UPDATE' and exists(select from public.invoice_items where consultation_id=new.id) then
      if (new.fee_waived,new.fee_schedule_id,new.encounter_id) is distinct from
        (old.fee_waived,old.fee_schedule_id,old.encounter_id) then
        raise exception 'This consultation has been billed. Request a billing correction.';
      end if;
      return null;
    end if;
    if new.fee_waived then return null; end if;
    consult:=new.id; fee_id:=new.fee_schedule_id; prefix:='CONS';
  elsif tg_table_name='lab_orders' then
    if new.status<>'completed' then return null; end if;
    if exists(select from public.invoice_items where lab_order_id=new.id) then return null; end if;
    lab:=new.id; prefix:='LAB';
    select fee_schedule_id into fee_id from public.lab_tests where id=new.lab_test_id;
  else
    if new.status<>'completed' then return null; end if;
    if exists(select from public.invoice_items where procedure_case_id=new.id) then return null; end if;
    procedure_id:=new.id; prefix:='PROC';
    select fee_schedule_id into fee_id from public.procedure_checklists where id=new.checklist_id;
  end if;
  select * into fee from public.fee_schedules where id=fee_id and status='active'
    and (now() at time zone 'Asia/Karachi')::date between effective_from and coalesce(effective_until,'infinity'::date);
  -- Unconfigured services can still be delivered. Only an effective price may be charged.
  if not found then return null; end if;
  insert into public.invoices(invoice_number,patient_id,encounter_id,created_by,subtotal,total)
    select prefix||'-'||new.id,e.patient_id,e.id,auth.uid(),fee.amount,fee.amount
    from public.encounters e where e.id=new.encounter_id returning id into strict bill;
  insert into public.invoice_items(invoice_id,fee_schedule_id,description,unit_amount,line_total,
    consultation_id,lab_order_id,procedure_case_id)
  values(bill,fee.id,fee.service_name,fee.amount,fee.amount,consult,lab,procedure_id);
  return null;
end;
$$;
create trigger consultation_bill after insert or update of fee_waived,fee_schedule_id,encounter_id
on public.consultant_encounter_decisions for each row execute function public.bill_completed_service();
create trigger lab_service_bill after insert or update of status on public.lab_orders
for each row execute function public.bill_completed_service();
create trigger procedure_service_bill after insert or update of status on public.procedure_cases
for each row execute function public.bill_completed_service();

create function public.add_manual_charge(target_invoice uuid,request_id text,label text,charge numeric)
returns uuid language plpgsql security definer set search_path='' as $$
declare bill public.invoices%rowtype; item public.invoice_items%rowtype; line_sum numeric;
begin
  if coalesce(public.current_staff_role(),'') not in ('admin','receptionist') then raise exception 'Billing staff required'; end if;
  if request_id is null or length(request_id) not between 16 and 128 or label is null or length(trim(label)) not between 1 and 200
    or charge is null or charge<=0 or charge>9999999999.99 or charge<>round(charge,2) then raise exception 'Invalid manual charge'; end if;
  select * into strict bill from public.invoices where id=target_invoice for update;
  select * into item from public.invoice_items where manual_request=auth.uid()::text||request_id;
  if found then
    if item.invoice_id<>target_invoice or item.line_total<>charge or item.description<>trim(label) then raise exception 'Charge key already used'; end if;
    return item.id;
  end if;
  if bill.status<>'unpaid' or exists(select from public.payments where invoice_id=bill.id) then raise exception 'Add charges before receiving payment'; end if;
  select sum(line_total) into line_sum from public.invoice_items where invoice_id=bill.id;
  if line_sum is null and bill.subtotal>0 then
    insert into public.invoice_items(invoice_id,description,unit_amount,line_total) values(bill.id,'Original invoice charges',bill.subtotal,bill.subtotal);
  elsif line_sum is not null and line_sum<>bill.subtotal then raise exception 'Reconcile original invoice items first'; end if;
  insert into public.invoice_items(invoice_id,manual_request,description,unit_amount,line_total)
    values(bill.id,auth.uid()::text||request_id,trim(label),charge,charge) returning * into item;
  update public.invoices set subtotal=subtotal+charge,total=total+charge where id=bill.id;
  return item.id;
end;
$$;
revoke all on function public.add_manual_charge(uuid,text,text,numeric) from public,anon;
grant execute on function public.add_manual_charge(uuid,text,text,numeric) to authenticated;
notify pgrst,'reload schema';
commit;
