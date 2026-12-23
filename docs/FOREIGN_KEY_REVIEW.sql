-- READ ONLY: compare installed FKs with the local 100-126 reference.
-- Run the whole file in the same Supabase SQL Editor; paste/export the result rows.
-- An exact baseline returns zero rows. Additional/changed/missing constraints are listed.
-- Never drop constraints solely because they appear here: review both definitions.
-- This reads catalogs only. It does not inspect or modify patient records.
begin transaction read only;
set local search_path = pg_catalog;
with manifest(table_name,constraint_name,definition) as (
 values
  ('finance.approvals','approvals_decided_by_fkey','FOREIGN KEY (decided_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.approvals','approvals_invoice_id_fkey','FOREIGN KEY (invoice_id) REFERENCES finance.invoices(id) ON DELETE RESTRICT'),
  ('finance.approvals','approvals_payment_id_invoice_id_fkey','FOREIGN KEY (payment_id, invoice_id) REFERENCES finance.payment_allocations(payment_id, invoice_id) ON DELETE RESTRICT'),
  ('finance.approvals','approvals_requested_by_fkey','FOREIGN KEY (requested_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.approvals','approvals_split_invoice_id_fkey','FOREIGN KEY (split_invoice_id) REFERENCES finance.invoices(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_tariff_id_fkey','FOREIGN KEY (tariff_id) REFERENCES finance.service_tariffs(id) ON DELETE RESTRICT'),
  ('finance.invoices','invoices_abandoned_by_fkey','FOREIGN KEY (abandoned_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.service_tariffs','service_tariffs_changed_by_fkey','FOREIGN KEY (changed_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.service_tariffs','service_tariffs_service_id_fkey','FOREIGN KEY (service_id) REFERENCES hospital.services(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_allocation_id_fkey','FOREIGN KEY (allocation_id) REFERENCES patient.bed_allocations(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_dose_id_fkey','FOREIGN KEY (dose_id) REFERENCES clinical.medication_administrations(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_follow_up_id_fkey','FOREIGN KEY (follow_up_id) REFERENCES patient.follow_up_requests(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_message_id_fkey','FOREIGN KEY (message_id) REFERENCES common.staff_messages(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_note_id_fkey','FOREIGN KEY (note_id) REFERENCES clinical.clinical_notes(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_review_id_fkey','FOREIGN KEY (review_id) REFERENCES common.diagnostic_reviews(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_specimen_id_fkey','FOREIGN KEY (specimen_id) REFERENCES laboratory.lab_specimens(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_ward_id_fkey','FOREIGN KEY (ward_id) REFERENCES hospital.wards(id) ON DELETE RESTRICT'),
  ('common.result_followups','result_followups_id_fkey','FOREIGN KEY (id) REFERENCES common.diagnostic_reviews(id) ON DELETE RESTRICT'),
  ('common.result_followups','result_followups_owner_id_fkey','FOREIGN KEY (owner_id) REFERENCES security.doctors(id) ON DELETE RESTRICT'),
  ('common.result_followups','result_followups_repeat_item_id_fkey','FOREIGN KEY (repeat_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('laboratory.lab_specimens','lab_specimens_replaces_specimen_id_fkey','FOREIGN KEY (replaces_specimen_id) REFERENCES laboratory.lab_specimens(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_previous_item_id_fkey','FOREIGN KEY (previous_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('clinical.consultations','consultations_id_fkey','FOREIGN KEY (id) REFERENCES clinical.clinical_notes(id) ON DELETE RESTRICT'),
  ('clinical.consultations','consultations_reply_id_fkey','FOREIGN KEY (reply_id) REFERENCES clinical.clinical_notes(id) ON DELETE RESTRICT'),
  ('clinical.consultations','consultations_replacement_id_fkey','FOREIGN KEY (replacement_id) REFERENCES clinical.clinical_notes(id) ON DELETE RESTRICT'),
  ('clinical.dose_resolutions','dose_resolutions_id_fkey','FOREIGN KEY (id) REFERENCES clinical.medication_administrations(id) ON DELETE RESTRICT'),
  ('clinical.dose_resolutions','dose_resolutions_reviewed_by_fkey','FOREIGN KEY (reviewed_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.follow_up_requests','follow_up_requests_appointment_id_fkey','FOREIGN KEY (appointment_id) REFERENCES patient.appointments(id) ON DELETE RESTRICT'),
  ('patient.follow_up_requests','follow_up_requests_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('patient.follow_up_requests','follow_up_requests_updated_by_fkey','FOREIGN KEY (updated_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_author_id_fk','FOREIGN KEY (author_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_encounter_id_fk','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_previous_note_id_fk','FOREIGN KEY (previous_note_id) REFERENCES clinical.clinical_notes(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_recipient_id_fk','FOREIGN KEY (recipient_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_assigned_to_fk','FOREIGN KEY (assigned_to) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_order_id_fk','FOREIGN KEY (order_id) REFERENCES clinical.clinical_orders(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_performed_by_fk','FOREIGN KEY (performed_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_service_id_fk','FOREIGN KEY (service_id) REFERENCES hospital.services(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_encounter_id_fk','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_ordered_by_fk','FOREIGN KEY (ordered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_previous_order_id_fkey','FOREIGN KEY (previous_order_id) REFERENCES clinical.clinical_orders(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_reviewer_id_fk','FOREIGN KEY (reviewer_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_stopped_by_fkey','FOREIGN KEY (stopped_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.encounter_history','encounter_history_actor_id_fkey','FOREIGN KEY (actor_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.encounter_history','encounter_history_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('clinical.medication_administrations','medication_administrations_entered_in_error_by_fkey','FOREIGN KEY (entered_in_error_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.medication_administrations','medication_administrations_nurse_id_fk','FOREIGN KEY (nurse_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.medication_administrations','medication_administrations_order_item_id_fk','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('clinical.medication_schedules','medication_schedules_created_by_fkey','FOREIGN KEY (created_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.medication_schedules','medication_schedules_order_item_id_fkey','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('clinical.vital_signs','vital_signs_encounter_id_fk','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('clinical.vital_signs','vital_signs_entered_in_error_by_fkey','FOREIGN KEY (entered_in_error_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.vital_signs','vital_signs_recorded_by_fk','FOREIGN KEY (recorded_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('common.diagnostic_reviews','diagnostic_reviews_followup_owner_id_fk','FOREIGN KEY (followup_owner_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('common.diagnostic_reviews','diagnostic_reviews_lab_result_id_fk','FOREIGN KEY (lab_result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('common.diagnostic_reviews','diagnostic_reviews_reviewed_by_fk','FOREIGN KEY (reviewed_by) REFERENCES security.doctors(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_encounter_id_fk','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_lab_result_id_fk','FOREIGN KEY (lab_result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_user_id_fk','FOREIGN KEY (user_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('common.patient_documents','patient_documents_encounter_id_fk','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('common.patient_documents','patient_documents_lab_result_id_fk','FOREIGN KEY (lab_result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('common.patient_documents','patient_documents_order_item_id_fk','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('common.patient_documents','patient_documents_uploaded_by_fk','FOREIGN KEY (uploaded_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('common.staff_messages','staff_messages_recipient_id_fkey','FOREIGN KEY (recipient_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('common.staff_messages','staff_messages_sender_id_fkey','FOREIGN KEY (sender_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_bed_allocation_id_fk','FOREIGN KEY (bed_allocation_id) REFERENCES patient.bed_allocations(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_invoice_id_fk','FOREIGN KEY (invoice_id) REFERENCES finance.invoices(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_order_item_id_fk','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_service_id_fk','FOREIGN KEY (service_id) REFERENCES hospital.services(id) ON DELETE RESTRICT'),
  ('finance.invoices','invoices_created_by_fk','FOREIGN KEY (created_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.invoices','invoices_encounter_id_fk','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('finance.invoices','invoices_issued_by_fk','FOREIGN KEY (issued_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.payment_allocations','payment_allocations_invoice_id_fk','FOREIGN KEY (invoice_id) REFERENCES finance.invoices(id) ON DELETE RESTRICT'),
  ('finance.payment_allocations','payment_allocations_payment_id_fk','FOREIGN KEY (payment_id) REFERENCES finance.payments(id) ON DELETE RESTRICT'),
  ('finance.payments','payments_patient_id_fk','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('finance.payments','payments_received_by_fk','FOREIGN KEY (received_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('hospital.beds','beds_room_id_fk','FOREIGN KEY (room_id) REFERENCES hospital.rooms(id) ON DELETE RESTRICT'),
  ('hospital.nurse_ward_memberships','nurse_ward_memberships_assigned_by_fkey','FOREIGN KEY (assigned_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('hospital.nurse_ward_memberships','nurse_ward_memberships_nurse_id_fkey','FOREIGN KEY (nurse_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('hospital.nurse_ward_memberships','nurse_ward_memberships_ward_id_fkey','FOREIGN KEY (ward_id) REFERENCES hospital.wards(id) ON DELETE RESTRICT'),
  ('hospital.rooms','rooms_ward_id_fk','FOREIGN KEY (ward_id) REFERENCES hospital.wards(id) ON DELETE RESTRICT'),
  ('hospital.services','services_department_id_fk','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('hospital.wards','wards_department_id_fk','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('hospital.wards','wards_head_nurse_id_fk','FOREIGN KEY (head_nurse_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_result_values','lab_result_values_overridden_by_fkey','FOREIGN KEY (overridden_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_result_values','lab_result_values_result_id_fk','FOREIGN KEY (result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_entered_by_fk','FOREIGN KEY (entered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_order_item_id_fk','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_previous_result_id_fk','FOREIGN KEY (previous_result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_released_by_fkey','FOREIGN KEY (released_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_specimen_id_fk','FOREIGN KEY (specimen_id) REFERENCES laboratory.lab_specimens(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_verified_by_fk','FOREIGN KEY (verified_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_specimens','lab_specimens_collected_by_fk','FOREIGN KEY (collected_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_specimens','lab_specimens_order_item_id_fk','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('laboratory.lab_specimens','lab_specimens_received_by_fk','FOREIGN KEY (received_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_booked_by_fk','FOREIGN KEY (booked_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_doctor_id_fk','FOREIGN KEY (doctor_id) REFERENCES security.doctors(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_patient_id_fk','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_service_id_fk','FOREIGN KEY (service_id) REFERENCES hospital.services(id) ON DELETE RESTRICT'),
  ('patient.bed_allocations','bed_allocations_allocated_by_fk','FOREIGN KEY (allocated_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.bed_allocations','bed_allocations_bed_id_fk','FOREIGN KEY (bed_id) REFERENCES hospital.beds(id) ON DELETE RESTRICT'),
  ('patient.bed_allocations','bed_allocations_encounter_id_fk','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_appointment_id_fk','FOREIGN KEY (appointment_id) REFERENCES patient.appointments(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_approved_by_fk','FOREIGN KEY (approved_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_department_id_fk','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_doctor_id_fk','FOREIGN KEY (doctor_id) REFERENCES security.doctors(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_nurse_id_fk','FOREIGN KEY (nurse_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_parent_encounter_id_fk','FOREIGN KEY (parent_encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_patient_id_fk','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_registered_by_fk','FOREIGN KEY (registered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.patient_allergies','patient_allergies_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('patient.patient_allergies','patient_allergies_entered_in_error_by_fkey','FOREIGN KEY (entered_in_error_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.patient_allergies','patient_allergies_patient_id_fk','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('patient.patient_allergies','patient_allergies_recorded_by_fk','FOREIGN KEY (recorded_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.patients','patients_registered_by_fk','FOREIGN KEY (registered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('security.audit_logs','audit_logs_user_id_fk','FOREIGN KEY (user_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('security.doctors','doctors_id_fk','FOREIGN KEY (id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('security.profiles','profiles_department_id_fk','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('security.profiles','profiles_id_fk','FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE RESTRICT')
), expected as (
 select * from manifest where (to_regprocedure('patient.queue_guard(text,jsonb)') is not null
   or (table_name not in ('patient.follow_up_requests','clinical.consultations','clinical.dose_resolutions')
       and constraint_name<>'clinical_order_items_previous_item_id_fkey'))
   and (to_regclass('laboratory.review_snapshot') is not null or constraint_name not in
        ('notifications_specimen_id_fkey','lab_specimens_replaces_specimen_id_fkey'))
   and (to_regclass('common.result_worklist') is not null or
        (table_name<>'common.result_followups' and constraint_name<>'notifications_review_id_fkey'))
   and (to_regclass('finance.invoice_review') is not null or
       (table_name not in ('finance.approvals','finance.service_tariffs')
         and constraint_name not in ('invoice_items_tariff_id_fkey','invoices_abandoned_by_fkey')))
   and (to_regprocedure('common.notice_targets()') is not null or constraint_name not in
        ('notifications_allocation_id_fkey','notifications_dose_id_fkey','notifications_follow_up_id_fkey',
         'notifications_message_id_fkey','notifications_note_id_fkey','notifications_ward_id_fkey'))
), live as (
 select n.nspname||'.'||t.relname as table_name,c.conname as constraint_name,
  pg_get_constraintdef(c.oid) as definition,
  case c.confdeltype when 'r' then 'RESTRICT' when 'a' then 'NO ACTION'
   when 'c' then 'CASCADE' when 'n' then 'SET NULL' when 'd' then 'SET DEFAULT' end as delete_action,
  case c.confupdtype when 'r' then 'RESTRICT' when 'a' then 'NO ACTION'
   when 'c' then 'CASCADE' when 'n' then 'SET NULL' when 'd' then 'SET DEFAULT' end as update_action,
  c.convalidated as validated,c.condeferrable as deferrable,c.condeferred as initially_deferred,
  count(*) over(partition by c.conrelid,c.conkey,c.confrelid,c.confkey) as same_relationship_count
 from pg_constraint c join pg_class t on t.oid=c.conrelid
 join pg_namespace n on n.oid=t.relnamespace
 where c.contype='f' and n.nspname in ('security','hospital','patient','clinical','laboratory','finance','common')
), compared as (
 select case when l.constraint_name is null then 'missing_expected_constraint'
   when e.constraint_name is null then 'additional_constraint'
   when l.definition<>e.definition then 'changed_expected_constraint'
   else 'matches_baseline' end as finding,
  coalesce(l.table_name,e.table_name) as table_name,
  coalesce(l.constraint_name,e.constraint_name) as constraint_name,
  l.delete_action,l.update_action,l.validated,l.deferrable,l.initially_deferred,
  l.same_relationship_count,l.definition as installed_definition,e.definition as expected_definition,
  exists(select 1 from expected x where x.table_name=l.table_name and x.definition=l.definition) as installed_definition_matches_local_fk
 from live l full join expected e on e.table_name=l.table_name and e.constraint_name=l.constraint_name
)
select * from compared where finding<>'matches_baseline'
order by finding,table_name,constraint_name;
commit;
