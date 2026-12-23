-- 07. Preserve posted lines, original payment entries and printed references.
-- All commands, read models and grants change together in this transaction.
begin;
set local lock_timeout='5s';
select security.command_lock();

-- U03. Keep the existing number column as the original printed alias. An
-- existing numeric alias also reserves its sequence space during upgrade.
create sequence finance.invoice_reference_seq;
create sequence finance.receipt_reference_seq;
select setval('finance.invoice_reference_seq',coalesce(max(substring(invoice_number from 5)::bigint),0)+1,false)
  from finance.invoices where invoice_number ~* '^INV-[0-9]{1,17}$';
select setval('finance.receipt_reference_seq',coalesce(max(substring(receipt_number from 6)::bigint),0)+1,false)
  from finance.payments where receipt_number ~* '^RCPT-[0-9]{1,17}$';
create function finance.number_label(prefix text, n bigint) returns text
language sql immutable strict set search_path='' as $$
  select prefix||'-'||lpad(n::text,greatest(6,length(n::text)),'0');
$$;
alter table finance.invoices add column display_number text not null unique
  default finance.number_label('INV',nextval('finance.invoice_reference_seq'));
alter table finance.payments add column display_number text not null unique
  default finance.number_label('RCPT',nextval('finance.receipt_reference_seq'));
alter sequence finance.invoice_reference_seq owned by finance.invoices.display_number;
alter sequence finance.receipt_reference_seq owned by finance.payments.display_number;
revoke all on sequence finance.invoice_reference_seq,finance.receipt_reference_seq from public,anon,authenticated;
grant usage,select on sequence finance.invoice_reference_seq,finance.receipt_reference_seq to service_role;
create function finance.assign_number() returns trigger language plpgsql set search_path='' as $$
begin
  if tg_table_name='payments' then new.receipt_number:=new.display_number;
  else new.invoice_number:=new.display_number; end if;
  return new;
end $$;
create trigger new_invoice_number before insert on finance.invoices for each row execute function finance.assign_number();
create trigger new_receipt_number before insert on finance.payments for each row execute function finance.assign_number();

-- F22. The first line added to a draft binds the then-current tariff.
-- Versions are append-only. The next effective_from ends a version.
create table finance.service_tariffs(
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references hospital.services(id) on delete restrict,
  version_number bigint not null check(version_number>0),
  price numeric(14,2) not null check(price>=0 and price<'Infinity'::numeric),
  effective_from timestamptz not null default clock_timestamp(),
  changed_by uuid references security.profiles(id) on delete restrict,
  unique(service_id,version_number)
);
create index tariff_actor on finance.service_tariffs(changed_by);
insert into finance.service_tariffs(service_id,version_number,price)
  select id,1,price from hospital.services;
create function finance.record_tariff() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' or old.price is distinct from new.price then
    insert into finance.service_tariffs(service_id,version_number,price,changed_by)
      select new.id,coalesce(max(version_number),0)+1,new.price,auth.uid()
        from finance.service_tariffs where service_id=new.id;
  end if;
  return new;
end $$;
create trigger tariff_change after insert or update of price on hospital.services
  for each row execute function finance.record_tariff();
create function finance.lock_history() returns trigger language plpgsql set search_path='' as $$
begin
  raise exception 'Posted billing history cannot be changed.';
end $$;
create trigger tariff_history before update or delete on finance.service_tariffs for each row execute function finance.lock_history();

-- F21, F24. Existing lines retain their exact values and unknown historical
-- tariff times stay unknown. There is no rewrite of an issued receipt or amount.
alter table finance.invoices
  add column draft_revision bigint not null default 1 check(draft_revision>0),
  add column abandoned_at timestamptz,
  add column abandoned_by uuid references security.profiles(id) on delete restrict,
  add column abandon_reason text,
  drop constraint invoices_hms_check,
  drop constraint invoice_issue_provenance,
  add constraint invoices_hms_check check(status in ('draft','issued','void','abandoned')),
  add constraint invoice_issue_provenance check(
     (status in ('issued','void') and issued_at is not null and issued_by is not null)
     or (status in ('draft','abandoned') and issued_at is null and issued_by is null)),
  add constraint invoice_abandonment check(
     (status='abandoned' and abandoned_at is not null and abandoned_by is not null and
        nullif(btrim(abandon_reason),'') is not null)
     or (status<>'abandoned' and abandoned_at is null and abandoned_by is null and abandon_reason is null));
create index invoice_abandon_actor on finance.invoices(abandoned_by);
create index visit_open_drafts on finance.invoices(encounter_id,created_at,id) where status='draft';
alter table finance.invoice_items
  add column tariff_id uuid references finance.service_tariffs(id) on delete restrict,
  add column priced_at timestamptz,
  add column price_basis text not null default 'historical' check(price_basis in ('historical','billing','bed'));
create index invoice_tariff on finance.invoice_items(tariff_id);
create index prior_source_prices on finance.invoice_items(claim_key) where not active_claim;
create trigger finished_invoice before update or delete on finance.invoices
  for each row when(old.status in ('void','abandoned')) execute function finance.lock_history();

-- Only a previously posted charge can carry a price over to a replacement.
-- Removing a draft line or abandoning a draft releases its estimate.
create function finance.source_rate(source_key text, service uuid)
returns table(price numeric, tariff_id uuid, priced_at timestamptz, basis text, version_number bigint)
language sql stable security invoker set search_path='' as $$
  select r.price,r.tariff_id,r.priced_at,r.basis,r.version_number from (
    (select l.unit_price as price,l.tariff_id,l.priced_at,l.price_basis as basis,t.version_number,0 as preference
      from finance.invoice_items l join finance.invoices i on i.id=l.invoice_id
      left join finance.service_tariffs t on t.id=l.tariff_id
      where l.claim_key=source_key and l.service_id=service and i.status='void'
      order by i.issued_at desc,i.id,l.id limit 1)
    union all
    (select t.price,t.id,null::timestamptz,'billing',t.version_number,1
      from finance.service_tariffs t where t.service_id=service order by t.version_number desc limit 1)
  ) r order by r.preference limit 1;
$$;

create or replace function finance.guard_charge() returns trigger language plpgsql security definer set search_path='' as $$
declare inv finance.invoices; e patient.encounters; related uuid; rate record;
begin
  select * into inv from finance.invoices where id=new.invoice_id for update;
  if inv.id is null then raise exception 'Invoice does not exist.';end if;
  if tg_op='UPDATE' then
    if (new.priced_at,new.price_basis,new.tariff_id,new.claim_key) is distinct from
       (old.priced_at,old.price_basis,old.tariff_id,old.claim_key) then
      raise exception 'A charge cannot switch its source or tariff.';
    end if;
    new.active_claim:=inv.status in ('draft','issued');
    return new;
  end if;
  if inv.status<>'draft' then raise exception 'Charges can only be added to a draft invoice.';end if;
  select * into e from patient.encounters where id=inv.encounter_id for update;
  new.active_claim:=true;
  if new.order_item_id is not null then
    if new.bed_allocation_id is not null then raise exception 'source_exclusivity: choose one source.';end if;
    select o.encounter_id into related from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
      where i.id=new.order_item_id and i.status='completed' and i.performed_at is not null
        and o.order_type<>'medication' and i.service_id=new.service_id;
    if related is distinct from inv.encounter_id then raise exception 'Charge must be a completed service from this encounter.';end if;
    new.claim_key:='order:'||new.order_item_id;
  elsif new.bed_allocation_id is not null then
    if new.service_id is not null or new.charge_date>=(now() at time zone 'Asia/Karachi')::date
      or not exists(select from finance.charge_rows_internal() x where x.bed_allocation_id=new.bed_allocation_id
        and x.charge_date=new.charge_date and x.encounter_id=e.id and x.unit_price=new.unit_price) then
      raise exception 'Bed charge must match the final occupied bed day.';end if;
    new.claim_key:='bed:'||e.patient_id::text||':'||new.charge_date::text;
    new.price_basis:='bed'; new.priced_at:=clock_timestamp(); new.tariff_id:=null;
    return new;
  elsif new.service_id is not null then
    if not exists(select from hospital.services where id=new.service_id and type='consultation') then
      raise exception 'A service charge without an order must be a consultation.';end if;
    if exists(select from finance.invoice_items l join finance.invoices v on v.id=l.invoice_id
        where v.encounter_id=e.id and v.status in ('draft','issued') and l.order_item_id is null
          and l.bed_allocation_id is null and l.service_id is not null) then
      raise exception 'This visit already has a consultation or follow-up fee. Only one visit fee is allowed.';
    end if;
    new.claim_key:='consultation:'||inv.encounter_id::text||':'||new.service_id::text;
  else raise exception 'A charge requires an order, bed day or consultation source.';end if;
  select * into rate from finance.source_rate(new.claim_key,new.service_id);
  if not found or rate.price is distinct from new.unit_price then
    raise exception 'The tariff changed. Refresh and check the price before adding this charge.'; end if;
  new.tariff_id:=rate.tariff_id;
  new.price_basis:=rate.basis;
  new.priced_at:=case when rate.basis='historical' then null else coalesce(rate.priced_at,clock_timestamp()) end;
  return new;
end $$;
-- A second safeguard against a concurrent consultation and follow-up. Legacy
-- lines are checked above and at issue without rewriting past bills.
create unique index one_visit_fee on finance.invoice_items((split_part(claim_key,':',2)))
  where active_claim and claim_key like 'consultation:%' and price_basis='billing';

create or replace function finance.release_claims() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.status in ('void','abandoned') and old.status is distinct from new.status then
    update finance.invoice_items set active_claim=false where invoice_id=new.id and active_claim;
  end if;
  return new;
end $$;
-- Restrict this change to the invoice item trigger. All other record locks stay intact.
create function finance.lock_line() returns trigger language plpgsql security definer set search_path='' as $$
declare state text;
begin
  select status into state from finance.invoices where id=old.invoice_id for update;
  if state='draft' then return coalesce(new,old);end if;
  if tg_op='UPDATE' and state in ('void','abandoned') and old.active_claim and not new.active_claim and
    (to_jsonb(new)-'active_claim')=(to_jsonb(old)-'active_claim') then return new;end if;
  raise exception 'Issued invoice items are locked.';
end $$;
drop trigger hms_immutable on finance.invoice_items;
create trigger hms_immutable before update or delete on finance.invoice_items for each row execute function finance.lock_line();

create function finance.revise_draft() returns trigger language plpgsql security definer set search_path='' as $$
begin
  update finance.invoices set draft_revision=draft_revision+1
    where id=coalesce(new.invoice_id,old.invoice_id) and status='draft';
  return coalesce(new,old);
end $$;
create trigger draft_line_changed after insert or update or delete on finance.invoice_items
  for each row execute function finance.revise_draft();

-- F23 and F24. The original receipt and gross allocation remain in place.
-- An approved request is the compensating posting. Never post it a second time.
create table finance.approvals(
  id uuid primary key default gen_random_uuid(),
  kind text not null check(kind in ('split','credit','reversal','refund')),
  invoice_id uuid not null references finance.invoices(id) on delete restrict,
  payment_id uuid,
  amount numeric(14,2),
  original_applied numeric(14,2),
  split_invoice_id uuid unique references finance.invoices(id) on delete restrict,
  reason text not null check(nullif(btrim(reason),'') is not null),
  requested_by uuid not null references security.profiles(id) on delete restrict,
  requested_at timestamptz not null default clock_timestamp(),
  status text not null default 'pending' check(status in ('pending','approved','rejected')),
  decided_by uuid references security.profiles(id) on delete restrict,
  decided_at timestamptz,
  decision_note text,
  foreign key(payment_id,invoice_id) references finance.payment_allocations(payment_id,invoice_id) on delete restrict,
  check((kind='split' and payment_id is null and amount is null and original_applied is null)
    or (kind<>'split' and payment_id is not null and amount is not null and original_applied is not null
      and amount>0 and amount<=original_applied and original_applied<'Infinity'::numeric)),
  check((kind='split' and status='approved')=(split_invoice_id is not null)),
  check((status='pending' and decided_by is null and decided_at is null and decision_note is null)
     or (status<>'pending' and decided_by is not null and decided_by<>requested_by
       and decided_at is not null and nullif(btrim(decision_note),'') is not null))
);
create index approval_receipt on finance.approvals(payment_id,invoice_id);
create index approval_invoice on finance.approvals(invoice_id);
create index approval_requester on finance.approvals(requested_by);
create index approval_reviewer on finance.approvals(decided_by);
create unique index one_pending_split on finance.approvals(invoice_id) where status='pending' and kind='split';
create unique index one_pending_correction on finance.approvals(payment_id,invoice_id) where status='pending' and kind<>'split';
create function finance.guard_approval() returns trigger language plpgsql set search_path='' as $$
begin
  if tg_op='DELETE' or old.status<>'pending' or new.status='pending' or
      (to_jsonb(old)-array['status','decided_by','decided_at','decision_note','split_invoice_id'])
       is distinct from (to_jsonb(new)-array['status','decided_by','decided_at','decision_note','split_invoice_id']) then
    raise exception 'An approval can be decided only once. Its request cannot be edited.';
  end if;
  return new;
end $$;
create trigger approval_history before update or delete on finance.approvals for each row execute function finance.guard_approval();

do $$declare t regclass;
begin
  foreach t in array array['finance.service_tariffs','finance.approvals']::regclass[] loop
    execute format('alter table %s enable row level security',t);
    execute format('revoke all on %s from public,anon,authenticated',t);
    execute format('grant select on %s to authenticated',t);
    execute format('grant all on %s to service_role',t);
    execute format('create policy staff_ready on %s as restrictive for all to authenticated
        using(security.is_ready()) with check(security.is_ready())',t);
    execute format('create trigger hms_audit after insert or update or delete on %s for each row execute function security.audit_change()',t);
  end loop;
end $$;
create policy approval_read on finance.approvals for select to authenticated using(security.has_role(array['billing']));
create policy tariff_read on finance.service_tariffs for select to authenticated using(security.has_role(array['admin','billing','receptionist']));

-- Reception sees net amounts on receipts without access to requests or private reasons.
create function finance.adjustment_totals()
returns table(payment_id uuid,invoice_id uuid,credited numeric,refunded numeric,reversed numeric)
language sql stable security definer set search_path='' as $$
  select a.payment_id,a.invoice_id,coalesce(sum(a.amount) filter(where a.kind='credit'),0),
    coalesce(sum(a.amount) filter(where a.kind='refund'),0),coalesce(sum(a.amount) filter(where a.kind='reversal'),0)
  from finance.approvals a where (
    -- An owner reconciling a restored copy and the service role see the same
    -- net balances as staff. SET ROLE authenticated still requires a ready user.
    (current_setting('role')='none' and session_user=current_user)
    or current_setting('role')='service_role'
    or security.has_role(array['billing','receptionist']))
    and a.status='approved' and a.payment_id is not null group by a.payment_id,a.invoice_id;
$$;
-- Only the booked service name is needed for one-visit fee review.
create function finance.booked_service(visit uuid) returns text
language sql stable security definer set search_path='' as $$
  select s.name from patient.encounters e join patient.appointments a on a.id=e.appointment_id
    join hospital.services s on s.id=a.service_id
    where e.id=visit and security.has_role(array['billing','receptionist']);
$$;
create view finance.allocation_board with(security_invoker=true) as
  select md5(a.payment_id::text||':'||a.invoice_id::text)::uuid as id,a.payment_id,a.invoice_id,
    i.encounter_id,r.patient_id,p.full_name,p.mr_number,i.display_number as invoice_number,
    r.display_number as receipt_number,r.paid_at,a.amount as gross_applied,
    coalesce(t.credited,0) as credited,coalesce(t.refunded,0) as refunded,coalesce(t.reversed,0) as reversed,
    a.amount-coalesce(t.credited,0)-coalesce(t.refunded,0)-coalesce(t.reversed,0) as amount
  from finance.payment_allocations a join finance.payments r on r.id=a.payment_id
    join finance.invoices i on i.id=a.invoice_id join patient.patients p on p.id=r.patient_id
    left join finance.adjustment_totals() t on t.payment_id=a.payment_id and t.invoice_id=a.invoice_id;

-- Explicit projections avoid differences in physical column order across installations.
drop view finance.outstanding_dues,finance.invoice_dues,finance.receipt_board,finance.line_board;
create view finance.invoice_dues with(security_invoker=true) as
  select inv.id,inv.encounter_id,inv.display_number as invoice_number,inv.status,inv.issued_at,inv.issued_by,
    inv.created_by,inv.created_at,inv.draft_revision,inv.abandoned_at,inv.abandoned_by,inv.abandon_reason,
    e.patient_id,p.full_name,p.phone,p.mr_number,coalesce(lines.total,0) as total,coalesce(alloc.paid,0) as paid,
    case when inv.status in ('void','abandoned') then 0 else coalesce(lines.total,0)-coalesce(alloc.paid,0) end as due,
    alloc.entries>0 as has_allocations,patient.visit_label(e.type,e.token_number,e.started_at) as visit_label,
    coalesce(finance.booked_service(e.id),'No booked service') as booking,
    (select string_agg(f.description||case when h.id=inv.id then '' else ' · '||h.display_number end,' / ' order by h.created_at,h.id)
       from finance.invoice_items f join finance.invoices h on h.id=f.invoice_id
       where h.encounter_id=e.id and f.order_item_id is null and f.bed_allocation_id is null
         and f.active_claim and h.status in ('draft','issued')) as existing_fee
  from finance.invoices inv join patient.encounters e on e.id=inv.encounter_id join patient.patients p on p.id=e.patient_id
    left join lateral(select sum(round(quantity*unit_price,2)-discount+tax) as total from finance.invoice_items where invoice_id=inv.id) lines on true
    left join lateral(select sum(amount) as paid,count(*) entries from finance.allocation_board where invoice_id=inv.id) alloc on true;
create view finance.outstanding_dues with(security_invoker=true) as
  select * from finance.invoice_dues where status='issued' and due>0;
create view finance.receipt_board with(security_invoker=true) as
  select r.id,r.patient_id,r.amount,r.method,r.reference,r.received_by,r.paid_at,r.display_number as receipt_number,
    p.full_name,p.mr_number,a.allocated,r.amount-a.refunded-a.reversed-a.allocated as advance,
    a.credited,a.refunded,a.reversed,r.amount-a.refunded-a.reversed as net_received
  from finance.payments r join patient.patients p on p.id=r.patient_id
    cross join lateral(select coalesce(sum(amount),0) allocated,coalesce(sum(credited),0) credited,
      coalesce(sum(refunded),0) refunded,coalesce(sum(reversed),0) reversed
      from finance.allocation_board where payment_id=r.id) a;
create view finance.line_board with(security_invoker=true) as
  select i.id,i.invoice_id,i.service_id,i.order_item_id,i.bed_allocation_id,i.description,i.quantity,
    i.unit_price,i.discount,i.tax,i.charge_date,i.price_basis,i.priced_at,t.version_number as tariff_version,
    inv.display_number as invoice_number,inv.status as invoice_status,inv.encounter_id,p.full_name,p.mr_number,
    round(i.quantity*i.unit_price,2)-i.discount+i.tax as line_total
  from finance.invoice_items i join finance.invoices inv on inv.id=i.invoice_id
    join patient.encounters e on e.id=inv.encounter_id join patient.patients p on p.id=e.patient_id
    left join finance.service_tariffs t on t.id=i.tariff_id;
create view finance.approval_board with(security_invoker=true) as
  select a.*,p.full_name,p.mr_number,i.display_number as invoice_number,r.display_number as receipt_number,
    next.display_number as split_number,req.full_name as requester_name,rev.full_name as approver_name,
    i.encounter_id,patient.visit_label(e.type,e.token_number,e.started_at) as visit_label
  from finance.approvals a join finance.invoices i on i.id=a.invoice_id
    join patient.encounters e on e.id=i.encounter_id join patient.patients p on p.id=e.patient_id
    left join finance.payments r on r.id=a.payment_id left join finance.invoices next on next.id=a.split_invoice_id
    left join security.staff_directory req on req.id=a.requested_by
    left join security.staff_directory rev on rev.id=a.decided_by;

-- A single MVCC snapshot contains all lines, even when there are more than 50.
create view finance.invoice_review with(security_invoker=true) as
  select i.*,coalesce(detail.lines,'[]'::jsonb) as lines
  from finance.invoice_dues i cross join lateral(
    select jsonb_agg(jsonb_build_object('id',l.id,'description',l.description,'quantity',l.quantity,
      'unit_price',l.unit_price,'discount',l.discount,'tax',l.tax,'line_total',l.line_total,
      'charge_date',l.charge_date,'tariff_version',l.tariff_version,'price_basis',l.price_basis,
      'priced_at',l.priced_at) order by l.charge_date,l.description,l.id) as lines
    from finance.line_board l where l.invoice_id=i.id) detail;
create view finance.receipt_review with(security_invoker=true) as
  select r.*,coalesce(detail.allocations,'[]'::jsonb) as allocations
  from finance.receipt_board r cross join lateral(
    select jsonb_agg(jsonb_build_object('invoice_number',a.invoice_number,'amount',a.amount,
      'gross_applied',a.gross_applied,'credited',a.credited,'refunded',a.refunded,'reversed',a.reversed)
      order by a.invoice_number) as allocations from finance.allocation_board a where a.payment_id=r.id) detail;


-- F26. Use the same winning allocation for the estimate and final source.
-- A release at exactly midnight does not create another occupied day.
create view finance.occupied_days with(security_invoker=true) as
  select distinct on (e.patient_id,days.day::date)
    md5('bed:'||e.patient_id::text||':'||days.day::date::text)::uuid as id,
    e.patient_id,e.id as encounter_id,days.day::date as charge_date,a.id as bed_allocation_id,
    a.daily_rate as unit_price,patient.visit_label(e.type,e.token_number,e.started_at) as admission_label,
    days.day::date=(now() at time zone 'Asia/Karachi')::date as provisional
  from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id
    cross join lateral generate_series((a.occupied_at at time zone 'Asia/Karachi')::date::timestamp,
      ((least(coalesce(a.end_at,now()),coalesce(e.ended_at,now()),now()) - interval '1 microsecond')
       at time zone 'Asia/Karachi')::date::timestamp, interval '1 day') days(day)
  where a.occupied_at is not null and a.status<>'cancelled'
  order by e.patient_id,days.day::date,a.daily_rate desc,a.occupied_at,a.id;
create view patient.checkout_bed with(security_invoker=true) as
  -- A readmission can share a day with a higher-rate stay. Show the daily
  -- estimate at each occupied checkout but bill only the winning admission.
  select e.id,d.charge_date,d.unit_price,patient.visit_label(e.type,e.token_number,e.started_at) as admission_label
    from finance.occupied_days d join patient.encounters e on e.patient_id=d.patient_id
    where d.provisional and (security.can_clinical(e.id) or security.has_role(array['receptionist','billing']))
      and exists(select from patient.bed_allocations a where a.encounter_id=e.id
        and a.occupied_at is not null and a.occupied_at < now() and a.status<>'cancelled'
        and least(coalesce(a.end_at,now()),coalesce(e.ended_at,now()),now())
          > (d.charge_date::timestamp at time zone 'Asia/Karachi'));
create view finance.bed_reconciliation with(security_invoker=true) as
  select d.*,p.full_name,p.mr_number,i.display_number as invoice_number,
    case when d.provisional then 'Provisional estimate' when i.status='draft' then 'Awaiting issue'
      else 'Ready to bill' end as charge_state,
    (d.charge_date+1) as reconcile_on,'Billing'::text as responsible
  from finance.occupied_days d join patient.patients p on p.id=d.patient_id
    left join finance.invoice_items x on x.claim_key='bed:'||d.patient_id::text||':'||d.charge_date::text and x.active_claim
    left join finance.invoices i on i.id=x.invoice_id
  where security.has_role(array['billing','receptionist']) and (i.id is null or i.status='draft');

create or replace function finance.charge_rows_internal() returns table(id uuid,encounter_id uuid,full_name text,
  description text,quantity numeric,unit_price numeric,charge_date date,service_id uuid,order_item_id uuid,bed_allocation_id uuid)
language sql stable security definer set search_path='' as $$
  select i.id,o.encounter_id,p.full_name,h.name,coalesce(i.quantity,1),rate.price,
    (i.performed_at at time zone 'Asia/Karachi')::date,h.id,i.id,null::uuid
  from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
    join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
    join hospital.services h on h.id=i.service_id
    cross join lateral finance.source_rate('order:'||i.id,h.id) rate
  where o.order_type<>'medication' and i.status='completed' and i.performed_at is not null
    and not exists(select from finance.invoice_items x where x.order_item_id=i.id and x.active_claim)
  union all
  select d.id,d.encounter_id,p.full_name,'Bed day (Karachi)',1::numeric,d.unit_price,d.charge_date,
    null::uuid,null::uuid,d.bed_allocation_id
  from finance.occupied_days d join patient.patients p on p.id=d.patient_id
  where not d.provisional and not exists(select from finance.invoice_items x
    where x.claim_key='bed:'||d.patient_id::text||':'||d.charge_date::text and x.active_claim);
$$;
create or replace view finance.unbilled_charges with(security_invoker=true) as
  select c.id,c.encounter_id,c.full_name,c.description,c.quantity,c.unit_price::numeric(14,2) as unit_price,
    c.charge_date,c.service_id,c.order_item_id,c.bed_allocation_id,p.mr_number,
    patient.visit_label(e.type,e.token_number,e.started_at) as admission_label,
    rate.version_number as tariff_version,
    case when c.bed_allocation_id is not null then 'Final bed day'
         when rate.priced_at is not null or rate.basis='historical' then 'Original billed rate'
         else 'Estimate until added' end as pricing
  from finance.billing_charge_rows() c join patient.encounters e on e.id=c.encounter_id
    join patient.patients p on p.id=e.patient_id
    left join lateral finance.source_rate('order:'||c.order_item_id,c.service_id) rate on c.service_id is not null;
create view finance.fee_choices with(security_invoker=true) as
  select s.id,e.id as encounter_id,s.name,s.code,s.type,s.department_id,s.status,rate.price,
    rate.version_number as tariff_version,
    case when rate.priced_at is not null or rate.basis='historical' then 'Original billed rate'
         else 'Estimate until added' end as pricing
  from patient.encounters e join hospital.services s on s.department_id=e.department_id
    cross join lateral finance.source_rate('consultation:'||e.id::text||':'||s.id::text,s.id) rate
  where security.has_role(array['billing']) and e.status in ('completed','discharged') and s.type='consultation' and s.status='active';

-- Validate allocations using net amounts, including credits which are again
-- available for allocation. A receipt or invoice can never go below zero.
create or replace function finance.guard_allocation() returns trigger language plpgsql security definer set search_path='' as $$
declare inv finance.invoices; pay finance.payments; available numeric; due_now numeric; delta numeric;
begin
  select * into pay from finance.payments where id=new.payment_id for update;
  select * into inv from finance.invoices where id=new.invoice_id for update;
  if pay.id is null or inv.status is distinct from 'issued' or not exists(
    select from patient.encounters where id=inv.encounter_id and patient_id=pay.patient_id) then
    raise exception 'Allocation requires an issued invoice and receipt for the same patient.';
  end if;
  if tg_op='UPDATE' and (old.payment_id,old.invoice_id) is distinct from (new.payment_id,new.invoice_id) then
    raise exception 'Original allocation links are immutable.';end if;
  delta:=new.amount-case when tg_op='UPDATE' then old.amount else 0 end;
  if delta<=0 or delta>='Infinity'::numeric then raise exception 'Use an approved correction for an applied payment.';end if;
  select advance into available from finance.receipt_board where id=pay.id;
  select due into due_now from finance.invoice_dues where id=inv.id;
  if available is null or delta>available then raise exception 'Allocation exceeds receipt.';end if;
  if due_now is null or delta>due_now then raise exception 'Allocation exceeds invoice balance.';end if;
  return new;
end $$;
create trigger allocation_history before delete on finance.payment_allocations
  for each row execute function finance.lock_history();
create function finance.money_value(body jsonb) returns numeric language plpgsql set search_path='' as $$
declare n numeric;
begin
  if coalesce(body->>'amount','') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then
    raise exception 'Enter a positive amount with at most two decimal places.';end if;
  n:=(body->>'amount')::numeric;
  if n<=0 then raise exception 'Enter a positive amount.';end if;
  return n;
end $$;
create function finance.apply_payment(receipt uuid,bill uuid,amount_to_apply numeric)
returns void language plpgsql set search_path='' as $$
begin
  insert into finance.payment_allocations(payment_id,invoice_id,amount) values(receipt,bill,amount_to_apply)
    on conflict(payment_id,invoice_id) do update set amount=finance.payment_allocations.amount+excluded.amount;
end $$;
create function finance.receive_payment(operation text, body jsonb) returns uuid language plpgsql set search_path='' as $$
declare receipt uuid; patient_key uuid; remaining numeric:=finance.money_value(body);
  v record; part numeric;
begin
  if operation='allocate_payment' then
    receipt:=(body->>'id')::uuid;
    perform finance.apply_payment(receipt,(body->>'invoice_id')::uuid,remaining);
  else
    patient_key:=(body->>'patient_id')::uuid;
    perform 1 from patient.patients where id=patient_key for update;
    if not found then raise exception 'Patient does not exist. Refresh and select an existing record.';end if;
    if body->>'reference' is not null then
      if jsonb_typeof(body->'reference')<>'string' then raise exception 'Invalid reference.'; end if;
      perform security.validate_input('reference',body->>'reference');
    end if;
    insert into finance.payments(patient_id,amount,method,reference,received_by,paid_at)
      values(patient_key,remaining,'cash',body->>'reference',auth.uid(),now()) returning id into receipt;
    for v in select id,due from finance.outstanding_dues where patient_id=patient_key order by issued_at,id loop
      part:=least(remaining,v.due);
      if part>0 then perform finance.apply_payment(receipt,v.id,part); remaining:=remaining-part;end if;
      exit when remaining<=0;
    end loop;
  end if;
  return receipt;
end $$;

create function finance.request_change(operation text,body jsonb) returns uuid language plpgsql set search_path='' as $$
declare v finance.invoices; rid uuid:=(body->>'id')::uuid; receipt uuid; n numeric; remaining numeric;
  target uuid; kind_value text; why text:=security.required_text(body,'reason');
begin
  if operation='request_split' then
    kind_value:='split';
    select * into v from finance.invoices where id=rid and status='draft' for update;
    if not found then raise exception 'Select a current draft to request a separate invoice.';end if;
    if exists(select from finance.approvals where invoice_id=v.id and status='pending' and kind='split') then
      raise exception 'A separate invoice has already been requested for this draft.';end if;
  else
    kind_value:=security.required_text(body,'kind');
    if kind_value not in ('reversal','credit','refund') then raise exception 'Choose reversal, credit or refund.';end if;
    n:=finance.money_value(body);
    receipt:=(body->>'payment_id')::uuid;
    select * into v from finance.invoices where id=(body->>'invoice_id')::uuid and status='issued' for update;
    if not found then raise exception 'Select an applied payment on an issued invoice.';end if;
    perform 1 from finance.payment_allocations where payment_id=receipt and invoice_id=v.id for update;
    select amount into remaining from finance.allocation_board
      where payment_id=receipt and invoice_id=v.id and id=rid;
    if remaining is null or n>remaining then raise exception 'Correction exceeds the remaining applied amount.';end if;
    if exists(select from finance.approvals where invoice_id=v.id and payment_id=receipt and status='pending') then
      raise exception 'A correction is already pending for this allocation.';end if;
  end if;
  insert into finance.approvals(kind,invoice_id,payment_id,amount,original_applied,reason,requested_by)
    values(kind_value,v.id,receipt,n,remaining,why,auth.uid()) returning id into target;
  return target;
end $$;

create function finance.decide_change(operation text,body jsonb) returns uuid language plpgsql set search_path='' as $$
declare req finance.approvals; split_id uuid; visit uuid; remaining numeric;
  decision text:=case when operation='approve_billing' then 'approved' else 'rejected' end;
  why text:=security.required_text(body,'reason');
begin
  select * into req from finance.approvals where id=(body->>'id')::uuid for update;
  if not found or req.status<>'pending' then raise exception 'This request is no longer pending.';end if;
  if req.requested_by=auth.uid() then raise exception 'A different billing staff member must review this request.';end if;
  if decision='approved' and req.kind='split' then
    select encounter_id into visit from finance.invoices where id=req.invoice_id and status='draft' for update;
    if not found then raise exception 'The original draft is no longer open. Reject this request.';end if;
    insert into finance.invoices(encounter_id,status,created_by) values(visit,'draft',req.requested_by) returning id into split_id;
  elsif decision='approved' then
    perform 1 from finance.payments where id=req.payment_id for update;
    perform 1 from finance.invoices where id=req.invoice_id and status='issued' for update;
    if not found then raise exception 'Only an issued invoice can be corrected.';end if;
    perform 1 from finance.payment_allocations where payment_id=req.payment_id and invoice_id=req.invoice_id for update;
    select amount into remaining from finance.allocation_board where payment_id=req.payment_id and invoice_id=req.invoice_id;
    if remaining is distinct from req.original_applied or req.amount>remaining then
      raise exception 'The applied amount changed. Reject this request and review the allocation again.';end if;
  end if;
  update finance.approvals set status=decision,decided_by=auth.uid(),decided_at=clock_timestamp(),
    decision_note=why,split_invoice_id=split_id where id=req.id;
  return coalesce(split_id,req.id);
end $$;

create function finance.add_source(operation text,body jsonb) returns uuid language plpgsql set search_path='' as $$
declare v finance.invoices; charge record; target uuid; line_id uuid:=(body->>'id')::uuid;
  cost numeric; tariff bigint;
begin
  select * into v from finance.invoices where id=case when operation='add_charge'
    then (body->>'invoice_id')::uuid else line_id end and status='draft' for update;
  if not found then raise exception 'Choose a draft invoice.';end if;
  if operation='add_charge' then
    select * into charge from finance.unbilled_charges where id=line_id and encounter_id=v.encounter_id;
    if not found then raise exception 'This charge is already billed or belongs to another encounter.';end if;
    cost:=charge.unit_price; tariff:=charge.tariff_version;
  else
    perform 1 from patient.encounters where id=v.encounter_id and status in ('completed','discharged') for update;
    if not found then raise exception 'The consultation must be completed before billing.';end if;
    select * into charge from finance.fee_choices where encounter_id=v.encounter_id and id=(body->>'service_id')::uuid;
    if not found then raise exception 'Choose an active consultation from the visit department.'; end if;
    cost:=charge.price; tariff:=charge.tariff_version;
  end if;
  if (body ? 'expected_price' and (body->>'expected_price')::numeric is distinct from cost)
    or (body ? 'tariff_version' and (body->>'tariff_version')::bigint is distinct from tariff) then
    raise exception 'The tariff changed. Refresh and check the price before adding this charge.';
  end if;
  if operation='add_charge' then
    insert into finance.invoice_items(invoice_id,service_id,order_item_id,bed_allocation_id,charge_date,
      description,quantity,unit_price,discount,tax)
      values(v.id,charge.service_id,charge.order_item_id,charge.bed_allocation_id,charge.charge_date,
        charge.description,charge.quantity,cost,0,0) returning id into target;
  else
    insert into finance.invoice_items(invoice_id,service_id,charge_date,description,quantity,unit_price,discount,tax)
      values(v.id,charge.id,(now() at time zone 'Asia/Karachi')::date,charge.name,1,cost,0,0) returning id into target;
  end if;
  return target;
end $$;
create function finance.issue_reviewed(body jsonb) returns uuid language plpgsql set search_path='' as $$
declare v finance.invoices; patient_key uuid; remaining numeric; available record; part numeric;
begin
  select * into v from finance.invoices where id=(body->>'id')::uuid for update;
  if not found or v.status<>'draft' then raise exception 'Select a current draft invoice.';end if;
  select patient_id into patient_key from patient.encounters where id=v.encounter_id for update;
  perform 1 from patient.patients where id=patient_key for update;
  if v.draft_revision is distinct from (body->>'draft_revision')::bigint then
    raise exception 'The draft changed. Review the updated invoice before issuing.';end if;
  if (select count(*) from finance.invoice_items l join finance.invoices i on i.id=l.invoice_id
      where i.encounter_id=v.encounter_id and i.status in ('draft','issued') and
        l.order_item_id is null and l.bed_allocation_id is null and l.service_id is not null)>1 then
    raise exception 'Only one consultation or follow-up fee is allowed per visit.';end if;
  select sum(round(quantity*unit_price,2)-discount+tax) into remaining from finance.invoice_items where invoice_id=v.id;
  if remaining is null then raise exception 'Add charges to the draft before issuing it.';end if;
  if remaining is distinct from (body->>'reviewed_total')::numeric then
    raise exception 'The draft changed. Review the updated invoice before issuing.';end if;
  update finance.invoices set status='issued',issued_at=now(),issued_by=auth.uid() where id=v.id;
  for available in select id,advance from finance.receipt_board where patient_id=patient_key and advance>0 order by paid_at,id loop
    part:=least(remaining,available.advance);
    if part>0 then perform finance.apply_payment(available.id,v.id,part);remaining:=remaining-part;end if;
    exit when remaining<=0;
  end loop;
  return v.id;
end $$;

create or replace function finance.hms_command(p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare key text; fp text; prior jsonb; saved jsonb; target uuid; visit uuid; resumed boolean:=false; why text;
begin
  if p_action is null or p_action not in ('create_invoice','issue_invoice','void_invoice','abandon_draft',
      'request_split','request_correction','approve_billing','reject_billing','record_payment','allocate_payment',
      'add_consultation_charge','add_charge') then
    return security.execute_command('finance',p_action,p_payload);
  end if;
  perform security.command_lock();
  if p_action in ('record_payment','allocate_payment') then perform security.require_role(array['billing','receptionist']);
  else perform security.require_role(array['billing']);end if;
  if jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Expected a form.'; end if;
  key:=security.required_text(p_payload,'request_id');
  fp:=md5('finance'||p_action||p_payload::text);
  select changes into prior from security.audit_logs where user_id=auth.uid() and action='command' and record_key=key;
  if found then
    if prior->>'fingerprint' is distinct from fp then raise exception 'This retry differs from the saved request.';end if;
    return prior->'result';
  end if;
  if p_action in ('void_invoice','abandon_draft','request_split','request_correction','approve_billing','reject_billing') then
    if jsonb_typeof(p_payload->'reason') is distinct from 'string' then raise exception 'Enter a reason.';end if;
    why:=security.required_text(p_payload,'reason');
    perform security.validate_input('reason',why);
  end if;
  if p_action='create_invoice' then
    visit:=(p_payload->>'encounter_id')::uuid;
    perform 1 from patient.encounters where id=visit and status<>'cancelled' for update;
    if not found then raise exception 'This visit does not exist or was cancelled.';end if;
    select id into target from finance.invoices where encounter_id=visit and status='draft' order by created_at,id limit 1 for update;
    resumed:=found;
    if not resumed then
      insert into finance.invoices(encounter_id,status,created_by) values(visit,'draft',auth.uid()) returning id into target;
    end if;
  elsif p_action='abandon_draft' then
    update finance.invoices set status='abandoned',abandoned_at=now(),abandoned_by=auth.uid(),abandon_reason=why
      where id=(p_payload->>'id')::uuid and status='draft' returning id into target;
    if target is null then raise exception 'Only an open draft can be abandoned.';end if;
  elsif p_action='void_invoice' then
    select id into target from finance.invoices where id=(p_payload->>'id')::uuid and status='issued' for update;
    if target is null then raise exception 'Only issued invoices can be voided.';end if;
    if exists(select from finance.payment_allocations where invoice_id=target) then
      raise exception 'This invoice has payments. Request a correction from Applied Payments.';end if;
    update finance.invoices set status='void' where id=target;
  elsif p_action='issue_invoice' then target:=finance.issue_reviewed(p_payload);
  elsif p_action in ('add_charge','add_consultation_charge') then target:=finance.add_source(p_action,p_payload);
  elsif p_action in ('record_payment','allocate_payment') then target:=finance.receive_payment(p_action,p_payload);
  elsif p_action in ('request_split','request_correction') then target:=finance.request_change(p_action,p_payload);
  else target:=finance.decide_change(p_action,p_payload);end if;
  saved:=jsonb_build_object('id',target);
  if p_action='create_invoice' then saved:=saved||jsonb_build_object('resumed',resumed);end if;
  insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
    values(auth.uid(),'command','finance',key,jsonb_strip_nulls(jsonb_build_object(
      'fingerprint',fp,'action',p_action,'result',saved,'reason',why)),now());
  return saved;
end $$;
revoke all on function finance.assign_number(),finance.record_tariff(),finance.lock_history(),
  finance.lock_line(),finance.revise_draft(),finance.guard_approval(),finance.money_value(jsonb),
  finance.apply_payment(uuid,uuid,numeric),finance.receive_payment(text,jsonb),
  finance.request_change(text,jsonb),finance.decide_change(text,jsonb),finance.add_source(text,jsonb),
  finance.issue_reviewed(jsonb),finance.number_label(text,bigint)
  from public,anon,authenticated;
revoke all on function finance.hms_command(text,jsonb),finance.adjustment_totals(),finance.booked_service(uuid),
  finance.source_rate(text,uuid) from public,anon;
grant execute on function finance.hms_command(text,jsonb),finance.adjustment_totals(),finance.booked_service(uuid),
  finance.source_rate(text,uuid) to authenticated,service_role;
grant execute on function finance.number_label(text,bigint) to service_role;
do $$declare t regclass;
begin
  foreach t in array array['finance.allocation_board','finance.invoice_dues','finance.outstanding_dues',
    'finance.receipt_board','finance.line_board','finance.approval_board','finance.invoice_review',
    'finance.receipt_review','finance.occupied_days','patient.checkout_bed','finance.bed_reconciliation',
    'finance.unbilled_charges','finance.fee_choices']::regclass[] loop
    execute format('revoke all on %s from public,anon,authenticated',t);
    execute format('grant select on %s to authenticated,service_role',t);
  end loop;
end $$;
notify pgrst,'reload schema';
commit;
