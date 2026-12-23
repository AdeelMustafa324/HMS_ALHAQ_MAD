-- File 10. Run as the database owner on a restored copy at revision 126.
-- One statement gives all counts the same snapshot. Counts may overlap.
-- Review rows need human interpretation. An inventory count is not a defect.
begin transaction read only;
with documentation as (
  select exists(select from clinical.clinical_notes n
            where n.encounter_id=e.id and n.signed_at is not null
              and n.author_id=e.doctor_id and n.note_type in ('consultation','progress')) as signed,
         exists(select from clinical.encounter_history h
            where h.encounter_id=e.id and h.action='documentation_exception'
              and h.actor_id is not null and nullif(btrim(h.reason),'') is not null) as exception
  from patient.encounters e where e.type in ('opd','emergency') and e.status='completed'
), placements as (
  select e.id,e.status as visit_status,a.status as bed_status,
    exists(select from hospital.nurse_ward_memberships m join security.profiles p on p.id=m.nurse_id
      where m.nurse_id=e.nurse_id and m.ward_id=r.ward_id and m.status='active'
        and p.status='active' and 'nurse'=any(p.roles)) as covered,
    exists(select from common.notifications n where n.encounter_id=e.id
        and n.type='admission_approved' and n.read_at is null) as unread
  from patient.encounters e
    left join patient.bed_allocations a on a.encounter_id=e.id and a.end_at is null
      and a.status in ('reserved','occupied')
    left join hospital.beds b on b.id=a.bed_id
    left join hospital.rooms r on r.id=b.room_id
  where e.type='ipd'
), allergies as (
  select p.allergy_status,exists(select from patient.patient_allergies a
    where a.patient_id=p.id and a.status='active') as details from patient.patients p
), findings(issue,category,measure,affected) as (
  select 'D01','review','invoice numbers outside the short format',count(*)
    from finance.invoices where display_number !~ '^INV-[0-9]{6,19}$'
  union all select 'D01','review','receipt numbers outside the short format',count(*)
    from finance.payments where display_number !~ '^RCPT-[0-9]{6,19}$'
  union all select 'D02','review','path columns in the staff document view',count(*)
    from information_schema.columns where table_schema='common' and table_name='document_board'
    and column_name in ('file_path','storage_path','object_path')
  union all select 'D03','review','linked reports missing a release or upload timestamp',count(*)
    from common.patient_documents d join laboratory.lab_results r on r.id=d.lab_result_id
    where r.released_at is null or d.uploaded_at is null
  union all select 'D03','inventory','report released and file uploaded on different Karachi days',count(*)
    from common.patient_documents d join laboratory.lab_results r on r.id=d.lab_result_id
    where (r.released_at at time zone 'Asia/Karachi')::date<>(d.uploaded_at at time zone 'Asia/Karachi')::date
  union all select 'D04','review','completed visits without signed treating note or exception',count(*)
    from documentation where not signed and not exception
  union all select 'D04','inventory','completed visits with documented exception',count(*)
    from documentation where exception
  union all select 'D05','review','follow-up dispositions without a linked request',count(*)
    from patient.encounters e where e.disposition='follow_up' and not exists(
      select from patient.follow_up_requests f where f.encounter_id=e.id)
  union all select 'D05','inventory','pending or deferred follow-up requests',count(*)
    from patient.follow_up_requests where status in ('pending','deferred')
  union all select 'D06','inventory','admissions awaiting placement',count(distinct id)
    from placements where visit_status='admitted' and bed_status is null
  union all select 'D06','inventory','placed or ended stays with unread admission notices',count(distinct id)
    from placements where unread and (bed_status is not null or visit_status<>'admitted')
  union all select 'D07','review','reservations without current ward nurse coverage',count(distinct id)
    from placements where visit_status='admitted' and bed_status='reserved' and not covered
  union all select 'D07','review','occupied stays without current ward nurse coverage',count(distinct id)
    from placements where visit_status='admitted' and bed_status='occupied' and not covered
  union all select 'D08','review','result values without reference text',count(*)
    from laboratory.lab_result_values where nullif(btrim(reference_range),'') is null
  union all select 'D09','inventory','active procedure definitions in active clinical departments',count(*)
    from hospital.services s join hospital.departments d on d.id=s.department_id
    where s.status='active' and s.type='procedure' and d.status='active' and d.department_type='clinical'
  union all select 'D09','inventory','completed procedures awaiting a charge',count(*)
    from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id
    where o.order_type='procedure' and i.status='completed'
      and not exists(select from finance.invoice_items l where l.order_item_id=i.id and l.active_claim)
  union all select 'D10','review','reported allergies awaiting detail',count(*)
    from allergies where allergy_status='known' and not details
  union all select 'D10','review','active details without a positive flag',count(*)
    from allergies where allergy_status is distinct from 'known' and details
  union all select 'D11','review','scheduled appointments past their end time',count(*)
    from patient.appointments where status='scheduled' and end_at<=now()
)
select issue,category,measure,affected from findings order by issue,measure;
commit;
