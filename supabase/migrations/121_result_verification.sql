-- F01 & F20. Verification is bound to one frozen definition and all its values.
-- Run once after 120. No historical result or specimen is reinterpreted.
begin;
set local lock_timeout='5s';
select security.command_lock();

alter table laboratory.lab_results add column review_revision bigint not null default 1
  check(review_revision>0);

create function laboratory.bump_review_revision() returns trigger
language plpgsql security definer set search_path='' as $$
declare report uuid;
begin
  if tg_table_name='lab_results' then
    if (new.test_definition,new.definition_change_reason,new.amendment_reason) is distinct from
       (old.test_definition,old.definition_change_reason,old.amendment_reason) then
      if old.status<>'draft' then raise exception 'Only a draft definition can change.'; end if;
      new.review_revision:=old.review_revision+1;
    end if;
    return new;
  end if;
  if tg_op='UPDATE' then
    if new.result_id<>old.result_id then raise exception 'A component cannot move to another report.'; end if;
    if new is not distinct from old then return new; end if;
  end if;
  report:=case when tg_op='DELETE' then old.result_id else new.result_id end;
  update laboratory.lab_results set review_revision=review_revision+1 where id=report and status='draft';
  if not found then raise exception 'Only draft report values can change.'; end if;
  return null;
end $$;
create trigger review_definition before update of test_definition,definition_change_reason,amendment_reason
  on laboratory.lab_results for each row execute function laboratory.bump_review_revision();
create trigger review_components after insert or update or delete on laboratory.lab_result_values
  for each row execute function laboratory.bump_review_revision();

-- One SELECT returns a whole report, even if the component count exceeds a page.
-- Both sides of the aggregate use the caller's access policies.
create view laboratory.review_snapshot with(security_invoker=true) as
  select r.id,r.order_item_id,r.specimen_id,r.status,r.entered_by,r.verified_by,r.verified_at,
    r.released_at,r.version_number,r.previous_result_id,r.amendment_reason,r.definition_change_reason,
    r.test_definition,r.review_revision,b.encounter_id,b.full_name,b.mr_number,b.test_name,b.barcode,
    author.full_name as entered_name,verifier.full_name as verified_name,
    coalesce(parts.components,'[]'::jsonb) as components,
    (coalesce((r.test_definition->>'approved')::boolean,false)
      and parts.total>0 and parts.total=jsonb_array_length(r.test_definition->'components')
      and not exists(select from jsonb_array_elements(r.test_definition->'components') c
        where not exists(select from laboratory.lab_result_values v
          where v.result_id=r.id and v.component_code=c->>'code'))) as complete
  from laboratory.lab_results r join laboratory.result_board b on b.id=r.id
  left join security.staff_directory author on author.id=r.entered_by
  left join security.staff_directory verifier on verifier.id=r.verified_by
  cross join lateral (
    select count(*) total,jsonb_agg(to_jsonb(v)||jsonb_build_object('override_by_name',d.full_name)
      order by v.component_code,v.id) as components
    from laboratory.lab_result_values v left join security.staff_directory d on d.id=v.overridden_by
    where v.result_id=r.id
  ) parts;

create function laboratory.check_review(body jsonb) returns void
language plpgsql set search_path='' as $$
declare r laboratory.lab_results;
begin
  perform security.require_role(array['lab']);
  select * into r from laboratory.lab_results where id=(body->>'id')::uuid for update;
  if not found or r.status<>'draft' then raise exception 'Only draft reports can be verified.'; end if;
  if r.entered_by=auth.uid() then raise exception 'Another laboratory user must verify your result.'; end if;
  if jsonb_typeof(body->'review_revision') is distinct from 'number'
     or (body->'review_revision') is distinct from to_jsonb(r.review_revision) then
    raise exception 'This result changed or the review is missing. Read the updated values and confirm again.';
  end if;
  if not exists(select from laboratory.review_snapshot where id=r.id and complete) then
    raise exception 'Enter every approved component before verification.';
  end if;
end $$;

create or replace function laboratory.hms_command(p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if p_action='verify_result' or
      (p_action='collect_specimen' and p_payload ? 'expected_rejected_specimen_id') then
    perform security.command_lock();
    if not exists(select from security.audit_logs where user_id=auth.uid()
         and action='command' and record_key=p_payload->>'request_id') then
      if p_action='verify_result' then
        perform laboratory.check_review(p_payload);
      else
        perform security.require_role(array['lab']);
        -- One order may be returned more than once. A form opened for an
        -- earlier barcode must never collect the next replacement silently.
        if not exists(select from laboratory.pending_orders o
            where o.id=(p_payload->>'id')::uuid and o.rejected_specimen_id is not distinct from
              nullif(p_payload->>'expected_rejected_specimen_id','')::uuid) then
          raise exception 'The specimen request changed. Refresh Pending Orders and check the latest barcode.';
        end if;
      end if;
    end if;
  end if;
  -- Remain inside the existing role, workflow, retry and release checks.
  return security.execute_command('laboratory',p_action,p_payload);
end $$;
revoke all on function laboratory.hms_command(text,jsonb) from public,anon;
grant execute on function laboratory.hms_command(text,jsonb) to authenticated;

alter table common.notifications drop constraint notification_kind;
alter table common.notifications add constraint notification_kind check(type in (
  'result_released','critical_result','consult_request','handover','admission_approved',
  'critical_escalated','staff_message','nurse_assignment','follow_up','dose_review',
  'specimen_recollection','result_followup'));
alter table common.notifications add column specimen_id uuid
  references laboratory.lab_specimens(id) on delete restrict;
alter table common.notifications add column superseded_at timestamptz;
create unique index one_recollection_notice on common.notifications(specimen_id)
  where type='specimen_recollection';
alter table laboratory.lab_specimens add column replaces_specimen_id uuid unique
  references laboratory.lab_specimens(id) on delete restrict;
alter table laboratory.lab_specimens add column rejected_at timestamptz;
create index specimen_by_order_time on laboratory.lab_specimens(order_item_id,collected_at desc,id);

-- Existing rejected specimens are still actionable. Link a new barcode to the
-- latest rejected specimen of that item. A second rejection starts its own request.
create function laboratory.track_recollection() returns trigger
language plpgsql security definer set search_path='' as $$
declare recipient uuid;
begin
  if tg_op='INSERT' then
    select s.id into new.replaces_specimen_id from laboratory.lab_specimens s
      where s.order_item_id=new.order_item_id and s.status='rejected'
        and not exists(select from laboratory.lab_specimens replacement where replacement.replaces_specimen_id=s.id)
      order by s.rejected_at desc nulls last,s.collected_at desc,s.id limit 1;
  elsif new.status='rejected' and old.status<>'rejected' then
    new.rejected_at:=clock_timestamp();
    select id into recipient from security.profiles
      where id=old.collected_by and status='active' and 'lab'=any(roles);
    -- When the original collector is no longer eligible, the lab user returning
    -- this sample is responsible for the request on the shared pending list.
    insert into common.notifications(user_id,encounter_id,specimen_id,type,message,created_at)
      select coalesce(recipient,auth.uid()),o.encounter_id,old.id,'specimen_recollection',
        'A rejected specimen needs recollection. Review the reason before collecting.',now()
      from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
      where i.id=old.order_item_id;
  end if;
  return new;
end $$;
create trigger track_recollection before insert or update of status on laboratory.lab_specimens
  for each row execute function laboratory.track_recollection();

create or replace view laboratory.pending_orders with(security_invoker=true) as
  select i.id,i.service_id,o.encounter_id,o.priority,o.ordered_by,o.created_at,p.full_name,p.mr_number,s.name as test_name,
    case o.priority when 'stat' then 0 when 'urgent' then 1 else 2 end as priority_rank,i.scheduled_at,
    (rejected.id is not null) as recollection_required,rejected.id as rejected_specimen_id,
    rejected.barcode as previous_barcode,rejected.rejection_reason,rejected.rejected_at
  from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
    join patient.encounters e on e.id=o.encounter_id join patient.patients p on p.id=e.patient_id
    join hospital.services s on s.id=i.service_id
    left join lateral (
      select sp.* from laboratory.lab_specimens sp where sp.order_item_id=i.id and sp.status='rejected'
      and security.has_role(array['lab'])
      and not exists(select from laboratory.lab_specimens replacement where replacement.replaces_specimen_id=sp.id)
      order by sp.rejected_at desc nulls last,sp.collected_at desc,sp.id limit 1
    ) rejected on true
  where o.order_type='lab' and o.signed_at is not null and o.status in ('signed','in_progress')
    and i.status in ('pending','in_progress')
    and not exists(select from laboratory.lab_specimens sp where sp.order_item_id=i.id and sp.status<>'rejected');

revoke all on laboratory.review_snapshot from public,anon,authenticated;
grant select on laboratory.review_snapshot to authenticated;
revoke all on function laboratory.check_review(jsonb),laboratory.bump_review_revision(),
  laboratory.track_recollection() from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
