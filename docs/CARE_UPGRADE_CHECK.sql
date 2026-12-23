-- Run on a copy of revision 117 before applying 118. Aggregates only.
-- A nonzero blocker stops the migration. Review counts require workflow review.
-- These checks do not decide which records to keep, create bookings or close visits.
begin transaction read only;
select 'duplicate active outpatient tickets' as finding,'blocker' as severity,count(*) as affected
from (select patient_id,doctor_id,queue_date from patient.encounters
  where type='opd' and status='open' and queue_status in ('waiting','called','in_consultation')
  group by patient_id,doctor_id,queue_date having count(*)>1) groups
union all
select 'duplicate admitted stays','blocker',count(*) from (select patient_id from patient.encounters
  where type='ipd' and status='admitted' group by patient_id having count(*)>1) groups
union all
select 'multiple active bed claims','blocker',count(*) from (
  select e.patient_id from patient.bed_allocations a join patient.encounters e on e.id=a.encounter_id
  where a.end_at is null and a.status in ('occupied','reserved')
  group by e.patient_id having count(*)>1) groups
union all
select 'previous follow-up dispositions without a structured request','review',count(*)
  from patient.encounters where disposition='follow_up'
union all
select 'unsigned ordinary notes on ended stays or visits','review',count(*)
  from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id
  where n.signed_at is null and n.previous_note_id is null and e.status not in ('open','admitted')
union all
select 'open no-show tickets with clinical entries','review',count(*)
  from patient.encounters e where e.status='open' and e.queue_status='no_show' and (
    exists(select from clinical.vital_signs v where v.encounter_id=e.id and v.entered_in_error_at is null)
    or exists(select from clinical.clinical_notes n where n.encounter_id=e.id)
    or exists(select from clinical.clinical_orders o where o.encounter_id=e.id and (o.status<>'cancelled' or o.signed_at is not null))
    or exists(select from patient.patient_allergies x where x.encounter_id=e.id and x.status='active')
    or exists(select from common.patient_documents d where d.encounter_id=e.id))
union all
select 'nursing amendments to rebuild with original task times','review',count(*)
  from clinical.clinical_orders o where o.status='draft' and o.order_type='nursing_task'
    and exists(select from clinical.clinical_order_items i where i.order_id=o.previous_order_id
      and i.status<>'cancelled' and i.scheduled_at is not null)
union all
select 'signed consult requests to classify with referring doctors','review',count(*)
  from clinical.clinical_notes where note_type='consult_request' and signed_at is not null
    and previous_note_id is null and recipient_id is not null
union all
select 'corrected administrations requiring retrospective review','review',count(*)
  from clinical.medication_administrations where entered_in_error_at is not null
union all
select 'unresolved nursing or medication orders on ended visits','review',count(*)
  from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id
  where o.order_type in ('nursing_task','medication') and o.status in ('draft','signed','in_progress')
    and e.status not in ('open','admitted')
union all
select 'current bed claims without active ward coverage','review',count(*)
  from patient.bed_allocations a join hospital.beds b on b.id=a.bed_id
    join hospital.rooms r on r.id=b.room_id join hospital.wards w on w.id=r.ward_id
  where a.end_at is null and a.status in ('occupied','reserved')
    and (w.status<>'active' or r.status<>'active' or w.head_nurse_id is null);
commit;
