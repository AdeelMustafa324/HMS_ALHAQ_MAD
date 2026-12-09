begin;
insert into auth.users(id) values('10000000-0000-4000-8000-000000000001');
insert into public.staff_profiles(id,username,full_name,role) values
('10000000-0000-4000-8000-000000000001','test_reception','Synthetic reception','receptionist');
insert into public.rooms(id,room_number,room_type) values ('20000000-0000-4000-8000-000000000001','R-TEST','general');
insert into public.beds(id,room_id,bed_number) values ('30000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','Q-1');
set local role authenticated;
set local request.jwt.claim.sub='10000000-0000-4000-8000-000000000001';
do $$
declare details jsonb:='{"full_name":"Queue test","guardian_name":"Test","guardian_relation":"father","gender":"other","city":"Test","address":"Test"}';
  opd jsonb; adm jsonb;
begin
  opd:=public.register_patient_encounter('test-today-queue-key',details,'opd','Test',null,null);
  if not(public.active_reception_queue() @> jsonb_build_array(jsonb_build_object('id',opd->>'encounter_id','patient_name','Queue test')))
    then raise exception 'Active visit missing'; end if;
  update public.encounters set started_at=now()-interval '1 day' where id=(opd->>'encounter_id')::uuid;
  if public.active_reception_queue() @> jsonb_build_array(jsonb_build_object('id',opd->>'encounter_id'))
    then raise exception 'Historic visit still visible'; end if;
  adm:=public.register_patient_encounter('test-cancel-admission',details,'inpatient','Test',null,'30000000-0000-4000-8000-000000000001');
  update public.admissions set status='cancelled' where encounter_id=(adm->>'encounter_id')::uuid;
  if not exists(select from public.admissions where encounter_id=(adm->>'encounter_id')::uuid and
    cancelled_at is not null and discharged_at is null and closed_by=auth.uid())
    or not exists(select from public.beds where bed_number='Q-1' and status='available')
    or not exists(select from public.encounters where id=(adm->>'encounter_id')::uuid and status='cancelled' and completed_at is not null)
    or exists(select from public.invoices where encounter_id=(adm->>'encounter_id')::uuid)
    then raise exception 'Cancellation history, bed release or billing incorrect'; end if;
end;
$$;
rollback;
