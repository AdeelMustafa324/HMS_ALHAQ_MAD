-- REFERENCE BASELINE: review against your existing NEW database. Never apply to the old project.

-- CREATE IF NOT EXISTS does not repair an incompatible existing table. Compare docs/schema_contract.json first.

begin;

create schema if not exists security;

create schema if not exists hospital;

create schema if not exists patient;

create schema if not exists clinical;

create schema if not exists laboratory;

create schema if not exists finance;

create schema if not exists common;

create table if not exists hospital.departments (
  id uuid not null default gen_random_uuid() primary key,
  name text not null unique,
  code text not null unique,
  status text not null
);

create table if not exists security.profiles (
  id uuid not null primary key,
  full_name text not null,
  phone text,
  roles text[] not null,
  department_id uuid,
  employee_code text unique,
  designation text,
  status text not null
);

create table if not exists security.doctors (
  id uuid not null primary key,
  specialization text not null,
  qualification text,
  registration_number text not null unique,
  availability_status text not null
);

create table if not exists security.audit_logs (
  id uuid not null default gen_random_uuid() primary key,
  user_id uuid,
  action text not null,
  table_name text not null,
  record_key text not null,
  changes jsonb not null,
  created_at timestamptz not null
);

create table if not exists hospital.services (
  id uuid not null default gen_random_uuid() primary key,
  department_id uuid not null,
  name text not null,
  code text not null unique,
  type text not null,
  price numeric(14,2) not null,
  test_config jsonb,
  status text not null
);

create table if not exists hospital.wards (
  id uuid not null default gen_random_uuid() primary key,
  department_id uuid not null,
  name text not null,
  head_nurse_id uuid,
  status text not null
);

create table if not exists hospital.rooms (
  id uuid not null default gen_random_uuid() primary key,
  ward_id uuid not null,
  room_number text not null,
  category text not null,
  daily_rate numeric(14,2) not null,
  status text not null
);

create table if not exists hospital.beds (
  id uuid not null default gen_random_uuid() primary key,
  room_id uuid not null,
  bed_number text not null,
  operational_status text not null
);

create table if not exists patient.patients (
  id uuid not null default gen_random_uuid() primary key,
  mr_number text not null unique,
  full_name text not null,
  gender text,
  date_of_birth date,
  cnic text,
  phone text,
  address text,
  blood_group text,
  emergency_contact_name text,
  emergency_contact_phone text,
  registered_by uuid not null,
  created_at timestamptz not null default now(),
  allergy_status text not null
);

create table if not exists patient.patient_allergies (
  id uuid not null default gen_random_uuid() primary key,
  patient_id uuid not null,
  allergen text not null,
  reaction text,
  severity text,
  status text not null,
  recorded_by uuid not null
);

create table if not exists patient.appointments (
  id uuid not null default gen_random_uuid() primary key,
  patient_id uuid not null,
  doctor_id uuid not null,
  service_id uuid not null,
  scheduled_at timestamptz not null,
  end_at timestamptz not null,
  status text not null,
  reason text,
  booked_by uuid not null,
  created_at timestamptz not null default now()
);

create table if not exists patient.encounters (
  id uuid not null default gen_random_uuid() primary key,
  patient_id uuid not null,
  appointment_id uuid unique,
  parent_encounter_id uuid,
  department_id uuid not null,
  doctor_id uuid,
  nurse_id uuid,
  type text not null,
  token_number integer,
  priority text,
  status text not null,
  started_at timestamptz not null,
  ended_at timestamptz,
  approved_by uuid,
  approved_at timestamptz,
  disposition text,
  registered_by uuid not null,
  created_at timestamptz not null default now(),
  queue_date date,
  queue_status text,
  queued_at timestamptz,
  called_at timestamptz,
  consultation_started_at timestamptz,
  consultation_ended_at timestamptz
);

create table if not exists patient.bed_allocations (
  id uuid not null default gen_random_uuid() primary key,
  encounter_id uuid not null,
  bed_id uuid not null,
  start_at timestamptz not null,
  end_at timestamptz,
  status text not null,
  allocated_by uuid not null,
  daily_rate numeric(14,2) not null
);

create table if not exists clinical.clinical_notes (
  id uuid not null default gen_random_uuid() primary key,
  encounter_id uuid not null,
  author_id uuid not null,
  note_type text not null,
  content text not null,
  diagnosis_data jsonb,
  recipient_id uuid,
  accepted_at timestamptz,
  signed_at timestamptz,
  previous_note_id uuid,
  created_at timestamptz not null default now()
);

create table if not exists clinical.vital_signs (
  id uuid not null default gen_random_uuid() primary key,
  encounter_id uuid not null,
  recorded_by uuid not null,
  recorded_at timestamptz not null,
  bp_systolic integer,
  bp_diastolic integer,
  temperature numeric,
  pulse integer,
  spo2 numeric,
  respiratory_rate integer,
  pain_score integer,
  consciousness text,
  triage_priority text
);

create table if not exists clinical.clinical_orders (
  id uuid not null default gen_random_uuid() primary key,
  encounter_id uuid not null,
  ordered_by uuid not null,
  reviewer_id uuid,
  order_type text not null,
  priority text not null,
  status text not null,
  signed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists clinical.clinical_order_items (
  id uuid not null default gen_random_uuid() primary key,
  order_id uuid not null,
  service_id uuid,
  assigned_to uuid,
  instructions text,
  dose text,
  route text,
  frequency text,
  duration text,
  quantity numeric,
  scheduled_at timestamptz,
  performed_at timestamptz,
  performed_by uuid,
  status text not null,
  medication_name text
);

create table if not exists clinical.medication_administrations (
  id uuid not null default gen_random_uuid() primary key,
  order_item_id uuid not null,
  nurse_id uuid not null,
  scheduled_at timestamptz not null,
  administered_at timestamptz,
  dose text,
  status text not null,
  reason text
);

create table if not exists laboratory.lab_specimens (
  id uuid not null default gen_random_uuid() primary key,
  order_item_id uuid not null,
  barcode text not null unique,
  specimen_type text not null,
  collected_by uuid not null,
  collected_at timestamptz not null,
  received_by uuid,
  received_at timestamptz,
  status text not null,
  rejection_reason text
);

create table if not exists laboratory.lab_results (
  id uuid not null default gen_random_uuid() primary key,
  order_item_id uuid not null,
  specimen_id uuid not null,
  version_number integer not null,
  previous_result_id uuid,
  entered_by uuid not null,
  verified_by uuid,
  verified_at timestamptz,
  released_at timestamptz,
  status text not null,
  amendment_reason text
);

create table if not exists laboratory.lab_result_values (
  id uuid not null default gen_random_uuid() primary key,
  result_id uuid not null,
  component_code text not null,
  component_name text not null,
  value text not null,
  unit text,
  reference_range text,
  flag text
);

create table if not exists finance.invoices (
  id uuid not null default gen_random_uuid() primary key,
  encounter_id uuid not null,
  invoice_number text not null unique,
  status text not null,
  issued_at timestamptz,
  issued_by uuid,
  created_by uuid not null,
  created_at timestamptz not null default now()
);

create table if not exists finance.invoice_items (
  id uuid not null default gen_random_uuid() primary key,
  invoice_id uuid not null,
  service_id uuid,
  order_item_id uuid,
  bed_allocation_id uuid,
  charge_date date not null,
  description text not null,
  quantity numeric not null,
  unit_price numeric(14,2) not null,
  discount numeric(14,2) not null,
  tax numeric(14,2) not null
);

create table if not exists finance.payments (
  id uuid not null default gen_random_uuid() primary key,
  patient_id uuid not null,
  amount numeric(14,2) not null,
  method text not null,
  reference text,
  received_by uuid not null,
  paid_at timestamptz not null,
  receipt_number text not null unique
);

create table if not exists finance.payment_allocations (
  payment_id uuid not null,
  invoice_id uuid not null,
  amount numeric(14,2) not null,
  primary key(payment_id,invoice_id)
);

create table if not exists common.notifications (
  id uuid not null default gen_random_uuid() primary key,
  user_id uuid not null,
  encounter_id uuid,
  lab_result_id uuid,
  type text not null,
  message text not null,
  read_at timestamptz,
  acknowledged_at timestamptz,
  created_at timestamptz not null
);

create table if not exists common.diagnostic_reviews (
  id uuid not null default gen_random_uuid() primary key,
  lab_result_id uuid not null,
  reviewed_by uuid not null,
  action text not null,
  reviewed_at timestamptz not null,
  followup_owner_id uuid
);

create table if not exists common.patient_documents (
  id uuid not null default gen_random_uuid() primary key,
  encounter_id uuid not null,
  order_item_id uuid,
  lab_result_id uuid,
  document_type text not null,
  file_path text not null,
  uploaded_by uuid not null,
  released_at timestamptz,
  uploaded_at timestamptz not null default now()
);

alter table security.profiles add column if not exists username text;

do $$ begin if exists(select 1 from security.profiles where username is null) then raise exception 'Backfill profiles.username before applying this baseline'; end if; end $$;

alter table security.profiles alter column username set not null;

create unique index if not exists profiles_username_unique on security.profiles(lower(username));

create table if not exists common.staff_messages(
 id uuid primary key default gen_random_uuid(), sender_id uuid not null constraint staff_messages_sender_id_fkey references security.profiles(id) on delete restrict,
 recipient_id uuid not null constraint staff_messages_recipient_id_fkey references security.profiles(id) on delete restrict, message text not null check(length(trim(message)) between 1 and 4000),
 created_at timestamptz not null default now(), read_at timestamptz);

create unique index if not exists patient_cnic_unique on patient.patients(cnic) where cnic is not null;

create unique index if not exists ward_name_unique on hospital.wards(department_id,name);

create unique index if not exists room_number_unique on hospital.rooms(ward_id,room_number);

create unique index if not exists bed_number_unique on hospital.beds(room_id,bed_number);

create unique index if not exists doctor_token_unique on patient.encounters(doctor_id,queue_date,token_number) where token_number is not null;

create unique index if not exists doctor_consultation_unique on patient.encounters(doctor_id) where queue_status='in_consultation';

create unique index if not exists active_bed_unique on patient.bed_allocations(bed_id) where end_at is null and status in ('reserved','occupied');

create unique index if not exists active_encounter_bed_unique on patient.bed_allocations(encounter_id) where end_at is null and status in ('reserved','occupied');

create unique index if not exists result_version_unique on laboratory.lab_results(order_item_id,version_number);

create unique index if not exists result_component_unique on laboratory.lab_result_values(result_id,component_code);

create unique index if not exists charged_order_unique on finance.invoice_items(order_item_id) where order_item_id is not null;

create unique index if not exists charged_bed_day_unique on finance.invoice_items(bed_allocation_id,charge_date) where bed_allocation_id is not null;

create unique index if not exists command_request_unique on security.audit_logs(user_id,record_key) where action='command';

do $$ begin if not exists(select 1 from pg_constraint where conrelid='security.profiles'::regclass and conname='profiles_hms_check') then alter table security.profiles add constraint profiles_hms_check check (status in ('active','inactive') and cardinality(roles)>0 and roles <@ array['admin','receptionist','doctor','nurse','head_nurse','lab','billing']::text[] and username ~ '^[a-z0-9._-]{3,40}$'); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='hospital.services'::regclass and conname='services_hms_check') then alter table hospital.services add constraint services_hms_check check (price>=0 and type in ('consultation','lab','procedure','other') and status in ('active','inactive')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='hospital.rooms'::regclass and conname='rooms_hms_check') then alter table hospital.rooms add constraint rooms_hms_check check (daily_rate>=0 and status in ('active','inactive')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='hospital.beds'::regclass and conname='beds_hms_check') then alter table hospital.beds add constraint beds_hms_check check (operational_status in ('available','maintenance')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='patient.patients'::regclass and conname='patients_hms_check') then alter table patient.patients add constraint patients_hms_check check (allergy_status in ('unknown','none_known','known') and (cnic is null or cnic ~ '^[0-9]{13}$') and (phone is null or phone ~ '^\+923[0-9]{9}$') and (emergency_contact_phone is null or emergency_contact_phone ~ '^\+923[0-9]{9}$')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='patient.appointments'::regclass and conname='appointments_hms_check') then alter table patient.appointments add constraint appointments_hms_check check (end_at>scheduled_at and status in ('scheduled','checked_in','completed','cancelled','no_show')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='patient.encounters'::regclass and conname='encounters_hms_check') then alter table patient.encounters add constraint encounters_hms_check check (type in ('opd','ipd','emergency') and status in ('open','admitted','discharged','completed','cancelled') and (queue_status is null or queue_status in ('waiting','called','in_consultation','completed','cancelled','no_show'))); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='patient.bed_allocations'::regclass and conname='bed_allocations_hms_check') then alter table patient.bed_allocations add constraint bed_allocations_hms_check check (daily_rate>=0 and (end_at is null or end_at>=start_at) and status in ('reserved','occupied','transferred','ended','cancelled')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='clinical.clinical_orders'::regclass and conname='clinical_orders_hms_check') then alter table clinical.clinical_orders add constraint clinical_orders_hms_check check (order_type in ('lab','medication','nursing_task') and status in ('draft','signed','in_progress','completed','cancelled') and priority in ('routine','urgent','stat')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='clinical.clinical_order_items'::regclass and conname='clinical_order_items_hms_check') then alter table clinical.clinical_order_items add constraint clinical_order_items_hms_check check (status in ('pending','in_progress','completed','cancelled')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='clinical.medication_administrations'::regclass and conname='medication_administrations_hms_check') then alter table clinical.medication_administrations add constraint medication_administrations_hms_check check (status in ('given','held','refused','missed') and (status='given' or length(trim(reason))>0)); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='laboratory.lab_specimens'::regclass and conname='lab_specimens_hms_check') then alter table laboratory.lab_specimens add constraint lab_specimens_hms_check check (status in ('collected','received','rejected') and (status<>'rejected' or length(trim(rejection_reason))>0)); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='laboratory.lab_results'::regclass and conname='lab_results_hms_check') then alter table laboratory.lab_results add constraint lab_results_hms_check check (status in ('draft','verified','released','amended') and version_number>0 and (verified_by is null or verified_by<>entered_by) and (status not in ('verified','released','amended') or (verified_by is not null and verified_at is not null)) and (status not in ('released','amended') or released_at is not null)); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='finance.invoices'::regclass and conname='invoices_hms_check') then alter table finance.invoices add constraint invoices_hms_check check (status in ('draft','issued','void')); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='finance.invoice_items'::regclass and conname='invoice_items_hms_check') then alter table finance.invoice_items add constraint invoice_items_hms_check check (quantity>0 and unit_price>=0 and discount>=0 and discount<=round(quantity*unit_price,2) and tax=0); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='finance.payments'::regclass and conname='payments_hms_check') then alter table finance.payments add constraint payments_hms_check check (amount>0 and method='cash'); end if; end $$;

do $$ begin if not exists(select 1 from pg_constraint where conrelid='finance.payment_allocations'::regclass and conname='payment_allocations_hms_check') then alter table finance.payment_allocations add constraint payment_allocations_hms_check check (amount>0); end if; end $$;

alter table security.profiles enable row level security;

alter table security.doctors enable row level security;

alter table security.audit_logs enable row level security;

alter table hospital.departments enable row level security;

alter table hospital.services enable row level security;

alter table hospital.wards enable row level security;

alter table hospital.rooms enable row level security;

alter table hospital.beds enable row level security;

alter table patient.patients enable row level security;

alter table patient.patient_allergies enable row level security;

alter table patient.appointments enable row level security;

alter table patient.encounters enable row level security;

alter table patient.bed_allocations enable row level security;

alter table clinical.clinical_notes enable row level security;

alter table clinical.vital_signs enable row level security;

alter table clinical.clinical_orders enable row level security;

alter table clinical.clinical_order_items enable row level security;

alter table clinical.medication_administrations enable row level security;

alter table laboratory.lab_specimens enable row level security;

alter table laboratory.lab_results enable row level security;

alter table laboratory.lab_result_values enable row level security;

alter table finance.invoices enable row level security;

alter table finance.invoice_items enable row level security;

alter table finance.payments enable row level security;

alter table finance.payment_allocations enable row level security;

alter table common.notifications enable row level security;

alter table common.diagnostic_reviews enable row level security;

alter table common.patient_documents enable row level security;

alter table common.staff_messages enable row level security;

-- All original contract relationships use RESTRICT.
alter table security.profiles add constraint profiles_id_fk foreign key (id) references auth.users(id) on delete restrict;
alter table security.profiles add constraint profiles_department_id_fk foreign key (department_id) references hospital.departments(id) on delete restrict;
alter table security.doctors add constraint doctors_id_fk foreign key (id) references security.profiles(id) on delete restrict;
alter table security.audit_logs add constraint audit_logs_user_id_fk foreign key (user_id) references security.profiles(id) on delete restrict;
alter table hospital.services add constraint services_department_id_fk foreign key (department_id) references hospital.departments(id) on delete restrict;
alter table hospital.wards add constraint wards_department_id_fk foreign key (department_id) references hospital.departments(id) on delete restrict;
alter table hospital.wards add constraint wards_head_nurse_id_fk foreign key (head_nurse_id) references security.profiles(id) on delete restrict;
alter table hospital.rooms add constraint rooms_ward_id_fk foreign key (ward_id) references hospital.wards(id) on delete restrict;
alter table hospital.beds add constraint beds_room_id_fk foreign key (room_id) references hospital.rooms(id) on delete restrict;
alter table patient.patients add constraint patients_registered_by_fk foreign key (registered_by) references security.profiles(id) on delete restrict;
alter table patient.patient_allergies add constraint patient_allergies_patient_id_fk foreign key (patient_id) references patient.patients(id) on delete restrict;
alter table patient.patient_allergies add constraint patient_allergies_recorded_by_fk foreign key (recorded_by) references security.profiles(id) on delete restrict;
alter table patient.appointments add constraint appointments_patient_id_fk foreign key (patient_id) references patient.patients(id) on delete restrict;
alter table patient.appointments add constraint appointments_doctor_id_fk foreign key (doctor_id) references security.doctors(id) on delete restrict;
alter table patient.appointments add constraint appointments_service_id_fk foreign key (service_id) references hospital.services(id) on delete restrict;
alter table patient.appointments add constraint appointments_booked_by_fk foreign key (booked_by) references security.profiles(id) on delete restrict;
alter table patient.encounters add constraint encounters_patient_id_fk foreign key (patient_id) references patient.patients(id) on delete restrict;
alter table patient.encounters add constraint encounters_appointment_id_fk foreign key (appointment_id) references patient.appointments(id) on delete restrict;
alter table patient.encounters add constraint encounters_parent_encounter_id_fk foreign key (parent_encounter_id) references patient.encounters(id) on delete restrict;
alter table patient.encounters add constraint encounters_department_id_fk foreign key (department_id) references hospital.departments(id) on delete restrict;
alter table patient.encounters add constraint encounters_doctor_id_fk foreign key (doctor_id) references security.doctors(id) on delete restrict;
alter table patient.encounters add constraint encounters_nurse_id_fk foreign key (nurse_id) references security.profiles(id) on delete restrict;
alter table patient.encounters add constraint encounters_approved_by_fk foreign key (approved_by) references security.profiles(id) on delete restrict;
alter table patient.encounters add constraint encounters_registered_by_fk foreign key (registered_by) references security.profiles(id) on delete restrict;
alter table patient.bed_allocations add constraint bed_allocations_encounter_id_fk foreign key (encounter_id) references patient.encounters(id) on delete restrict;
alter table patient.bed_allocations add constraint bed_allocations_bed_id_fk foreign key (bed_id) references hospital.beds(id) on delete restrict;
alter table patient.bed_allocations add constraint bed_allocations_allocated_by_fk foreign key (allocated_by) references security.profiles(id) on delete restrict;
alter table clinical.clinical_notes add constraint clinical_notes_encounter_id_fk foreign key (encounter_id) references patient.encounters(id) on delete restrict;
alter table clinical.clinical_notes add constraint clinical_notes_author_id_fk foreign key (author_id) references security.profiles(id) on delete restrict;
alter table clinical.clinical_notes add constraint clinical_notes_recipient_id_fk foreign key (recipient_id) references security.profiles(id) on delete restrict;
alter table clinical.clinical_notes add constraint clinical_notes_previous_note_id_fk foreign key (previous_note_id) references clinical.clinical_notes(id) on delete restrict;
alter table clinical.vital_signs add constraint vital_signs_encounter_id_fk foreign key (encounter_id) references patient.encounters(id) on delete restrict;
alter table clinical.vital_signs add constraint vital_signs_recorded_by_fk foreign key (recorded_by) references security.profiles(id) on delete restrict;
alter table clinical.clinical_orders add constraint clinical_orders_encounter_id_fk foreign key (encounter_id) references patient.encounters(id) on delete restrict;
alter table clinical.clinical_orders add constraint clinical_orders_ordered_by_fk foreign key (ordered_by) references security.profiles(id) on delete restrict;
alter table clinical.clinical_orders add constraint clinical_orders_reviewer_id_fk foreign key (reviewer_id) references security.profiles(id) on delete restrict;
alter table clinical.clinical_order_items add constraint clinical_order_items_order_id_fk foreign key (order_id) references clinical.clinical_orders(id) on delete restrict;
alter table clinical.clinical_order_items add constraint clinical_order_items_service_id_fk foreign key (service_id) references hospital.services(id) on delete restrict;
alter table clinical.clinical_order_items add constraint clinical_order_items_assigned_to_fk foreign key (assigned_to) references security.profiles(id) on delete restrict;
alter table clinical.clinical_order_items add constraint clinical_order_items_performed_by_fk foreign key (performed_by) references security.profiles(id) on delete restrict;
alter table clinical.medication_administrations add constraint medication_administrations_order_item_id_fk foreign key (order_item_id) references clinical.clinical_order_items(id) on delete restrict;
alter table clinical.medication_administrations add constraint medication_administrations_nurse_id_fk foreign key (nurse_id) references security.profiles(id) on delete restrict;
alter table laboratory.lab_specimens add constraint lab_specimens_order_item_id_fk foreign key (order_item_id) references clinical.clinical_order_items(id) on delete restrict;
alter table laboratory.lab_specimens add constraint lab_specimens_collected_by_fk foreign key (collected_by) references security.profiles(id) on delete restrict;
alter table laboratory.lab_specimens add constraint lab_specimens_received_by_fk foreign key (received_by) references security.profiles(id) on delete restrict;
alter table laboratory.lab_results add constraint lab_results_order_item_id_fk foreign key (order_item_id) references clinical.clinical_order_items(id) on delete restrict;
alter table laboratory.lab_results add constraint lab_results_specimen_id_fk foreign key (specimen_id) references laboratory.lab_specimens(id) on delete restrict;
alter table laboratory.lab_results add constraint lab_results_previous_result_id_fk foreign key (previous_result_id) references laboratory.lab_results(id) on delete restrict;
alter table laboratory.lab_results add constraint lab_results_entered_by_fk foreign key (entered_by) references security.profiles(id) on delete restrict;
alter table laboratory.lab_results add constraint lab_results_verified_by_fk foreign key (verified_by) references security.profiles(id) on delete restrict;
alter table laboratory.lab_result_values add constraint lab_result_values_result_id_fk foreign key (result_id) references laboratory.lab_results(id) on delete restrict;
alter table finance.invoices add constraint invoices_encounter_id_fk foreign key (encounter_id) references patient.encounters(id) on delete restrict;
alter table finance.invoices add constraint invoices_issued_by_fk foreign key (issued_by) references security.profiles(id) on delete restrict;
alter table finance.invoices add constraint invoices_created_by_fk foreign key (created_by) references security.profiles(id) on delete restrict;
alter table finance.invoice_items add constraint invoice_items_invoice_id_fk foreign key (invoice_id) references finance.invoices(id) on delete restrict;
alter table finance.invoice_items add constraint invoice_items_service_id_fk foreign key (service_id) references hospital.services(id) on delete restrict;
alter table finance.invoice_items add constraint invoice_items_order_item_id_fk foreign key (order_item_id) references clinical.clinical_order_items(id) on delete restrict;
alter table finance.invoice_items add constraint invoice_items_bed_allocation_id_fk foreign key (bed_allocation_id) references patient.bed_allocations(id) on delete restrict;
alter table finance.payments add constraint payments_patient_id_fk foreign key (patient_id) references patient.patients(id) on delete restrict;
alter table finance.payments add constraint payments_received_by_fk foreign key (received_by) references security.profiles(id) on delete restrict;
alter table finance.payment_allocations add constraint payment_allocations_payment_id_fk foreign key (payment_id) references finance.payments(id) on delete restrict;
alter table finance.payment_allocations add constraint payment_allocations_invoice_id_fk foreign key (invoice_id) references finance.invoices(id) on delete restrict;
alter table common.notifications add constraint notifications_user_id_fk foreign key (user_id) references security.profiles(id) on delete restrict;
alter table common.notifications add constraint notifications_encounter_id_fk foreign key (encounter_id) references patient.encounters(id) on delete restrict;
alter table common.notifications add constraint notifications_lab_result_id_fk foreign key (lab_result_id) references laboratory.lab_results(id) on delete restrict;
alter table common.diagnostic_reviews add constraint diagnostic_reviews_lab_result_id_fk foreign key (lab_result_id) references laboratory.lab_results(id) on delete restrict;
alter table common.diagnostic_reviews add constraint diagnostic_reviews_reviewed_by_fk foreign key (reviewed_by) references security.doctors(id) on delete restrict;
alter table common.diagnostic_reviews add constraint diagnostic_reviews_followup_owner_id_fk foreign key (followup_owner_id) references security.profiles(id) on delete restrict;
alter table common.patient_documents add constraint patient_documents_encounter_id_fk foreign key (encounter_id) references patient.encounters(id) on delete restrict;
alter table common.patient_documents add constraint patient_documents_order_item_id_fk foreign key (order_item_id) references clinical.clinical_order_items(id) on delete restrict;
alter table common.patient_documents add constraint patient_documents_lab_result_id_fk foreign key (lab_result_id) references laboratory.lab_results(id) on delete restrict;
alter table common.patient_documents add constraint patient_documents_uploaded_by_fk foreign key (uploaded_by) references security.profiles(id) on delete restrict;
commit;
