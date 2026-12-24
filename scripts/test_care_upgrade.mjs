// Persisted practice installations may contain work created before 118.
// Exercise an upgrade in memory without reading or writing an existing practice archive.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {installLocalSchema,upgradePractice} from './local_database.mjs';

const db=await PGlite.create();
const dept=randomUUID(),ids={};
const one=async(sql,params=[])=>(await db.query(sql,params)).rows[0];
const command=async(role,schema,action,payload)=>{
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[role]]);
  const {result}=await one('select '+schema+'.hms_command($1,$2::jsonb) as result',
    [action,{request_id:randomUUID(),...payload}]);
  return result.id;
};
const rec=(action,payload)=>command('receptionist','patient',action,payload);
const care=(action,payload)=>command('doctor','clinical',action,payload);
const doctor=(action,payload)=>command('doctor','patient',action,payload);
const start=patient_id=>rec('create_encounter',{department_id:dept,doctor_id:ids.doctor,patient_id,type:'opd'});
const examine=async id=>{
  await doctor('call',{id});
  await doctor('start_consultation',{id});
};
const admit=async id=>{
  await examine(id);
  return doctor('approve_admission',{id,expected_ward_type:'general',admission_urgency:'routine',reason:'Upgrade fixture'});
};
const inspect=async()=>{
  await db.exec('reset role');
  const checks=(await db.exec(await readFile('docs/CARE_UPGRADE_CHECK.sql','utf8'))).flatMap(r=>r.rows);
  assert.equal(checks.length,11);
  return checks.filter(r=>r.severity==='blocker'&&Number(r.affected)>0).map(r=>r.finding);
};
const rejectUpgrade=async block=>{
  const conflicts=await inspect();
  assert.deepEqual(conflicts,[block]);
  await assert.rejects(()=>upgradePractice(db),/Reconcile duplicate/);
  await db.exec('rollback');
  assert.equal((await one("select to_regclass('clinical.consultations') as installed")).installed,null);
  assert.deepEqual(await inspect(),conflicts);
};
try{
  // The original hosted order_items table put medication_name fifth. Reproduce
  // that layout in this disposable fixture. Fresh installs exercise it last.
  await installLocalSchema({exec:sql=>db.exec(sql.replace(
    /(create table if not exists clinical\.clinical_order_items \([\s\S]*?assigned_to uuid,)([\s\S]*?status text not null),\s*medication_name text/i,
    '$1\n  medication_name text,$2'
  ))},{through:117});
  const itemColumns=async()=> (await db.query(`select table_name,column_name,ordinal_position
    from information_schema.columns where table_schema='clinical'
    and table_name in ('nursing_tasks','item_board') and ordinal_position<=15
    order by table_name,ordinal_position`)).rows;
  const originalColumns=await itemColumns();
  assert.equal(originalColumns.length,30);
  assert.equal(originalColumns[4].column_name,'medication_name');
  assert.equal(originalColumns[19].column_name,'medication_name');
  await db.exec('begin');
  await db.query("insert into hospital.departments(id,code,name,status) values($1,'MED','Medicine','active')",[dept]);
  for(const name of ['admin','receptionist','doctor','consultant','nurse']){
    const role=name==='consultant'?'doctor':name,id=ids[name]=randomUUID();
    await db.query('insert into auth.users(id) values($1)',[id]);
    await db.query("insert into security.profiles(id,username,full_name,roles,department_id,status) values($1,$2,$2,$3,$4,'active')",[id,name,[role],dept]);
    if(role==='doctor')await db.query("insert into security.doctors(id,registration_number,specialization,availability_status) values($1,$2,'Medicine','available')",[id,'REG-'+name]);
  }
  await db.exec('commit');
  const patient=await rec('register_patient',{full_name:'Historical Example'});
  const first=await start(patient),duplicate=await start(patient);
  await rejectUpgrade('duplicate active outpatient tickets');
  // The test fixture explicitly clears its own conflict through the 117 commands.
  await rec('cancel_encounter',{id:duplicate,reason:'Fictional duplicate ticket'});
  await admit(first);
  const other=await admit(await start(patient));
  await rejectUpgrade('duplicate admitted stays');
  const summary=await care('save_note',{encounter_id:other,note_type:'discharge_summary',content:'Synthetic discharge'});
  await care('sign_note',{id:summary});
  await doctor('discharge',{id:other});
  const encounter_id=await start(await rec('register_patient',{full_name:'Second Historical Example'}));
  const vital=await command('nurse','clinical','record_vitals',{encounter_id,triage_priority:'red'});
  await command('nurse','clinical','correct_vitals',{id:vital,reason:'Incorrect record'});
  const request=await care('save_note',{encounter_id,note_type:'consult_request',recipient_id:ids.consultant,content:'Prior request'});
  await care('sign_note',{id:request});
  const order_id=await care('create_order',{encounter_id,order_type:'nursing_task',priority:'routine'});
  const scheduled_at=new Date(Date.now()+86400000).toISOString();
  await care('add_order_item',{order_id,instructions:'Sample task',scheduled_at});
  await care('sign_order',{id:order_id});
  const amendment={id:order_id,reason:'Reworded instructions'};
  const legacy=await care('amend_order',amendment);
  assert.deepEqual(await inspect(),[]);
  const before=await one('select count(*) patients,(select count(*) from patient.encounters) visits from patient.patients');
  // An unknown label must stop the conversion without renumbering a room or losing a bed.
  const ward_id=await command('admin','hospital','save_ward',{name:'Upgrade ward',department_id:dept,status:'active'});
  const original={ward_id,room_number:'B-5',category:'general',daily_rate:150,status:'active'};
  const room_id=await command('admin','hospital','save_room',original);
  const bed=await command('admin','hospital','save_bed',{room_id,bed_number:'B-5',operational_status:'available'});
  await db.exec('reset role');
  await assert.rejects(()=>upgradePractice(db),/Resolve nonnumeric/);
  await db.exec('rollback');
  const location=()=>one('select room_number,room_id,bed_number from hospital.rooms r join hospital.beds b on b.room_id=r.id where b.id=$1',[bed]);
  assert.deepEqual(await location(),{room_number:'B-5',room_id,bed_number:'B-5'});
  await command('admin','hospital','save_room',{...original,id:room_id,room_number:'505'});
  await db.exec('reset role');
  await upgradePractice(db);
  await upgradePractice(db);
  assert.deepEqual(await location(),{room_number:505,room_id,bed_number:'B-5'});
  assert.deepEqual(await itemColumns(),originalColumns);
  assert.deepEqual(await one('select count(*) patients,(select count(*) from patient.encounters) visits from patient.patients'),before);
  assert.equal((await one('select status from clinical.consultations where id=$1',[request])).status,'requested');
  assert.equal((await one('select triage_review from patient.encounters where id=$1',[encounter_id])).triage_review,true);
  await assert.rejects(()=>care('sign_order',{id:legacy}),/older draft/);
  await care('cancel_order',{id:legacy});
  const rebuilt=await care('amend_order',amendment);
  const item=await one('select previous_time,scheduled_at from clinical.item_board where order_id=$1',[rebuilt]);
  assert.equal(item.scheduled_at.toISOString(),scheduled_at);
  assert.deepEqual(item.scheduled_at,item.previous_time);
  assert.ok((await one("select to_regprocedure('patient.check_ward_assignment(jsonb)') is not null as installed")).installed);
  console.log('PASS upgrade from 117, conflict rollback, counts, repeat startup, consults, triage, ward guards and amendment recovery');
}catch(error){
  console.error('FAIL upgrade',error.message,error.where??'',error.stack?.split('\n').slice(1,4).join('\n'));
  process.exitCode=1;
}finally{await db.close()}
