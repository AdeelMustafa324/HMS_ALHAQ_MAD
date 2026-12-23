-- Run as the database owner on a copy after 120 and before 121.
-- Totals only. These are reconciliation counts and can overlap.
-- No staff, patient, report, specimen or message content is returned.
begin transaction read only;
with decisions as (
  select d.followup_owner_id, p.status, p.roles
  from common.diagnostic_reviews d
  left join security.profiles p on p.id=d.followup_owner_id
  where d.action in ('follow_up','repeat_test')
), reports as (
  select r.id,r.status,r.test_definition,coalesce(r.test_definition->>'approved','false')='true' as approved,
    case when jsonb_typeof(r.test_definition->'components')='array'
      then r.test_definition->'components' else '[]'::jsonb end as definition
  from laboratory.lab_results r where r.status in ('verified','released','amended')
)
select 'prior decisions to assign and date' as finding,count(*) as affected from decisions
union all
select 'prior owners missing or outside the active doctor role',count(*) from decisions
  where followup_owner_id is null or status is distinct from 'active' or ('doctor'=any(roles)) is not true
union all
select 'verified before revision checks and awaiting release',count(*) from reports where status='verified'
union all
select 'reports needing definition or component review',count(*) from reports r
  where not approved or jsonb_array_length(r.definition)=0
    or jsonb_array_length(r.definition)<>(select count(*) from laboratory.lab_result_values where result_id=r.id)
    or exists(select from jsonb_array_elements(r.definition) c
      where not exists(select from laboratory.lab_result_values v where v.result_id=r.id
        and v.component_code=c->>'code' and nullif(trim(v.value),'') is not null))
union all
select 'pending lab orders with a previous rejection',count(*) from clinical.clinical_order_items i
  join clinical.clinical_orders o on o.id=i.order_id
  where o.order_type='lab' and o.status in ('signed','in_progress') and o.signed_at is not null
    and i.status in ('pending','in_progress')
    and exists(select from laboratory.lab_specimens s where s.order_item_id=i.id and s.status='rejected')
    and not exists(select from laboratory.lab_specimens s where s.order_item_id=i.id and s.status<>'rejected')
union all
select 'pending critical alerts including escalation copies',count(*) from common.notifications
  where type in ('critical_result','critical_escalated') and acknowledged_at is null
union all
select 'unread admissions already placed',count(*) from common.notifications n
  where n.type='admission_approved' and n.read_at is null
    and exists(select from patient.bed_allocations b where b.encounter_id=n.encounter_id)
union all
select 'legacy handover and consultation notices without a unique source',count(*) from common.notifications a
  where a.type in ('handover','consult_request') and 1<>(
    select count(*) from clinical.clinical_notes n where n.encounter_id=a.encounter_id and n.note_type=a.type
      and n.signed_at=a.created_at and n.recipient_id=a.user_id)
union all
select 'legacy staff notices without a unique source',count(*) from common.notifications a
  where a.type='staff_message' and 1<>(
    select count(*) from common.staff_messages m where m.recipient_id=a.user_id and m.created_at=a.created_at)
order by 1;
commit;
