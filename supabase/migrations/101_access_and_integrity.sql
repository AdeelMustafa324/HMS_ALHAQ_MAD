-- Review-only draft. Adds authorization helpers, RLS and immutable-record guards.
begin;
create or replace function security.is_active() returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from security.profiles where id=auth.uid() and status='active');
$$;
create or replace function security.is_ready() returns boolean language sql stable security definer set search_path='' as $$
 select security.is_active() and not coalesce((select (raw_app_meta_data->>'must_change_password')::boolean from auth.users where id=auth.uid()),false);
$$;
create or replace function security.has_role(p_roles text[]) returns boolean language sql stable security definer set search_path='' as $$
 select security.is_ready() and exists(select 1 from security.profiles where id=auth.uid() and roles && p_roles);
$$;
create or replace function security.require_role(p_roles text[]) returns void language plpgsql security definer set search_path='' as $$
 begin if not security.has_role(p_roles) then raise exception 'Your active account is not authorized for this action.' using errcode='42501'; end if; end;
$$;
create or replace function security.can_encounter(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select security.is_ready() and exists(select 1 from patient.encounters e where e.id=p_id and (
  security.has_role(array['receptionist','billing']) or
  (security.has_role(array['doctor']) and (e.doctor_id=auth.uid() or exists(select 1 from common.notifications n where n.encounter_id=e.id and n.user_id=auth.uid() and n.type='critical_result') or exists(select 1 from clinical.clinical_notes n where n.encounter_id=e.id and n.note_type='consult_request' and n.signed_at is not null and n.recipient_id=auth.uid()))) or
  (security.has_role(array['nurse']) and (e.nurse_id=auth.uid() or exists(select 1 from clinical.clinical_notes n where n.encounter_id=e.id and n.note_type='handover' and n.signed_at is not null and n.accepted_at is null and n.author_id=e.nurse_id and n.recipient_id=auth.uid()) or (e.type in ('opd','emergency') and e.nurse_id is null and e.status='open' and e.department_id=(select department_id from security.profiles where id=auth.uid())))) or
  (security.has_role(array['head_nurse']) and exists(select 1 from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id where a.encounter_id=e.id and a.end_at is null and w.head_nurse_id=auth.uid())) or
  (security.has_role(array['lab']) and exists(select 1 from clinical.clinical_orders o where o.encounter_id=e.id and o.order_type='lab' and o.status in ('signed','in_progress','completed')))
 ));
$$;
create or replace function security.can_clinical(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select security.is_ready() and exists(select 1 from patient.encounters e where e.id=p_id and ((security.has_role(array['doctor']) and (e.doctor_id=auth.uid() or exists(select 1 from common.notifications n where n.encounter_id=e.id and n.user_id=auth.uid() and n.type='critical_result') or exists(select 1 from clinical.clinical_notes n where n.encounter_id=e.id and n.note_type='consult_request' and n.signed_at is not null and n.recipient_id=auth.uid()))) or (security.has_role(array['nurse']) and (e.nurse_id=auth.uid() or exists(select 1 from clinical.clinical_notes n where n.encounter_id=e.id and n.note_type='handover' and n.signed_at is not null and n.accepted_at is null and n.author_id=e.nurse_id and n.recipient_id=auth.uid()) or (e.type='emergency' and e.status='open' and e.department_id=(select department_id from security.profiles where id=auth.uid()))))));
$$;
create or replace function security.can_order(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from clinical.clinical_orders o where o.id=p_id and (security.can_clinical(o.encounter_id) or (security.has_role(array['lab']) and o.order_type='lab' and o.status in ('signed','in_progress','completed'))));
$$;
create or replace function security.can_item(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from clinical.clinical_order_items i where i.id=p_id and security.can_order(i.order_id));
$$;
create or replace function security.audit_change() returns trigger language plpgsql security definer set search_path='' as $$
 declare row_data jsonb;
 begin
  row_data:=case when TG_OP='DELETE' then to_jsonb(old) else to_jsonb(new) end;
  insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
  values(auth.uid(),lower(TG_OP),TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME,coalesce(row_data->>'id',row_data->>'payment_id','record'),
   case when TG_TABLE_SCHEMA in ('patient','clinical','laboratory','common') then
    jsonb_build_object('fields', (select jsonb_agg(k order by k) from jsonb_object_keys(row_data) k), 'content_redacted', true)
   else jsonb_build_object('before',case when TG_OP<>'INSERT' then to_jsonb(old) else null end,'after',case when TG_OP<>'DELETE' then to_jsonb(new) else null end) end,now());
  return coalesce(new,old);
 end;
$$;
create or replace function security.guard_record() returns trigger language plpgsql security definer set search_path='' as $$
 declare parent_status text;
 begin
  if TG_TABLE_NAME='clinical_notes' and (to_jsonb(old)->>'signed_at') is not null then
   if TG_OP='UPDATE' and (to_jsonb(new)-'accepted_at')=(to_jsonb(old)-'accepted_at') and old.accepted_at is null then return new; end if;
   raise exception 'Signed notes are locked. Create an amendment.';
  elsif TG_TABLE_NAME='clinical_orders' and (to_jsonb(old)->>'signed_at') is not null then
   if TG_OP='UPDATE' and (to_jsonb(new)-array['status','stop_reason','stopped_by','stopped_at'])=(to_jsonb(old)-array['status','stop_reason','stopped_by','stopped_at']) then return new; end if;
   raise exception 'Signed orders are locked.';
  elsif TG_TABLE_NAME='clinical_order_items' then
   select status into parent_status from clinical.clinical_orders where id=old.order_id;
   if parent_status<>'draft' and (TG_OP='DELETE' or (to_jsonb(new)-array['status','performed_at','performed_by'])<>(to_jsonb(old)-array['status','performed_at','performed_by'])) then raise exception 'Signed order items are locked.'; end if;
  elsif TG_TABLE_NAME='lab_results' and (to_jsonb(old)->>'status') in ('released','amended') then raise exception 'Released reports are locked. Create an amendment.';
  elsif TG_TABLE_NAME='lab_result_values' then
   select status into parent_status from laboratory.lab_results where id=old.result_id;
   if parent_status<>'draft' then raise exception 'Verified result values are locked.'; end if;
  elsif TG_TABLE_NAME='invoices' and (to_jsonb(old)->>'status')='issued' then
   if TG_OP='UPDATE' and new.status='void' and (to_jsonb(new)-'status')=(to_jsonb(old)-'status') then return new; end if;
   raise exception 'Issued invoices are locked.';
  elsif TG_TABLE_NAME='invoice_items' then
   select status into parent_status from finance.invoices where id=old.invoice_id;
   if TG_OP='UPDATE' and parent_status='void' and (to_jsonb(new)-'active_claim')=(to_jsonb(old)-'active_claim') then return new; end if;
   if parent_status<>'draft' then raise exception 'Issued invoice items are locked.'; end if;
  end if;
  return coalesce(new,old);
 end;
$$;
-- Only SELECT is granted to app clients. All mutations use reviewed command functions.
do $$ declare t record; begin
 for t in select schemaname,tablename from pg_tables where schemaname=any(array['security','hospital','patient','clinical','laboratory','finance','common']) loop
  execute format('revoke all on %I.%I from anon, authenticated',t.schemaname,t.tablename);
  execute format('grant select on %I.%I to authenticated',t.schemaname,t.tablename);
  execute format('grant all on %I.%I to service_role',t.schemaname,t.tablename);
  execute format('alter table %I.%I enable row level security',t.schemaname,t.tablename);
  -- Existing policies are not silently removed. This migration must be reviewed on an existing project.
  if t.tablename<>'audit_logs' then
   execute format('drop trigger if exists hms_audit on %I.%I',t.schemaname,t.tablename);
   execute format('create trigger hms_audit after insert or update or delete on %I.%I for each row execute function security.audit_change()',t.schemaname,t.tablename);
  end if;
 end loop;
end $$;
create policy hms_profiles_read on security.profiles for select to authenticated using(security.is_active() and (id=auth.uid() or security.has_role(array['admin'])));
create policy hms_doctors_read on security.doctors for select to authenticated using(security.is_ready());
create policy hms_audit_read on security.audit_logs for select to authenticated using(security.has_role(array['admin']));
do $$ declare t text; begin foreach t in array array['departments','services','wards','rooms','beds'] loop
 execute format('create policy hms_setup_read on hospital.%I for select to authenticated using(security.is_ready())',t);
end loop; end $$;
create policy hms_patients_read on patient.patients for select to authenticated using(security.has_role(array['receptionist','billing']) or (security.has_role(array['nurse']) and registered_by=auth.uid()) or exists(select 1 from patient.encounters e where e.patient_id=patients.id and security.can_encounter(e.id)));
create policy hms_allergies_read on patient.patient_allergies for select to authenticated using(exists(select 1 from patient.encounters e where e.patient_id=patient_allergies.patient_id and security.can_clinical(e.id)));
create policy hms_appointments_read on patient.appointments for select to authenticated using(security.has_role(array['receptionist']) or (security.has_role(array['doctor']) and doctor_id=auth.uid()));
create policy hms_encounters_read on patient.encounters for select to authenticated using(security.can_encounter(id));
create policy hms_allocations_read on patient.bed_allocations for select to authenticated using(security.can_encounter(encounter_id));
create policy hms_notes_read on clinical.clinical_notes for select to authenticated using(security.can_clinical(encounter_id));
create policy hms_vitals_read on clinical.vital_signs for select to authenticated using(security.can_clinical(encounter_id));
create policy hms_orders_read on clinical.clinical_orders for select to authenticated using(security.can_order(id));
create policy hms_items_read on clinical.clinical_order_items for select to authenticated using(security.can_item(id));
create policy hms_medications_read on clinical.medication_administrations for select to authenticated using(exists(select 1 from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where i.id=order_item_id and security.can_clinical(o.encounter_id)));
create policy hms_specimens_read on laboratory.lab_specimens for select to authenticated using(security.can_item(order_item_id));
create policy hms_results_read on laboratory.lab_results for select to authenticated using(security.has_role(array['lab']) or (status in ('released','amended') and security.can_item(order_item_id)));
create policy hms_result_values_read on laboratory.lab_result_values for select to authenticated using(exists(select 1 from laboratory.lab_results r where r.id=result_id));
create policy hms_invoices_read on finance.invoices for select to authenticated using(security.has_role(array['billing','receptionist']));
create policy hms_invoice_items_read on finance.invoice_items for select to authenticated using(security.has_role(array['billing','receptionist']));
create policy hms_payments_read on finance.payments for select to authenticated using(security.has_role(array['billing','receptionist']));
create policy hms_allocations_finance_read on finance.payment_allocations for select to authenticated using(security.has_role(array['billing','receptionist']));
create policy hms_notifications_read on common.notifications for select to authenticated using(security.is_ready() and user_id=auth.uid());
create policy hms_reviews_read on common.diagnostic_reviews for select to authenticated using(security.has_role(array['doctor']) and reviewed_by=auth.uid());
create policy hms_documents_read on common.patient_documents for select to authenticated using(security.can_clinical(encounter_id) or (security.has_role(array['lab']) and security.can_encounter(encounter_id) and document_type='lab_report'));
create policy hms_messages_read on common.staff_messages for select to authenticated using(security.is_ready() and auth.uid() in(sender_id,recipient_id));
do $$ declare t text; begin foreach t in array array['clinical.clinical_notes','clinical.clinical_orders','clinical.clinical_order_items','laboratory.lab_results','laboratory.lab_result_values','finance.invoices','finance.invoice_items'] loop
 execute format('create trigger hms_immutable before update or delete on %s for each row execute function security.guard_record()',t);
end loop; end $$;
-- Directory projections intentionally expose only identity labels, role and department.
create or replace function security.directory_rows() returns table(id uuid,full_name text,roles text[],department_id uuid) language sql stable security definer set search_path='' as $$
 select p.id,p.full_name,p.roles,p.department_id from security.profiles p where p.status='active' and security.is_ready();
$$;
create or replace view security.staff_directory with(security_invoker=true) as select * from security.directory_rows();
create or replace view security.doctor_directory with(security_invoker=true) as select d.*,p.full_name,p.department_id from security.doctors d join security.staff_directory p on p.id=d.id;
commit;
