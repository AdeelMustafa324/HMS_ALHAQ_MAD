-- Existing project only. Resolve the unexplained 90th relationship separately first.
-- Save all NOTICE output for rollback. No DDL until every precondition passes.
begin;
set local search_path=pg_catalog;
set local lock_timeout='5s';
do $cleanup$
declare
 g record; a pg_constraint; b pg_constraint; victim pg_constraint;
 schemas text[]:=array['security','hospital','patient','clinical','laboratory','finance','common'];
 problems text[]:='{}'; drops text[]:='{}'; restores text[]:='{}';
 stmt text; n integer; pairs integer;
begin
 -- Stabilize the inventory while checking. Take locks in a fixed order.
 for g in select oid from pg_class where relnamespace in
  (select oid from pg_namespace where nspname=any(schemas)) and relkind in ('r','p') order by oid loop
  execute format('lock table %s in access exclusive mode',g.oid::regclass);
 end loop;
 for g in select * from (values
  ('patient.encounters','encounters_registered_by_fk','encounters_registered_by_fkey','FOREIGN KEY (registered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_order_item_id_fk','invoice_items_order_item_id_fkey','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('patient.bed_allocations','bed_allocations_allocated_by_fk','bed_allocations_allocated_by_fkey','FOREIGN KEY (allocated_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_previous_result_id_fk','lab_results_previous_result_id_fkey','FOREIGN KEY (previous_result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_encounter_id_fk','clinical_notes_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_performed_by_fk','clinical_order_items_performed_by_fkey','FOREIGN KEY (performed_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_specimens','lab_specimens_received_by_fk','lab_specimens_received_by_fkey','FOREIGN KEY (received_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_parent_encounter_id_fk','encounters_parent_encounter_id_fkey','FOREIGN KEY (parent_encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('security.profiles','profiles_department_id_fk','profiles_department_id_fkey','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_order_id_fk','clinical_order_items_order_id_fkey','FOREIGN KEY (order_id) REFERENCES clinical.clinical_orders(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_service_id_fk','invoice_items_service_id_fkey','FOREIGN KEY (service_id) REFERENCES hospital.services(id) ON DELETE RESTRICT'),
  ('finance.invoices','invoices_encounter_id_fk','invoices_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_approved_by_fk','encounters_approved_by_fkey','FOREIGN KEY (approved_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_patient_id_fk','appointments_patient_id_fkey','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_doctor_id_fk','appointments_doctor_id_fkey','FOREIGN KEY (doctor_id) REFERENCES security.doctors(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_ordered_by_fk','clinical_orders_ordered_by_fkey','FOREIGN KEY (ordered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.bed_allocations','bed_allocations_bed_id_fk','bed_allocations_bed_id_fkey','FOREIGN KEY (bed_id) REFERENCES hospital.beds(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_order_item_id_fk','lab_results_order_item_id_fkey','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('clinical.medication_administrations','medication_administrations_nurse_id_fk','medication_administrations_nurse_id_fkey','FOREIGN KEY (nurse_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_verified_by_fk','lab_results_verified_by_fkey','FOREIGN KEY (verified_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_lab_result_id_fk','notifications_lab_result_fk','FOREIGN KEY (lab_result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_reviewer_id_fk','clinical_orders_reviewer_id_fkey','FOREIGN KEY (reviewer_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('hospital.services','services_department_id_fk','services_department_id_fkey','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('hospital.wards','wards_department_id_fk','wards_department_id_fkey','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('security.profiles','profiles_id_fk','profiles_id_fkey','FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE RESTRICT'),
  ('laboratory.lab_result_values','lab_result_values_result_id_fk','lab_result_values_result_id_fkey','FOREIGN KEY (result_id) REFERENCES laboratory.lab_results(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_recipient_id_fk','clinical_notes_recipient_id_fkey','FOREIGN KEY (recipient_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.patients','patients_registered_by_fk','patients_registered_by_fkey','FOREIGN KEY (registered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.payments','payments_patient_id_fk','payments_patient_id_fkey','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_service_id_fk','appointments_service_id_fkey','FOREIGN KEY (service_id) REFERENCES hospital.services(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_invoice_id_fk','invoice_items_invoice_id_fkey','FOREIGN KEY (invoice_id) REFERENCES finance.invoices(id) ON DELETE RESTRICT'),
  ('security.audit_logs','audit_logs_user_id_fk','audit_logs_user_id_fkey','FOREIGN KEY (user_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_specimens','lab_specimens_collected_by_fk','lab_specimens_collected_by_fkey','FOREIGN KEY (collected_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.appointments','appointments_booked_by_fk','appointments_booked_by_fkey','FOREIGN KEY (booked_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_encounter_id_fk','notifications_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('clinical.clinical_orders','clinical_orders_encounter_id_fk','clinical_orders_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('clinical.medication_administrations','medication_administrations_order_item_id_fk','medication_administrations_order_item_id_fkey','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_department_id_fk','encounters_department_id_fkey','FOREIGN KEY (department_id) REFERENCES hospital.departments(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_previous_note_id_fk','clinical_notes_previous_note_id_fkey','FOREIGN KEY (previous_note_id) REFERENCES clinical.clinical_notes(id) ON DELETE RESTRICT'),
  ('hospital.beds','beds_room_id_fk','beds_room_id_fkey','FOREIGN KEY (room_id) REFERENCES hospital.rooms(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_patient_id_fk','encounters_patient_id_fkey','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('laboratory.lab_specimens','lab_specimens_order_item_id_fk','lab_specimens_order_item_id_fkey','FOREIGN KEY (order_item_id) REFERENCES clinical.clinical_order_items(id) ON DELETE RESTRICT'),
  ('patient.bed_allocations','bed_allocations_encounter_id_fk','bed_allocations_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_nurse_id_fk','encounters_nurse_id_fkey','FOREIGN KEY (nurse_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.payments','payments_received_by_fk','payments_received_by_fkey','FOREIGN KEY (received_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('finance.payment_allocations','payment_allocations_payment_id_fk','payment_allocations_payment_id_fkey','FOREIGN KEY (payment_id) REFERENCES finance.payments(id) ON DELETE RESTRICT'),
  ('clinical.clinical_notes','clinical_notes_author_id_fk','clinical_notes_author_id_fkey','FOREIGN KEY (author_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_service_id_fk','clinical_order_items_service_id_fkey','FOREIGN KEY (service_id) REFERENCES hospital.services(id) ON DELETE RESTRICT'),
  ('finance.invoices','invoices_issued_by_fk','invoices_issued_by_fkey','FOREIGN KEY (issued_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('hospital.rooms','rooms_ward_id_fk','rooms_ward_id_fkey','FOREIGN KEY (ward_id) REFERENCES hospital.wards(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_doctor_id_fk','encounters_doctor_id_fkey','FOREIGN KEY (doctor_id) REFERENCES security.doctors(id) ON DELETE RESTRICT'),
  ('patient.patient_allergies','patient_allergies_patient_id_fk','patient_allergies_patient_id_fkey','FOREIGN KEY (patient_id) REFERENCES patient.patients(id) ON DELETE RESTRICT'),
  ('finance.payment_allocations','payment_allocations_invoice_id_fk','payment_allocations_invoice_id_fkey','FOREIGN KEY (invoice_id) REFERENCES finance.invoices(id) ON DELETE RESTRICT'),
  ('patient.patient_allergies','patient_allergies_recorded_by_fk','patient_allergies_recorded_by_fkey','FOREIGN KEY (recorded_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('security.doctors','doctors_id_fk','doctors_id_fkey','FOREIGN KEY (id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.vital_signs','vital_signs_encounter_id_fk','vital_signs_encounter_id_fkey','FOREIGN KEY (encounter_id) REFERENCES patient.encounters(id) ON DELETE RESTRICT'),
  ('common.notifications','notifications_user_id_fk','notifications_user_id_fkey','FOREIGN KEY (user_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('laboratory.lab_results','lab_results_entered_by_fk','lab_results_entered_by_fkey','FOREIGN KEY (entered_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('hospital.wards','wards_head_nurse_id_fk','wards_head_nurse_id_fkey','FOREIGN KEY (head_nurse_id) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('patient.encounters','encounters_appointment_id_fk','encounters_appointment_id_fkey','FOREIGN KEY (appointment_id) REFERENCES patient.appointments(id) ON DELETE RESTRICT'),
  ('finance.invoice_items','invoice_items_bed_allocation_id_fk','invoice_items_bed_allocation_id_fkey','FOREIGN KEY (bed_allocation_id) REFERENCES patient.bed_allocations(id) ON DELETE RESTRICT'),
  ('clinical.vital_signs','vital_signs_recorded_by_fk','vital_signs_recorded_by_fkey','FOREIGN KEY (recorded_by) REFERENCES security.profiles(id) ON DELETE RESTRICT'),
  ('clinical.clinical_order_items','clinical_order_items_assigned_to_fk','clinical_order_items_assigned_to_fkey','FOREIGN KEY (assigned_to) REFERENCES security.profiles(id) ON DELETE RESTRICT')
 ) x(tbl,canonical,legacy,expected) loop
  select * into a from pg_constraint where conrelid=to_regclass(g.tbl) and conname=g.canonical and contype='f';
  select * into b from pg_constraint where conrelid=to_regclass(g.tbl) and conname=g.legacy and contype='f';
  if a.oid is null or b.oid is null or not a.convalidated or not b.convalidated
    or (a.conkey,a.confrelid,a.confkey) is distinct from (b.conkey,b.confrelid,b.confkey)
    or regexp_replace(pg_get_constraintdef(a.oid),' ON DELETE (RESTRICT|NO ACTION|CASCADE|SET NULL|SET DEFAULT)','')<>replace(g.expected,' ON DELETE RESTRICT','')
    or regexp_replace(pg_get_constraintdef(b.oid),' ON DELETE (RESTRICT|NO ACTION|CASCADE|SET NULL|SET DEFAULT)','')<>replace(g.expected,' ON DELETE RESTRICT','')
    or (select count(*) from pg_constraint where contype='f' and conrelid=a.conrelid and conkey=a.conkey and confrelid=a.confrelid and confkey=a.confkey)<>2 then
   problems:=array_append(problems,g.tbl||'.'||g.canonical||' missing or mismatched');
  elsif a.confdeltype='r' then victim:=b;
  elsif b.confdeltype='r' and g.canonical<>'notifications_lab_result_id_fk' then victim:=a;
  else
   problems:=array_append(problems,g.tbl||'.'||g.canonical||' no eligible RESTRICT keeper');
  end if;
  if cardinality(problems)=0 then
   drops:=array_append(drops,format('alter table %s drop constraint %I',victim.conrelid::regclass,victim.conname));
   restores:=array_append(restores,format('alter table %s add constraint %I %s;',victim.conrelid::regclass,victim.conname,pg_get_constraintdef(victim.oid)));
  end if;
 end loop;
 select count(*),count(*)-count(distinct (conrelid,conkey,confrelid,confkey)) into n,pairs
 from pg_constraint where contype='f' and connamespace in (select oid from pg_namespace where nspname=any(schemas));
 if n<>152 or pairs<>63 then problems:=array_append(problems,format('%s FKs, %s excess copies. Expected 152 and 63. Review docs/FOREIGN_KEY_REVIEW.sql first',n,pairs)); end if;
 if cardinality(problems)>0 then raise exception 'Precheck failed: %',array_to_string(problems,', '); end if;
 foreach stmt in array restores loop raise notice '%',stmt; end loop;
 foreach stmt in array drops loop execute stmt; end loop;
 select count(*),count(*)-count(distinct (conrelid,conkey,confrelid,confkey)) into n,pairs
 from pg_constraint where contype='f' and connamespace in (select oid from pg_namespace where nspname=any(schemas));
 if n<>89 or pairs<>0 then raise exception 'Postcheck failed: % FKs and % duplicates',n,pairs; end if;
end $cleanup$;
commit;
