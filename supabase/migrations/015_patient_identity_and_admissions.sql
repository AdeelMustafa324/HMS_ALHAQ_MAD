-- Run the guide diagnostics on the test project before applying this file.
-- Any duplicate, unrecognized identifier/phone, or mismatched admission
-- aborts the transaction so existing records can be reviewed by their owner.
begin;

alter table public.patients
  alter column national_id drop not null,
  alter column phone drop not null;

-- Only convert recognized CNIC spellings. Other values fail the CHECK below.
update public.patients
set national_id = case when btrim(national_id) = '' then null
                       else replace(btrim(national_id), '-', '') end
where btrim(national_id) ~ '^([0-9]{13}|[0-9]{5}-[0-9]{7}-[0-9]|)$'
  and national_id is distinct from nullif(replace(btrim(national_id), '-', ''), '');

update public.doctor_registry_private
set cnic = nullif(replace(btrim(cnic), '-', ''), '')
where btrim(cnic) ~ '^([0-9]{13}|[0-9]{5}-[0-9]{7}-[0-9]|)$'
  and cnic is distinct from nullif(replace(btrim(cnic), '-', ''), '');

with contacts as (
  select id, regexp_replace(phone, '[[:space:]()-]', '', 'g') as digits
  from public.patients
), normalized as (
  select id, case
    when digits ~ '^(0|[+]92|92)3[0-9]{9}$' then '+92' || right(digits, 10)
    else nullif(digits, '')
  end as phone
  from contacts
)
update public.patients p set phone = n.phone
from normalized n where p.id = n.id and p.phone is distinct from n.phone
  and (n.phone ~ '^[+]923[0-9]{9}$' or btrim(p.phone) = '');

alter table public.patients
  add constraint patient_national_id_format check (national_id ~ '^[0-9]{13}$'),
  add column national_id_missing boolean generated always as (national_id is null) stored,
  add constraint patient_phone_format check (phone ~ '^[+]923[0-9]{9}$');
alter table public.doctor_registry_private
  add constraint doctor_cnic_format check (cnic ~ '^[0-9]{13}$');

alter table public.encounters add constraint encounters_id_patient_unique unique (id, patient_id);
alter table public.admissions
  drop constraint admissions_encounter_id_fkey,
  add constraint admissions_encounter_id_fkey foreign key (encounter_id, patient_id)
    references public.encounters(id, patient_id) on delete restrict;

create policy "receptionists read own print history"
  on public.print_logs for select to authenticated
  using (public.current_staff_role() = 'receptionist' and printed_by = (select auth.uid()));

-- Preserve historical rows and their visit links. Keep the existing FK names
-- for PostgREST callers. Empty visits retain their existing deletion policy.
do $$
declare
  child text;
begin
  foreach child in array array[
    'triage_vitals', 'consultation_notes', 'prescriptions', 'lab_orders',
    'consultant_encounter_decisions', 'consultant_documents', 'nursing_vitals',
    'nursing_notes', 'nursing_fluid_entries', 'medication_administrations',
    'clinical_order_requests', 'invoices', 'generated_documents', 'print_logs'
  ] loop
    execute format('alter table public.%I drop constraint %I,
      add constraint %I foreign key (encounter_id) references public.encounters(id) on delete restrict',
      child, child || '_encounter_id_fkey', child || '_encounter_id_fkey');
  end loop;
end;
$$;

notify pgrst, 'reload schema';
commit;
