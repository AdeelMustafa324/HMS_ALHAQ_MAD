-- Give pickers the context required to select a compatible visit, bed and clinician.
begin;
set local lock_timeout='5s';
create view patient.awaiting_bed with (security_invoker=true) as
 select e.* from patient.encounter_board e
 where e.type='ipd' and e.status='admitted' and e.approved_by is not null
 and not exists(select 1 from patient.bed_allocations a where a.encounter_id=e.id
   and a.end_at is null and a.status in ('reserved','occupied'));
create view patient.bed_choices with (security_invoker=true) as
 select a.*,w.department_id from patient.available_beds a
 join hospital.beds b on b.id=a.id join hospital.rooms r on r.id=b.room_id
 join hospital.wards w on w.id=r.ward_id;
create view patient.bed_history with (security_invoker=true) as
 select a.*,e.status as encounter_status,e.department_id,e.mr_number
 from patient.allocation_board a join patient.encounter_board e on e.id=a.encounter_id;
create view patient.appointment_board with (security_invoker=true) as
 select a.*,p.mr_number,p.full_name,h.name as service_name
 from patient.appointments a left join patient.patients p on p.id=a.patient_id
 left join hospital.services h on h.id=a.service_id;
create view patient.assignment_choices with (security_invoker=true) as
 select distinct m.nurse_id as id,e.id as encounter_id,n.full_name,n.department_id
 from patient.encounters e join patient.bed_allocations a on a.encounter_id=e.id
 join hospital.beds b on b.id=a.bed_id join hospital.rooms r on r.id=b.room_id
 join hospital.nurse_ward_memberships m on m.ward_id=r.ward_id
 join security.nurse_directory n on n.id=m.nurse_id and n.department_id=e.department_id
 where e.status='admitted' and a.end_at is null and a.status in ('occupied','reserved')
 and m.status='active' and e.nurse_id is distinct from n.id;
do $$ declare v regclass;begin
 foreach v in array array['patient.awaiting_bed','patient.bed_choices','patient.bed_history',
    'patient.appointment_board','patient.assignment_choices']::regclass[] loop
  execute format('revoke all on %s from public, anon, authenticated',v);
  execute format('grant select on %s to authenticated',v);
 end loop;
end$$;
notify pgrst,'reload schema';
commit;
