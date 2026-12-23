-- F04 and F19. Keep review decisions immutable and track the resulting work
-- separately. Run once after 121. Every command uses the existing command mutex.
begin;
set local lock_timeout='5s';
select security.command_lock();

create index diagnostic_review_lookup on common.diagnostic_reviews(lab_result_id,reviewed_by);
create table common.result_followups(
  id uuid primary key references common.diagnostic_reviews(id) on delete restrict,
  owner_id uuid references security.doctors(id) on delete restrict,
  due_at timestamptz, accepted_at timestamptz, finished_at timestamptz,
  status text not null check(status in ('needs_assignment','pending','accepted','completed','linked','closed')),
  repeat_item_id uuid unique references clinical.clinical_order_items(id) on delete restrict,
  decision_reason text, revision integer not null default 1 check(revision>0),
  updated_at timestamptz not null default now(),
  check((status='needs_assignment' and owner_id is null and due_at is null) or
        (status<>'needs_assignment' and owner_id is not null and due_at is not null and isfinite(due_at))),
  check((status in ('needs_assignment','pending'))=(accepted_at is null)),
  check((status in ('completed','linked','closed'))=(finished_at is not null)),
  check((status='linked')=(repeat_item_id is not null)),
  check(status not in ('completed','closed') or nullif(btrim(decision_reason),'') is not null)
);
create index result_owner_pending on common.result_followups(owner_id,due_at) where finished_at is null;
alter table common.result_followups enable row level security;
revoke all on common.result_followups from public,anon,authenticated;
grant select on common.result_followups to authenticated;
grant all on common.result_followups to service_role;
create policy staff_ready on common.result_followups as restrictive for all to authenticated
  using(security.is_ready()) with check(security.is_ready());
alter table common.notifications add column review_id uuid references common.diagnostic_reviews(id) on delete restrict;
create index notice_review on common.notifications(review_id) where review_id is not null;

-- A past review does not grant permanent access to the underlying chart.
alter policy hms_reviews_read on common.diagnostic_reviews using(
  security.has_role(array['doctor']) and exists(
    select from laboratory.lab_results r join clinical.clinical_order_items i on i.id=r.order_item_id
    join clinical.clinical_orders o on o.id=i.order_id
    where r.id=diagnostic_reviews.lab_result_id and security.can_clinical(o.encounter_id)));
create policy followup_read on common.result_followups for select to authenticated using(
  exists(select from common.diagnostic_reviews d where d.id=result_followups.id));

-- Only a doctor with an existing relationship to this encounter can own a
-- diagnostic decision. A consult must have been accepted. A notification for
-- ordinary follow-up never grants chart access.
create function common.result_owner_eligible(visit uuid,staff uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(
    select from patient.encounters e join security.profiles p on p.id=staff
    join security.doctors dr on dr.id=p.id join auth.users u on u.id=p.id
    where e.id=visit and p.status='active' and 'doctor'=any(p.roles)
      and coalesce(u.raw_app_meta_data->>'must_change_password','false')='false'
      and coalesce((u.raw_app_meta_data->>'one_time_password_expires_at')::timestamptz,'infinity')>now()
      and (e.doctor_id=staff or exists(
        select from clinical.clinical_notes n join clinical.consultations c on c.id=n.id
        where n.encounter_id=visit and n.recipient_id=staff and c.status in ('accepted','replied'))
        or exists(select from common.notifications n where n.user_id=staff
          and n.encounter_id=visit and n.type='critical_result' and n.superseded_at is null))
  )
$$;
create function common.result_owner_rows()
returns table(id uuid,encounter_id uuid,full_name text,display_name text)
language sql stable security definer set search_path='' as $$
  select p.id,e.id,p.full_name,
    p.full_name||case when e.doctor_id=p.id then ' · Treating doctor'
      when exists(select from clinical.consultations c join clinical.clinical_notes n on n.id=c.id
           where n.encounter_id=e.id and n.recipient_id=p.id and c.status in ('accepted','replied'))
      then ' · Consulting doctor' else ' · Critical result doctor' end
  from patient.encounters e join security.profiles p on 'doctor'=any(p.roles) and p.status='active'
  where security.has_role(array['doctor']) and security.can_clinical(e.id)
    and common.result_owner_eligible(e.id,p.id)
$$;
revoke all on function common.result_owner_rows() from public,anon;
grant execute on function common.result_owner_rows() to authenticated;
create view common.result_owner_choices with(security_invoker=true) as select * from common.result_owner_rows();

-- No reliable historical due dates or completion outcomes exist. Surface
-- prior decisions for assignment without inventing dates or marking work done.
insert into common.result_followups(id,status,updated_at)
  select id,'needs_assignment',reviewed_at from common.diagnostic_reviews
  where action in ('repeat_test','follow_up');
insert into common.notifications(user_id,encounter_id,lab_result_id,review_id,type,message,created_at)
  select distinct p.id,o.encounter_id,r.id,d.id,'result_followup',
    'Review a previous laboratory decision and assign the next action.',now()
  from common.result_followups f join common.diagnostic_reviews d on d.id=f.id
  join laboratory.lab_results r on r.id=d.lab_result_id
  join clinical.clinical_order_items i on i.id=r.order_item_id
  join clinical.clinical_orders o on o.id=i.order_id join patient.encounters e on e.id=o.encounter_id
  join security.profiles p on p.id in (e.doctor_id,d.reviewed_by)
  where common.result_owner_eligible(e.id,p.id);
create trigger hms_audit after insert or update or delete on common.result_followups
  for each row execute function security.audit_change();

create view common.result_worklist with(security_invoker=true) as
  select f.*,d.lab_result_id,d.reviewed_by,d.reviewed_at,d.action,
    r.full_name,r.mr_number,r.version_number,r.test_name,r.encounter_id,e.doctor_id,e.patient_id,i.service_id,
    reviewer.full_name as reviewer_name,owner.full_name as owner_name,
    f.finished_at is null as outstanding,coalesce(f.finished_at is null and f.due_at<now(),false) as overdue,
    case when f.finished_at is not null then 3 when f.owner_id is null then 0
      when f.owner_id=auth.uid() then 1 else 2 end as work_rank,
    (f.owner_id=auth.uid() and f.finished_at is null) as my_work,
    (auth.uid() in (d.reviewed_by,e.doctor_id) or f.owner_id is not distinct from auth.uid()) as may_assign
  from common.result_followups f join common.diagnostic_reviews d on d.id=f.id
  join laboratory.released_reports r on r.id=d.lab_result_id
  join clinical.clinical_order_items i on i.id=r.order_item_id
  join patient.encounters e on e.id=r.encounter_id
  left join security.staff_directory reviewer on reviewer.id=d.reviewed_by
  left join security.staff_directory owner on owner.id=f.owner_id;

-- The repeat may be ordered at a later visit. Match the original patient and
-- service, a new signed order, and the acting doctor's access to both visits.
create view common.repeat_order_choices with(security_invoker=true) as
  select i.id,w.id as review_id,o.encounter_id,
    concat_ws(' · ',w.test_name,w.mr_number,dr.full_name,upper(e.type),
      'Signed '||to_char(o.signed_at at time zone 'Asia/Karachi','DD Mon YYYY HH24:MI:SS')||' Karachi') as display_name
  from common.result_worklist w join patient.encounters e on e.patient_id=w.patient_id
  join clinical.clinical_orders o on o.encounter_id=e.id and o.order_type='lab'
  join clinical.clinical_order_items i on i.order_id=o.id and i.service_id=w.service_id
  join laboratory.lab_results r on r.id=w.lab_result_id
  join clinical.clinical_order_items original on original.id=r.order_item_id
  left join security.staff_directory dr on dr.id=o.ordered_by
  where w.owner_id=auth.uid() and w.action='repeat_test' and w.status='accepted'
    and security.can_clinical(e.id) and security.can_clinical(w.encounter_id)
    and o.status in ('signed','in_progress','completed') and i.status<>'cancelled'
    and o.signed_at>=w.reviewed_at and o.id<>original.order_id
    and not exists(select from common.result_followups other where other.repeat_item_id=i.id);

create view common.result_inbox with(security_invoker=true) as
  select r.*,mine.reviewed_at,mine.action,latest.current_version,
    case when mine.id is not null then 'reviewed' when latest.current_version=r.version_number
         then 'pending' else 'superseded' end as review_tab,
    (mine.id is null and latest.current_version=r.version_number) as can_review,
    exists(select from common.diagnostic_reviews d join common.result_followups f on f.id=d.id
      where d.lab_result_id=r.id and f.finished_at is null) as work_pending
  from laboratory.released_reports r
  left join lateral (select * from common.diagnostic_reviews d where d.lab_result_id=r.id
     and d.reviewed_by=auth.uid() order by d.reviewed_at desc,d.id limit 1) mine on true
  cross join lateral (select max(version_number) as current_version from laboratory.lab_results x
    where x.order_item_id=r.order_item_id and x.status in ('released','amended')) latest
  where security.has_role(array['doctor']) and security.can_clinical(r.encounter_id);

-- The original compatibility view stays pending-only. One authorized read
-- binds the opened version, values, decisions, and version-specific documents.
create view common.report_details with(security_invoker=true) as
  select s.*,coalesce(history.versions,'[]'::jsonb) as versions,
    coalesce(decisions.reviews,'[]'::jsonb) as reviews,coalesce(files.documents,'[]'::jsonb) as documents
  from laboratory.review_snapshot s
  cross join lateral(
    select jsonb_agg(jsonb_build_object('id',v.id,'version_number',v.version_number,
      'amendment_reason',v.amendment_reason,'released_at',v.released_at) order by v.version_number desc) versions
    from laboratory.lab_results v where v.order_item_id=s.order_item_id and v.status in ('released','amended')
  ) history
  cross join lateral(
    select jsonb_agg(jsonb_build_object('reviewer_name',staff.full_name,'reviewed_at',d.reviewed_at,
      'action',d.action,'owner_name',w.owner_name,'status',w.status,'due_at',w.due_at,
      'decision_reason',w.decision_reason,'finished_at',w.finished_at,'accepted_at',w.accepted_at)
      order by d.reviewed_at desc,d.id) reviews
    from common.diagnostic_reviews d left join security.staff_directory staff on staff.id=d.reviewed_by
    left join common.result_worklist w on w.id=d.id where d.lab_result_id=s.id
  ) decisions
  cross join lateral(
    select jsonb_agg(jsonb_build_object('id',d.id,'uploaded_at',d.uploaded_at,'document_type',d.document_type)
      order by d.uploaded_at desc,d.id) documents
    from common.patient_documents d where d.lab_result_id=s.id and d.encounter_id=s.encounter_id
  ) files
  where s.status in ('released','amended') and
    (security.can_clinical(s.encounter_id) or security.has_role(array['lab']));

create function common.review_decision(body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare report uuid:=(body->>'id')::uuid; visit uuid; owner uuid:=nullif(body->>'followup_owner_id','')::uuid;
  decision text:=security.required_text(body,'action'); due timestamptz; review uuid;
begin
  perform security.require_role(array['doctor']);
  select o.encounter_id into visit from laboratory.lab_results r
    join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id
    where r.id=report and r.status in ('released','amended') and security.can_clinical(o.encounter_id)
    for update of r;
  if not found then raise exception 'This report is outside your assignment.'; end if;
  if exists(select from laboratory.lab_results where previous_result_id=report and status in ('released','amended')) then
    raise exception 'An amendment was released. Open the latest version before recording a decision.';
  end if;
  if exists(select from common.diagnostic_reviews where lab_result_id=report and reviewed_by=auth.uid()) then
    raise exception 'You already reviewed this version. Open Reviewed for the saved decision.';
  end if;
  if decision in ('repeat_test','follow_up') then
    if not common.result_owner_eligible(visit,owner) then
      raise exception 'Choose an eligible doctor who can act on this visit. Refresh the owner list.';
    end if;
    due:=nullif(body->>'due_at','')::timestamptz;
    if due is null or not isfinite(due) or due<=now() then raise exception 'Choose a future due time for this request.'; end if;
    if exists(select from common.diagnostic_reviews d join common.result_followups f on f.id=d.id
        where d.lab_result_id=report and f.finished_at is null) then
      raise exception 'This report already has outstanding work. Review it in Result follow-up.';
    end if;
  elsif decision not in ('reviewed','no_action') or owner is not null or nullif(body->>'due_at','') is not null then
    raise exception 'Select a follow-up or repeat test to assign work.';
  end if;
  insert into common.diagnostic_reviews(lab_result_id,reviewed_by,action,reviewed_at,followup_owner_id)
    values(report,auth.uid(),decision,now(),owner) returning id into review;
  if owner is not null then
    insert into common.result_followups(id,owner_id,due_at,status) values(review,owner,due,'pending');
  end if;
  return review;
end $$;

create function common.notify_result_work() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.status='pending' then
    insert into common.notifications(user_id,encounter_id,lab_result_id,review_id,type,message,created_at)
      select new.owner_id,o.encounter_id,r.id,d.id,'result_followup',
        case when d.action='repeat_test' then 'A repeat test request needs your attention.'
             else 'A laboratory follow-up needs your attention.' end,now()
      from common.diagnostic_reviews d join laboratory.lab_results r on r.id=d.lab_result_id
      join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id
      where d.id=new.id;
  end if;
  return new;
end $$;
create trigger notify_result_work after insert or update of status on common.result_followups
  for each row execute function common.notify_result_work();

create function common.manage_result_work(step text,body jsonb) returns uuid
language plpgsql set search_path='' as $$
declare f common.result_followups; visit uuid; decision text; reviewer uuid; clinician uuid;
  actor uuid:=auth.uid(); replacement uuid; item uuid; due timestamptz; why text;
begin
  perform security.require_role(array['doctor']);
  select * into f from common.result_followups where id=(body->>'id')::uuid and finished_at is null for update;
  select o.encounter_id,d.action,d.reviewed_by,e.doctor_id into visit,decision,reviewer,clinician
    from common.diagnostic_reviews d join laboratory.lab_results r on r.id=d.lab_result_id
    join clinical.clinical_order_items i on i.id=r.order_item_id join clinical.clinical_orders o on o.id=i.order_id
    join patient.encounters e on e.id=o.encounter_id where d.id=f.id;
  if not found or not security.can_clinical(visit) or (body->>'revision')::int is distinct from f.revision then
    raise exception 'This request changed or is no longer available. Refresh Result follow-up.';
  end if;
  if step='assign_result_work' then
    if not (actor=reviewer or actor is not distinct from clinician or actor is not distinct from f.owner_id) then
      raise exception 'Only the reviewer, treating doctor or current owner may reassign this request.';
    end if;
    why:=security.required_text(body,'reason');
    replacement:=(body->>'followup_owner_id')::uuid;
    if not common.result_owner_eligible(visit,replacement) then raise exception 'Choose an eligible doctor for this visit.'; end if;
    due:=nullif(body->>'due_at','')::timestamptz;
    if due is null or not isfinite(due) or due<=now() then raise exception 'Choose a future due time for this request.'; end if;
    if f.owner_id=replacement then raise exception 'Select a different doctor to reassign this request.'; end if;
    update common.result_followups set status='pending',owner_id=replacement,due_at=due,
      accepted_at=null,revision=revision+1,updated_at=now() where id=f.id;
  elsif actor is distinct from f.owner_id or not common.result_owner_eligible(visit,actor) then
    raise exception 'Only the assigned doctor can act on this request.';
  elsif step='accept_result_work' and f.status='pending' then
    update common.result_followups set status='accepted',accepted_at=now(),revision=revision+1,updated_at=now() where id=f.id;
  elsif step='link_repeat_order' and f.status='accepted' and decision='repeat_test' then
    item:=(body->>'order_item_id')::uuid;
    if not exists(select from common.repeat_order_choices c where c.review_id=f.id and c.id=item) then
      raise exception 'Choose a new signed order for the same patient and test. Refresh the list.';
    end if;
    update common.result_followups set status='linked',repeat_item_id=item,finished_at=now(),
      revision=revision+1,updated_at=now() where id=f.id;
  elsif f.status='accepted' and ((step='complete_result_work' and decision='follow_up')
        or (step='close_repeat_request' and decision='repeat_test')) then
    why:=security.required_text(body,'reason');
    update common.result_followups set status=case when decision='repeat_test' then 'closed' else 'completed' end,
      decision_reason=why,finished_at=now(),revision=revision+1,updated_at=now() where id=f.id;
  else
    raise exception 'Check the request type and accept the work before resolving it.';
  end if;
  if why is not null then perform security.validate_input('reason',why); end if;
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,before_ids,after_ids)
    values(visit,actor,step,coalesce(why,case when step='link_repeat_order' then 'Signed repeat order linked' else 'Result work accepted' end),
      jsonb_build_object('review',f.id,'owner',f.owner_id,'status',f.status,'due',f.due_at),
      jsonb_build_object('owner',coalesce(replacement,f.owner_id),'item',item,'due',coalesce(due,f.due_at)));
  return f.id;
end $$;

-- New work commands have the same retry semantics as the existing dispatcher.
-- All other actions retain its field validators and permission checks.
create or replace function common.hms_command(p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare key text; fp text; prior jsonb; target uuid; saved jsonb;
begin
  if p_action not in ('review_result','assign_result_work','accept_result_work',
      'link_repeat_order','complete_result_work','close_repeat_request') or p_action is null then
    return security.execute_command('common',p_action,p_payload);
  end if;
  perform security.command_lock();
  perform security.require_role(array['doctor']);
  key:=security.required_text(p_payload,'request_id');
  fp:=md5('common'||p_action||p_payload::text);
  select changes into prior from security.audit_logs where user_id=auth.uid() and action='command' and record_key=key;
  if found then
    if prior->>'fingerprint' is distinct from fp then raise exception 'This retry differs from the saved request.'; end if;
    return prior->'result';
  end if;
  if p_action='review_result' then target:=common.review_decision(p_payload);
  else target:=common.manage_result_work(p_action,p_payload); end if;
  saved:=jsonb_build_object('id',target);
  insert into security.audit_logs(user_id,action,table_name,record_key,changes,created_at)
    values(auth.uid(),'command','common',key,jsonb_build_object('fingerprint',fp,'action',p_action,'result',saved),now());
  return saved;
end $$;
revoke all on function common.hms_command(text,jsonb) from public,anon;
grant execute on function common.hms_command(text,jsonb) to authenticated;

-- Keep unfinished work attached to someone who can still see the chart.
alter function security.staff_blockers(uuid) rename to staff_blockers_pre122;
create function security.staff_blockers(p_id uuid) returns text language sql stable security definer set search_path='' as $$
  select concat_ws('; ',nullif(security.staff_blockers_pre122(p_id),''),
    (select case when count(*)>0 then count(*)||' open laboratory follow-ups' end
       from common.result_followups where owner_id=p_id and finished_at is null))
$$;
create function common.guard_result_owner() returns trigger
language plpgsql security definer set search_path='' as $$
declare visit uuid; owner uuid;
begin
  if new.status in ('declined','closed','reassigned') and old.status in ('accepted','replied') then
    select encounter_id,recipient_id into visit,owner from clinical.clinical_notes where id=new.id;
    if exists(select from common.result_followups f join common.diagnostic_reviews d on d.id=f.id
      join laboratory.lab_results r on r.id=d.lab_result_id join clinical.clinical_order_items i on i.id=r.order_item_id
      join clinical.clinical_orders o on o.id=i.order_id
      where f.owner_id=owner and f.finished_at is null and o.encounter_id=visit)
      and not common.result_owner_eligible(visit,owner) then
      raise exception 'Reassign or finish the consultant’s laboratory follow-up before ending this consultation.';
    end if;
  end if;
  return new;
end $$;
create trigger guard_result_owner after update of status on clinical.consultations
  for each row execute function common.guard_result_owner();

create function common.reopen_stopped_repeat() returns trigger
language plpgsql security definer set search_path='' as $$
declare f common.result_followups; visit uuid; report uuid; eligible boolean;
begin
  select * into f from common.result_followups where repeat_item_id=new.id and status='linked' for update;
  if not found then return new; end if;
  select o.encounter_id,r.id into visit,report from common.diagnostic_reviews d
    join laboratory.lab_results r on r.id=d.lab_result_id join clinical.clinical_order_items i on i.id=r.order_item_id
    join clinical.clinical_orders o on o.id=i.order_id where d.id=f.id;
  eligible:=common.result_owner_eligible(visit,f.owner_id);
  update common.result_followups set repeat_item_id=null,accepted_at=null,finished_at=null,
    owner_id=case when eligible then owner_id end,due_at=case when eligible then due_at end,
    status=case when eligible then 'pending' else 'needs_assignment' end,
    revision=revision+1,updated_at=now() where id=f.id;
  if not eligible then
    insert into common.notifications(user_id,encounter_id,lab_result_id,review_id,type,message,created_at)
      select e.doctor_id,e.id,report,f.id,'result_followup','A repeat order stopped. Assign the request again.',now()
        from patient.encounters e where e.id=visit and common.result_owner_eligible(e.id,e.doctor_id);
  end if;
  insert into clinical.encounter_history(encounter_id,actor_id,action,reason,before_ids,after_ids)
    values(visit,auth.uid(),'reopen_repeat','The linked repeat order stopped.',
      jsonb_build_object('item',new.id),jsonb_build_object('review',f.id));
  return new;
end $$;
create trigger reopen_stopped_repeat after update of status on clinical.clinical_order_items
  for each row when(old.status is distinct from new.status and new.status='cancelled')
  execute function common.reopen_stopped_repeat();

revoke all on function common.result_owner_eligible(uuid,uuid),common.review_decision(jsonb),
  common.notify_result_work(),common.manage_result_work(text,jsonb),security.staff_blockers_pre122(uuid),
  security.staff_blockers(uuid),common.guard_result_owner(),common.reopen_stopped_repeat()
  from public,anon,authenticated;
revoke all on common.result_owner_choices,common.result_worklist,common.repeat_order_choices,
  common.result_inbox,common.report_details from public,anon,authenticated;
grant select on common.result_owner_choices,common.result_worklist,common.repeat_order_choices,
  common.result_inbox,common.report_details to authenticated;
notify pgrst,'reload schema';
commit;
