-- Forward compatibility for a schema created before 100. Never replay the initial set.
-- The 100/108 business checks remain active. No history is removed or rewritten.
begin;
set local lock_timeout='5s';
do $$
begin
  if not exists (select from information_schema.columns where table_schema='finance' and table_name='payments' and column_name='receipt_number') then
    if exists(select from finance.payments) then
      raise exception 'Review existing receipts and backfill them before applying 110';
    end if;
    alter table finance.payments add column receipt_number text not null unique;
  end if;
  if not exists(select from pg_constraint where conrelid='clinical.clinical_orders'::regclass and conname='clinical_orders_hms_check' and convalidated)
    or not exists(select from pg_constraint where conrelid='clinical.medication_administrations'::regclass and conname='medication_administrations_hms_check' and convalidated)
    or not exists(select from pg_constraint where conrelid='clinical.medication_administrations'::regclass and conname='administration_details' and convalidated)
    or not exists(select from pg_constraint where conrelid='finance.invoices'::regclass and conname='invoices_hms_check' and convalidated)
    or not exists(select from pg_constraint where conrelid='finance.invoice_items'::regclass and conname='invoice_items_hms_check' and convalidated) then
    raise exception 'Expected validated HMS checks are missing';
  end if;
end$$;

-- Legacy state lists exclude draft/signed, given and void respectively.
alter table clinical.clinical_orders drop constraint if exists clinical_orders_status_check,
  alter column status drop default;
alter table clinical.medication_administrations drop constraint if exists medication_administrations_status_check,
  alter column status drop default;
alter table finance.invoices drop constraint if exists invoices_status_check;
-- Discount validation must use the rounded invoice amount, as invoice_items_hms_check does.
alter table finance.invoice_items drop constraint if exists invoice_items_check;
alter table hospital.beds alter column operational_status drop default;
-- The old rule required a service or medication even for an instruction-only nurse task.
alter table clinical.clinical_order_items drop constraint if exists clinical_order_items_check;
alter table clinical.clinical_order_items add constraint hms_item_content
  check (service_id is not null or nullif(trim(medication_name),'') is not null
         or nullif(trim(instructions),'') is not null);
notify pgrst, 'reload schema';
commit;
