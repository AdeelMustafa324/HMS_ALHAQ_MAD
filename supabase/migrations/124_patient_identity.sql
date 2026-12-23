-- F06, U01, U02, U14. Join the current authorized identity in the same
-- statement as the work. Search and ordinary reads use the same invoker views.
begin;
set local lock_timeout='5s';
select security.command_lock();

create function patient.visit_label(kind text, token integer, started timestamptz) returns text
language sql stable set search_path='' as $$
  select concat_ws(' · ',upper(kind),'Token '||token,
    to_char(started at time zone 'Asia/Karachi','DD Mon YYYY HH24:MI'));
$$;
revoke all on function patient.visit_label(text,integer,timestamptz) from public,anon;
grant execute on function patient.visit_label(text,integer,timestamptz) to authenticated,service_role;

create view clinical.note_board with(security_invoker=true) as
  select n.*,p.full_name,p.mr_number,patient.visit_label(e.type,e.token_number,e.started_at) as visit_label,
    a.full_name as author_name,recipient.full_name as recipient_name
  from clinical.clinical_notes n join patient.encounters e on e.id=n.encounter_id
  join patient.patients p on p.id=e.patient_id
  left join security.staff_directory a on a.id=n.author_id
  left join security.staff_directory recipient on recipient.id=n.recipient_id;
create view clinical.observation_board with(security_invoker=true) as
  select v.*,p.full_name,p.mr_number,patient.visit_label(e.type,e.token_number,e.started_at) as visit_label,
    staff.full_name as recorder_name
  from clinical.vital_signs v join patient.encounters e on e.id=v.encounter_id
  join patient.patients p on p.id=e.patient_id
  left join security.staff_directory staff on staff.id=v.recorded_by;
create or replace view clinical.order_directory with(security_invoker=true) as
  select o.*,concat_ws(' · ',p.full_name,p.mr_number,upper(e.type),'Token '||e.token_number,
      initcap(replace(o.order_type,'_',' ')),
      to_char(o.created_at at time zone 'Asia/Karachi','DD Mon HH24:MI:SS')) as display_name,
    p.full_name,p.mr_number,case o.priority when 'stat' then 0 when 'urgent' then 1 else 2 end as priority_rank,
    case when o.status in ('draft','signed','in_progress') then 0 else 1 end as work_rank,
    (select min(coalesce(s.starts_at,i.scheduled_at)) from clinical.clinical_order_items i
      left join clinical.medication_schedules s on s.order_item_id=i.id
      where i.order_id=o.id and i.status in ('pending','in_progress')) as scheduled_at,
    e.type,e.token_number,e.started_at,(o.status in ('signed','in_progress')) as active_order,
    patient.visit_label(e.type,e.token_number,e.started_at) as visit_label
  from clinical.clinical_orders o join patient.encounters e on e.id=o.encounter_id
    join patient.patients p on p.id=e.patient_id;
create or replace view clinical.draft_order_choices with(security_invoker=true) as
  select * from clinical.order_directory where status='draft' and ordered_by=auth.uid();

-- A document listing never carries an object path. Fetch the private row by
-- ID at open time. The release date belongs to the exact report version.
drop view common.document_board;
create view common.document_board with(security_invoker=true) as
  select d.id,d.encounter_id,d.order_item_id,d.lab_result_id,d.document_type,d.uploaded_at,
    case when d.lab_result_id is null then d.released_at else r.released_at end as released_at,
    p.mr_number,p.full_name,
    coalesce(nullif(r.test_name,''),initcap(replace(d.document_type,'_',' '))) as report_title,
    r.version_number,coalesce(u.full_name,'Staff account unavailable') as uploader_name,
    patient.visit_label(e.type,e.token_number,e.started_at) as visit_label
  from common.patient_documents d join patient.encounters e on e.id=d.encounter_id
  join patient.patients p on p.id=e.patient_id
  left join laboratory.review_snapshot r on r.id=d.lab_result_id and r.encounter_id=d.encounter_id
    and r.order_item_id=d.order_item_id
  left join security.staff_directory u on u.id=d.uploaded_by;

revoke all on clinical.note_board,clinical.observation_board,common.document_board from public,anon,authenticated;
grant select on clinical.note_board,clinical.observation_board,common.document_board to authenticated,service_role;

create or replace function security.search_records(p_schema text,p_table text,p_search text,p_offset integer default 0,p_filters jsonb default '{}')
returns setof jsonb language plpgsql security invoker set search_path='' as $$
 declare ordering text; fields text; source oid; aliases text:='false';
 begin
  if not security.is_ready() then raise exception 'An active staff session is required.' using errcode='42501';end if;
  if p_schema<>all(array['security','hospital','patient','clinical','laboratory','finance','common']) or length(p_search)>250 or p_offset<0 then raise exception 'Invalid search request.';end if;
  if p_search is null or p_offset is null or jsonb_typeof(p_filters) is distinct from 'object'
     then raise exception 'Invalid search request.'; end if;
  -- Older clients may still request the base chart names.
  if p_schema='clinical' then
    p_table:=case p_table
      when 'clinical_orders' then 'order_directory'
      when 'clinical_notes' then 'note_board'
      when 'vital_signs' then 'observation_board'
      else p_table end;
  end if;
  select c.oid into source from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace
    where n.nspname=p_schema and c.relname=p_table and c.relkind in ('r','v');
  if source is null then raise exception 'Unknown record source.';end if;
  -- Identifiers are quoted catalog names. Only these staff-facing scalar
  -- values participate in matching. IDs, keys, paths and JSON are excluded.
  select string_agg(format('r.%I::text',a.attname),',' order by a.attnum) into fields
  from pg_catalog.pg_attribute a where a.attrelid=source and a.attnum>0 and not a.attisdropped
    and a.attname=any(array[
      'display_name','full_name','mr_number','visit_label','cnic','phone','gender','date_of_birth','token_number',
      'doctor_name','nurse_name','owner_name','uploader_name','author_name','recorder_name','recipient_name',
      'reviewer_name','requester_name','approver_name','booked_doctor','ward_name','room_number','bed_number',
      'department_name','department_type','location','occupancy','category','name','code','username','specialty',
      'service_name','test_name','component_name','barcode','version_number','report_title','document_type',
      'type','status','task_status','priority','order_type','queue_status','note_type','triage_priority','content',
      'instructions','medication_name','dose','route','frequency','duration','message','subject','description',
      'result_value','unit','flag','reference_range','allergen','reaction','severity','allergy_status','timing',
      'receipt_number','invoice_number','method','reference','amount','total','due','price','charge_date',
      'charge_type','source_type','reason','kind','action','scheduled_at','started_at','created_at','released_at',
      'recorded_at','paid_at','uploaded_at','issued_at','requested_for','appointment_date','admission_label',
      'disposition','task_state','booking','existing_fee','proposed_fee','label','title']);
  if fields is null then return; end if;
  if p_schema='finance' and p_table in ('invoice_dues','outstanding_dues','line_board','receipt_board',
      'allocation_board','approval_board','draft_choices') then
    if exists(select from pg_catalog.pg_attribute where attrelid=source and attname='invoice_number' and not attisdropped) then
      aliases:='exists(select from finance.invoices f where f.id=r.'||
        case when p_table in ('line_board','allocation_board','approval_board') then 'invoice_id' else 'id' end||
        ' and lower(f.invoice_number)=lower($2))';
    end if;
    if exists(select from pg_catalog.pg_attribute where attrelid=source and attname='receipt_number' and not attisdropped) then
      aliases:=aliases||' or exists(select from finance.payments f where f.id=r.'||
        case when p_table='receipt_board' then 'id' else 'payment_id' end||' and lower(f.receipt_number)=lower($2))';
    end if;
  end if;
  ordering:=case p_table when 'encounter_board' then 'r.queue_rank,r.priority_rank,r.queue_date desc nulls last,r.token_number nulls last,r.id'
    when 'appointment_board' then 'r.arrival_rank,r.scheduled_at,r.id'
    when 'bed_board' then 'r.ward_name,r.room_number,r.bed_number,r.id'
    when 'awaiting_bed' then 'r.placement_rank,r.approved_at,r.id'
    when 'bed_history' then 'r.start_at desc,r.id'
    when 'booking_impact' then 'r.scheduled_at,r.id'
    when 'follow_up_board' then 'r.follow_up_rank,r.requested_for,r.id'
    when 'consult_board' then 'r.work_rank,r.due_at nulls last,r.signed_at,r.id'
    when 'dose_review_board' then 'r.pending_review desc,r.scheduled_at,r.id'
    when 'order_directory' then 'r.work_rank,r.priority_rank,r.scheduled_at nulls last,r.created_at,r.id'
    when 'nursing_tasks' then 'r.priority_rank,r.scheduled_at nulls last,r.created_at,r.id'
    when 'pending_orders' then 'r.priority_rank,r.scheduled_at nulls last,r.created_at,r.id'
    when 'result_inbox' then 'r.released_at desc,r.id'
    when 'result_worklist' then 'r.work_rank,r.due_at nulls last,r.reviewed_at,r.id'
    when 'notification_board' then 'r.critical_pending desc,r.created_at desc,r.id'
    when 'payment_allocations' then 'r.payment_id,r.invoice_id'
    when 'encounter_timeline' then 'r.occurred_at desc,r.id'
    when 'scheduled_doses' then 'r.scheduled_at,r.id'
    when 'note_board' then 'r.created_at desc nulls last,r.id'
    when 'observation_board' then 'r.recorded_at desc nulls last,r.id'
    when 'medication_history' then 'r.scheduled_at desc nulls last,r.id'
    when 'document_board' then 'r.uploaded_at desc nulls last,r.id'
    when 'receipt_board' then 'r.paid_at desc nulls last,r.id'
    when 'approval_board' then 'r.requested_at desc nulls last,r.id'
    when 'procedure_board' then 'r.priority_rank,r.scheduled_at nulls last,r.created_at,r.id'
    when 'bed_reconciliation' then 'r.charge_date,r.id'
    when 'released_reports' then 'r.released_at desc nulls last,r.id'
    when 'results_to_review' then 'r.released_at desc nulls last,r.id'
    when 'notifications' then 'r.created_at desc nulls last,r.id'
    when 'payments' then 'r.paid_at desc,r.id'
    when 'audit_logs' then 'r.created_at desc,r.id'
    when 'staff_messages' then 'r.created_at desc,r.id' else 'r.id' end;
  return query execute format('select to_jsonb(r) from %I.%I r where to_jsonb(r) @> $1 and
    (exists(select from unnest(array[%s]) v where position(lower($2) in lower(v))>0) or %s)
    order by %s limit 50 offset $3',p_schema,p_table,fields,aliases,ordering)
    using p_filters,p_search,p_offset;
 end;
$$;

notify pgrst,'reload schema';
commit;
