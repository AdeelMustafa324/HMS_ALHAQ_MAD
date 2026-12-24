// Synthetic transactions only. No Supabase endpoint, secrets or persistent patient data.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {installLocalSchema,upgradePractice} from './local_database.mjs';

const db=await PGlite.create();
const dept=randomUUID(), ids={};
const roles={admin:'admin',desk:'receptionist',otherDesk:'receptionist',doctor:'doctor',
  consultant:'doctor',other:'doctor',nurse:'nurse',relief:'nurse',head:'head_nurse',billing:'billing',lab:'lab'};
const rows=async (sql,args=[])=>(await db.query(sql,args)).rows;
const one=async (sql,args=[])=>(await rows(sql,args))[0];
const as=async key=>{
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[key]]);
};
const command=async (staff,schema,action,data={},request_id=randomUUID())=>{
  await as(staff);
  return (await one('select '+schema+'.hms_command($1,$2::jsonb) as result',[action,{...data,request_id}])).result;
};
const act=(user,schema)=>async (action,payload,request)=>(await command(user,schema,action,payload,request)).id;
const rec=act('desk','patient'),doctor=act('doctor','patient'),care=act('doctor','clinical'),
  nurse=act('nurse','clinical'),consult=act('consultant','clinical'),admin=act('admin','hospital');
const patient=()=>rec('register_patient',{full_name:'Training Patient'});
const walkIn=p=>({patient_id:p,department_id:dept,doctor_id:ids.doctor,type:'opd'});
const start=async(p)=>rec('create_encounter',walkIn(p??await patient()));
const call=async id=>{
  await doctor('call',{id});
  await doctor('start_consultation',{id});
};
const note=async (encounter_id,note_type='consultation',sign=true)=>{
  const id=await care('save_note',{encounter_id,note_type,content:'Synthetic assessment'});
  if(sign)await care('sign_note',{id});
  return id;
};
const assess=async p=>{
  const id=await start(p);
  await call(id);
  await note(id);
  return id;
};
const admit=id=>doctor('approve_admission',{id,expected_ward_type:'general',admission_urgency:'urgent',reason:'Training observation'});
const stamp=minutes=>new Date(Date.now()+minutes*60000).toISOString();
const order=async (encounter_id,type='nursing_task',scheduled_at=null)=>{
  const id=await care('create_order',{encounter_id,priority:'urgent',order_type:type});
  const item=await care('add_order_item',{order_id:id,...(type==='nursing_task'?
    {instructions:'Observe and document',scheduled_at}:
    {medication_name:'Training placebo',dose:'Simulation',frequency:'Once',route:'Training'})});
  if(type==='medication'){
    await assert.rejects(()=>care('sign_order',{id}),/schedule/);
    const time=scheduled_at??stamp(-60);
    await care('configure_schedule',{id:item,starts_at:time,ends_at:time,interval_minutes:60});
  }
  await care('sign_order',{id});
  return {id,item};
};
const status=async (table,id)=>(await one('select status from '+table+' where id=$1',[id])).status;
let count=0;
async function check(name,fn){
  try{await fn();console.log('PASS',++count,name);}
  catch(e){console.error('FAIL',name,e.message,e.where??'');throw e;}
}
try{
  await installLocalSchema(db);
  await upgradePractice(db);
  const fkReview=await db.exec(await readFile('docs/FOREIGN_KEY_REVIEW.sql','utf8'));
  assert.deepEqual(fkReview.find(r=>r.fields.some(f=>f.name==='finding')).rows,[]);
  await db.exec('begin');
  await db.query("insert into hospital.departments(id,code,name,status) values($1,'MED','Medicine','active')",[dept]);
  for(const [key,role] of Object.entries(roles)){
    const id=ids[key]=randomUUID();
    await db.query('insert into auth.users(id) values($1)',[id]);
    await db.query("insert into security.profiles(id,username,full_name,roles,department_id,status) values($1,$2,$2,$3,$4,'active')",[id,key.toLowerCase(),[role],dept]);
    if(role==='doctor')await db.query("insert into security.doctors(id,registration_number,specialization,availability_status) values($1,$2,'Medicine','available')",[id,'REG-'+key]);
  }
  await db.exec('commit');
  const service={department_id:dept,type:'consultation',code:'OPD',name:'Consultation',price:100,status:'active'};
  const service_id=await admin('save_service',service);
  const book=(p,t=14400,doctor_id=ids.doctor)=>({patient_id:p,doctor_id,service_id,scheduled_at:stamp(t),end_at:stamp(t+20)});
  // Bookings made on a previous day using local fixtures allow deterministic midnight tests.
  const today=async (p,minute=0)=>{
    await db.exec('reset role');
    return (await one(`insert into patient.appointments(patient_id,doctor_id,service_id,scheduled_at,end_at,status,booked_by)
      select $1,$2,$3,t,t+interval '10 minutes','scheduled',$4 from
      (select (date_trunc('day',now() at time zone 'Asia/Karachi') at time zone 'Asia/Karachi')+$5*interval '1 minute' t) z returning id`,
      [p,ids.doctor,service_id,ids.desk,minute])).id;
  };
  await check('U07/F09 · duplicate desks, retries, completion and emergency access',async()=>{
    const p=await patient(),p2=await patient();
    assert.notEqual(p,p2);
    const first=await rec('create_encounter',walkIn(p),'one-ticket');
    assert.equal(await rec('create_encounter',walkIn(p),'one-ticket'),first);
    const repeated=await command('otherDesk','patient','create_encounter',walkIn(p),'other-desk');
    assert.deepEqual(repeated,{id:first,existing_ticket:true});
    assert.deepEqual(await command('otherDesk','patient','create_encounter',walkIn(p),'other-desk'),repeated);
    await assert.rejects(()=>rec('create_encounter',walkIn(p2),'one-ticket'),/retry differs/);
    const appt=await today(p,60);
    assert.equal((await command('desk','patient','check_in',{id:appt})).existing_ticket,true);
    assert.equal(await status('patient.appointments',appt),'scheduled');
    assert.equal((await rows('select * from patient.encounters where patient_id=$1',[p])).length,1);
    assert.notEqual(await rec('create_encounter',{...walkIn(p),type:'emergency'}),first);
    await call(first);await note(first);
    await doctor('complete_visit',{id:first,disposition:'completed'});
    assert.notEqual(await start(p),first);
  });
  await check('F07/F08 · date boundaries, recall, booked doctor and current assignment',async()=>{
    const p=await patient(),future=await rec('book_appointment',book(p));
    for(const id of [future,await today(p,-10),await today(p,1440)]){
      await assert.rejects(()=>rec('check_in',{id}),/today/);
      assert.equal(await status('patient.appointments',id),'scheduled');
    }
    assert.equal((await rows('select * from patient.encounters where patient_id=$1',[p])).length,0);
    const a=await today(p),e=await rec('check_in',{id:a},'arrival');
    assert.equal(await rec('check_in',{id:a},'arrival'),e);
    const redirect={id:e,doctor_id:ids.consultant,reason:'Available clinic'};
    await rec('no_show',{id:e});
    await assert.rejects(()=>care('create_order',{encounter_id:e,order_type:'nursing_task',priority:'routine'}),/marked absent/);
    await assert.rejects(()=>nurse('record_vitals',{encounter_id:e,pulse:70}),/marked absent/);
    await assert.rejects(()=>note(e,'progress',false),/marked absent/);
    assert.equal((await one('select can_recall from patient.encounter_board where id=$1',[e])).can_recall,true);
    await assert.rejects(()=>rec('reassign',redirect),/Recall/);
    assert.equal(await status('patient.appointments',a),'no_show');
    await rec('recall',{id:e,reason:'Returned to desk'});
    await rec('reassign',redirect);
    const row=await one('select * from patient.appointment_board where id=$1',[a]);
    assert.equal(row.status,'checked_in');
    assert.equal(row.booked_doctor,'doctor');
    assert.equal(row.treating_doctor,'consultant');
  });
  await check('F12/F09 · close without recall, duplicate recall and redirect',async()=>{
    const p=await patient(),id=await start(p);
    await rec('no_show',{id});
    assert.equal((await one('select queue_rank from patient.encounter_board where id=$1',[id])).queue_rank,1);
    const next=await start(p);
    assert.equal((await command('desk','patient','recall',{id,reason:'Returned'})).id,next);
    const second=await rec('create_encounter',{...walkIn(p),doctor_id:ids.consultant});
    assert.equal((await command('desk','patient','reassign',{id:second,doctor_id:ids.doctor,reason:'Moved'})).id,next);
    await rec('close_no_show',{id,reason:'No return'});
    const closed=await one('select * from patient.encounter_board where id=$1',[id]);
    assert.equal(closed.status,'cancelled');
    assert.equal(closed.closure_reason,'No return');
    await assert.rejects(()=>rec('recall',{id,reason:'Too late'}),/unavailable/);
  });
  await check('F28 · invalidated service and doctor, schedule clash, stale edits, expired recovery',async()=>{
    const p=await patient(),id=await today(p,120);
    await as('admin');
    assert.ok((await rows('select id from patient.booking_impact where service_id=$1',[service_id])).length>0);
    await admin('update_service',{...service,id:service_id,status:'inactive'});
    await assert.rejects(()=>rec('check_in',{id}),/unavailable/);
    assert.equal((await one('select needs_review from patient.appointment_board where id=$1',[id])).needs_review,true);
    await admin('update_service',{...service,id:service_id});
    const availability=availability_status=>command('doctor','security','update_doctor',{id:ids.doctor,availability_status});
    await availability('unavailable');
    await assert.rejects(()=>rec('check_in',{id}),/unavailable/);
    const move={id,...book(p,15000,ids.consultant),reason:'Doctor unavailable'};
    await rec('book_appointment',book(await patient(),15000,ids.consultant));
    await assert.rejects(()=>rec('reschedule_appointment',move),/overlap/);
    assert.equal((await one('select revision from patient.appointments where id=$1',[id])).revision,0);
    await rec('reschedule_appointment',{...move,...book(p,15100,ids.consultant)});
    await assert.rejects(()=>rec('cancel_appointment',{id,revision:0}),/changed/);
    await assert.rejects(()=>rec('missed_appointment',{id,revision:1,reason:'Test'}),/ended/);
    await availability('available');
    const missed=await today(p,-120);
    await rec('missed_appointment',{id:missed,reason:'No arrival confirmed'});
    assert.equal(await status('patient.appointments',missed),'no_show');
  });
  await check('U13/F11 · unassigned emergency after triage, cancellation and redirect after care',async()=>{
    const p=await patient(), id=await act('nurse','patient')('create_encounter',{patient_id:p,department_id:dept,type:'emergency'});
    await nurse('record_vitals',{encounter_id:id,triage_priority:'red'});
    await as('desk');
    assert.equal((await one('select unassigned_emergency from patient.encounter_board where id=$1',[id])).unassigned_emergency,true);
    await assert.rejects(()=>rec('cancel_encounter',{id,reason:'Test'}),/Care has started/);
    await rec('reassign',{id,reason:'Initial assignment',doctor_id:ids.doctor,assignment_only:true});
    await assert.rejects(()=>rec('reassign',{id,reason:'Stale',doctor_id:ids.other,assignment_only:true}),/already been assigned/);
    await as('doctor');
    const assigned=await one('select * from patient.encounter_board where id=$1',[id]);
    assert.ok(assigned.token_number>0 && assigned.nurse_id===ids.nurse && !assigned.unassigned_emergency);
    assert.equal(assigned.priority,'emergency');
    const waiting=await start();
    const signed=await order(waiting);
    for(const action of ['cancel_encounter','reassign','no_show']){
      await assert.rejects(()=>rec(action,{id:waiting,doctor_id:ids.other,reason:'Test'}),/Care has started/);
    }
    const untouched=await start();
    await care('stop_order',{id:signed.id,reason:'Work stopped'});
    await assert.rejects(()=>rec('cancel_encounter',{id:waiting,reason:'Test'}),/Care has started/);
    await rec('cancel_encounter',{id:untouched,reason:'Duplicate registration'});
    assert.equal(await status('patient.encounters',untouched),'cancelled');
  });
  await check('F02/U10 · accepting outpatient work does not require invented observations',async()=>{
    const encounter_id=await start();
    const claim=role=>act(role,'patient')('accept_nursing_work',{id:encounter_id});
    await assert.rejects(()=>claim('nurse'),/no longer available/);
    const {item}=await order(encounter_id);
    const waiting=async()=>one('select * from patient.encounter_board where id=$1',[encounter_id]);
    await as('nurse');
    assert.equal((await waiting()).outpatient_work_pending,true);
    assert.equal((await rows('select id from clinical.nursing_tasks where id=$1',[item])).length,0);
    await assert.rejects(()=>claim('desk'),/authorized/);
    await db.exec('reset role');
    const elsewhere=await one("insert into hospital.departments(code,name,status) values('AWAY','Other department','active') returning id");
    await db.query('update security.profiles set department_id=$1 where id=$2',[elsewhere.id,ids.relief]);
    await as('relief');
    assert.equal((await one('select patient.outpatient_work_pending($1) pending',[encounter_id])).pending,false);
    await assert.rejects(()=>claim('relief'),/no longer available/);
    await db.exec('reset role');
    await db.query('update security.profiles set department_id=$1 where id=$2',[dept,ids.relief]);
    assert.equal(await claim('nurse'),encounter_id);
    assert.equal((await waiting()).outpatient_work_pending,false);
    await assert.rejects(()=>claim('relief'),/no longer available/);
    await as('nurse');
    assert.equal((await rows('select id from clinical.vital_signs where encounter_id=$1',[encounter_id])).length,0);
    assert.equal((await rows('select id from clinical.nursing_tasks where id=$1',[item])).length,1);
    await nurse('complete_task',{id:item});
    await call(encounter_id);
    await note(encounter_id);
    await doctor('complete_visit',{id:encounter_id,disposition:'completed'});
  });
  await check('U08 · switch between two active drafts without sharing items or schedules',async()=>{
    const visits=[await start(),await start()],drafts=[];
    for(const encounter_id of visits){
      drafts.push(await care('create_order',{encounter_id,order_type:'medication',priority:'routine'}));
    }
    for(const index of [1,0]){
      const id=drafts[index];
      const found=await one('select * from clinical.draft_order_choices where id=$1',[id]);
      assert.equal(found.encounter_id,visits[index]);
      assert.ok(found.mr_number && found.token_number);
      const item=await care('add_order_item',{order_id:id,medication_name:'Demo '+index,dose:'Test',frequency:'Once',route:'Test'});
      await assert.rejects(()=>care('sign_order',{id}),/schedule/);
      const when=stamp(30+index);
      await care('configure_schedule',{id:item,starts_at:when,ends_at:when,interval_minutes:30});
      const saved=await one('select * from clinical.item_board where order_id=$1',[id]);
      assert.equal(saved.encounter_id,visits[index]);
      assert.equal(saved.starts_at.toISOString(),when);
      assert.equal(saved.medication_name,'Demo '+index);
    }
    await care('sign_order',{id:drafts[1]});
    assert.equal(await status('clinical.clinical_orders',drafts[0]),'draft');
    await care('cancel_order',{id:drafts[0]});
    await care('stop_order',{id:drafts[1],reason:'End scenario'});
  });
  await check('F05 · triage correction in both directions, older and only assessment',async()=>{
    for(const [first,last,expected] of [['green','red','routine'],['red','green','emergency']]){
      const encounter_id=await start();
      const record=triage_priority=>nurse('record_vitals',{encounter_id,triage_priority});
      const a=await record(first),b=await record(last);
      const board=()=>one('select * from patient.encounter_board where id=$1',[encounter_id]);
      await nurse('correct_vitals',{id:b,reason:'Entered on wrong patient'});
      const row=await board();
      assert.equal(row.priority,expected);
      assert.equal(row.priority_rank,0);
      assert.equal(row.triage_review,first==='green');
      await nurse('correct_vitals',{id:a,reason:'Review previous chart'});
      assert.equal((await board()).triage_review,true);
      const older=await record('green');
      await record('red');
      await nurse('correct_vitals',{id:older,reason:'Incorrect observation'});
      assert.equal((await board()).priority,'emergency');
      assert.equal((await board()).triage_review,false);
    }
  });
  await check('F31 · reported allergy, clinical details and correction',async()=>{
    const p=await rec('register_patient',{full_name:'Example Patient',allergy_status:'known'});
    const encounter_id=await start(p);
    const banner=()=>one('select * from patient.encounter_board where id=$1',[encounter_id]);
    await as('doctor');assert.equal((await banner()).allergy_pending,true);
    await nurse('record_vitals',{encounter_id,pulse:70});
    assert.equal((await banner()).allergy_pending,true);
    await assert.rejects(()=>rec('update_patient',{id:p,full_name:'Example Patient',allergy_status:'none_known'}),/clinical review/);
    const id=await care('record_allergy',{encounter_id,allergen:'Synthetic material',reaction:'Training reaction'});
    assert.equal((await banner()).allergy_pending,false);
    await assert.rejects(()=>rec('update_patient',{id:p,full_name:'Example Patient',allergy_status:'unknown'}),/clinical review/);
    await care('correct_allergy',{id,reason:'Wrong chart'});
    assert.equal((await banner()).allergy_status,'unknown');
    assert.equal((await banner()).allergy_review,true);
    await assert.rejects(()=>rec('update_patient',{id:p,full_name:'Example Patient',allergy_status:'none_known'}),/clinical review/);
    await nurse('set_allergy_status',{encounter_id,allergy_status:'none_known'});
    assert.equal((await banner()).allergy_review,false);
  });
  await check('F10 · no note, unsigned note, late amendment and audited exception',async()=>{
    const id=await start();await call(id);
    const finish=()=>doctor('complete_visit',{id,disposition:'completed'});
    await assert.rejects(finish,/Sign your consultation/);
    assert.equal((await one('select kind from clinical.transition_review where encounter_id=$1',[id])).kind,'documentation');
    const draft=await note(id,'consultation',false);
    await assert.rejects(finish,/Unsigned/);
    await assert.rejects(()=>admit(id),/Unsigned/);
    assert.equal((await one('select owner_id from clinical.transition_review where encounter_id=$1',[id])).owner_id,ids.doctor);
    await care('sign_note',{id:draft});
    await finish();
    const correction=await care('amend_note',{id:draft,content:'Clarification',reason:'Supplemental detail'});
    await care('sign_note',{id:correction});
    const invoice=await act('billing','finance')('create_invoice',{encounter_id:id});
    const charge=await act('billing','finance')('add_consultation_charge',{id:invoice,service_id});
    assert.equal((await one('select invoice_id from finance.invoice_items where id=$1',[charge])).invoice_id,invoice);
    const exception=await start();await call(exception);
    await doctor('complete_visit',{id:exception,disposition:'refer',documentation_reason:'Training transfer exception'});
    assert.equal((await one("select action from clinical.encounter_history where encounter_id=$1",[exception])).action,'documentation_exception');
  });
  await check('F17 · failed slot, linked booking, cancellation recovery, deferral and external/declined',async()=>{
    for(const status of ['external','declined']){
      const id=await assess();
      const requested_for=stamp(1440*3).slice(0,10);
      await assert.rejects(()=>doctor('complete_visit',{id,disposition:'follow_up'}),/required/);
      await doctor('complete_visit',{id,disposition:'follow_up',requested_for});
      const follow=()=>one('select * from patient.follow_up_board where encounter_id=$1',[id]);
      const f=await follow();
      await as('billing');assert.equal(await follow(),undefined);
      const data={...book(await patient()),id:f.id};
      await assert.rejects(()=>rec('book_follow_up',data),/overlapping/);
      assert.equal((await follow()).status,'pending');
      const move={...data,scheduled_at:stamp(18000),end_at:stamp(18020)};
      await rec('book_follow_up',move);
      const saved=await follow();
      assert.equal(saved.outstanding,false);
      assert.equal((await one('select patient_id from patient.appointments where id=$1',[saved.appointment_id])).patient_id,f.patient_id);
      await assert.rejects(()=>rec('book_follow_up',move),/already resolved/);
      await rec('cancel_appointment',{id:saved.appointment_id});
      assert.equal((await follow()).outstanding,true);
      await rec('resolve_follow_up',{id:f.id,status:'deferred',requested_for,reason:'Call later'});
      await rec('resolve_follow_up',{id:f.id,status,reason:'Contacted patient'});
      assert.equal((await follow()).status,status);
      assert.equal((await follow()).appointment_id,null);
    }
  });
  await check('F17 · doctor books the linked return and the same request survives a missed visit',async()=>{
    const id=await assess();
    const requested_for=stamp(20000).slice(0,10);
    await doctor('complete_visit',{id,disposition:'follow_up',requested_for});
    const get=()=>one('select * from patient.follow_up_board where encounter_id=$1',[id]);
    const f=await get();
    const payload={id:f.id,...book(f.patient_id,20500)};
    await assert.rejects(()=>doctor('book_follow_up',{...payload,doctor_id:ids.other}),/your own/);
    await doctor('book_follow_up',payload,'doctor-return');
    await doctor('book_follow_up',payload,'doctor-return');
    const linked=await get();
    assert.equal(linked.status,'booked');
    await db.exec('reset role');
    await db.query("update patient.appointments set scheduled_at=now()-interval '3 days',end_at=now()-interval '3 days'+interval '30 minutes' where id=$1",[linked.appointment_id]);
    await rec('missed_appointment',{id:linked.appointment_id,reason:'Confirmed no arrival'});
    const again=await get();
    assert.equal(again.id,f.id);
    assert.ok(again.outstanding && !again.appointment_id);
  });
  await check('F18 · consult acceptance, signed reply, decline, restricted access, reassignment and closure',async()=>{
    const encounter_id=await assess();
    const request=async()=>{
      const id=await care('save_note',{encounter_id,note_type:'consult_request',recipient_id:ids.consultant,content:'Training review'});
      await care('sign_note',{id,due_at:stamp(30)});
      return id;
    };
    const id=await request();
    await as('other');
    assert.equal((await rows('select * from clinical.consult_board where id=$1',[id])).length,0);
    await assert.rejects(()=>act('other','clinical')('accept_consult',{id}),/unavailable/);
    await consult('accept_consult',{id});
    const blockers=async person=>{
      await db.exec('reset role');
      return (await one('select security.staff_blockers($1) reasons',[person])).reasons;
    };
    assert.match(await blockers(ids.consultant),/open consultation/);
    const free=await consult('save_note',{encounter_id,note_type:'progress',content:'Unrelated entry'});
    await assert.rejects(()=>care('close_consult',{id,reason:'Too early'}),/unfinished notes/);
    await consult('sign_note',{id:free});
    assert.equal(await status('clinical.consult_board',id),'accepted');
    await consult('reply_consult',{id,content:'Signed review'});
    await as('doctor');
    const c=await one('select * from clinical.consult_board where id=$1',[id]);
    assert.ok(c.accepted_at && c.replied_at && c.reply==='Signed review');
    assert.ok((await rows("select * from common.notifications where encounter_id=$1 and user_id=$2",[encounter_id,ids.doctor])).length>=2);
    await care('close_consult',{id,reason:'Reply reviewed'});
    const declined=await request();
    await consult('decline_consult',{id:declined,reason:'Unavailable'});
    assert.equal((await rows('select * from patient.encounters where id=$1',[encounter_id])).length,0);
    await care('reassign_consult',{id:declined,recipient_id:ids.other,reason:'Alternative consultant'});
    assert.doesNotMatch(await blockers(ids.consultant),/open consultation|consult grants/);
    assert.match(await blockers(ids.other),/open consultation/);
    await as('other');
    const remaining=await rows('select * from clinical.consult_board where encounter_id=$1',[encounter_id]);
    assert.equal(remaining.length,1);
    await care('close_consult',{id:remaining[0].id,reason:'Request withdrawn'});
    assert.doesNotMatch(await blockers(ids.other),/open consultation|consult grants/);
    await doctor('complete_visit',{id:encounter_id,disposition:'completed'});
  });
  const wardSetup={name:'Training ward',department_id:dept,head_nurse_id:ids.head,status:'active'};
  const ward_id=await admin('save_ward',wardSetup);
  const roomSetup={ward_id,room_number:'401',category:'private',bed_capacity:3,daily_rate:200,status:'active'};
  const room_id=await admin('save_room',roomSetup);
  const bed=bed_number=>admin('save_bed',{room_id,bed_number,operational_status:'available'});
  const first=await bed('401A'),second=await bed('401C');
  await admin('set_nurse_ward',{ward_id,nurse_id:ids.nurse,status:'active'});
  const reserve=(encounter_id,bed_id,placement_reason)=>rec('allocate_bed',{encounter_id,bed_id,placement_reason});
  await check('F29/F14/F15/U11 · single stay per patient, mismatches, heads, transfers, release and parent setup',async()=>{
    const p=await patient(),ipd=await admit(await assess(p));
    const source=await assess(p);
    await assert.rejects(()=>admit(source),/already exists/);
    assert.equal(await status('patient.encounters',source),'open');
    await as('desk');
    const a=await one('select * from patient.awaiting_bed where id=$1',[ipd]);
    assert.equal(a.admission_urgency,'urgent');assert.equal(a.expected_ward_type,'general');
    assert.ok(a.admission_reason);
    await assert.rejects(()=>reserve(ipd,first),/placement exception/);
    const id=await reserve(ipd,first,'Approved exception');
    const blocked=async()=>{
      await assert.rejects(()=>admin('save_room',{...roomSetup,id:room_id,status:'inactive'}),/release all/);
      await assert.rejects(()=>admin('save_ward',{...wardSetup,id:ward_id,status:'inactive'}),/release all/);
    };
    await blocked();
    await rec('occupy_bed',{id});await blocked();
    await as('head');
    const work=await one('select * from patient.encounter_board where id=$1',[ipd]);
    assert.ok(work.needs_nurse && work.bed_status==='occupied');
    assert.equal((await rows("select * from common.notifications where encounter_id=$1 and type='nurse_assignment'",[ipd])).length,2);
    const assign=act('head','patient'),request=randomUUID();
    const initial={id:ipd,nurse_id:ids.nurse,expected_nurse_id:null,reason:'Shift assignment'};
    await assign('assign_nurse',initial,request);
    assert.equal(await assign('assign_nurse',initial,request),ipd);
    await admin('set_nurse_ward',{ward_id,nurse_id:ids.relief,status:'active'});
    await assert.rejects(()=>assign('assign_nurse',{...initial,nurse_id:ids.relief}),/assignment changed/);
    assert.equal((await one('select nurse_id from patient.encounters where id=$1',[ipd])).nurse_id,ids.nurse);
    const draft=await nurse('save_note',{encounter_id:ipd,note_type:'nursing',content:'Training handover observation'});
    const reassign=()=>assign('assign_nurse',{id:ipd,nurse_id:ids.relief,expected_nurse_id:ids.nurse,reason:'Shift assignment'});
    await assert.rejects(reassign,/outgoing nurse/);
    await nurse('sign_note',{id:draft});
    await reassign();
    await assert.rejects(()=>reserve(ipd,second,'Other bed'),/active bed/);
    const transfer=await rec('transfer_bed',{id,bed_id:second,reason:'Training move',placement_reason:'Continued exception'});
    const board=await rows("select * from patient.bed_board where room_number='401' order by bed_number");
    assert.ok(board[0].can_allocate && !board[1].can_allocate);
    assert.match(board[0].display_name,/401A/);assert.match(board[1].display_name,/401C/);
    await note(ipd,'discharge_summary');
    await doctor('discharge',{id:ipd});
    await assert.rejects(()=>assign('assign_nurse',{...initial,expected_nurse_id:ids.relief}),/assignment changed/);
    await assert.rejects(()=>admit(source),/bed claim/);
    await rec('release_bed',{id:transfer});
    await admin('save_room',{...roomSetup,id:room_id,status:'inactive'});
    await admin('save_ward',{...wardSetup,id:ward_id,status:'inactive'});
    await as('desk');
    assert.equal((await rows('select * from patient.bed_choices where id=$1',[first])).length,0);
    await doctor('complete_visit',{id:source,disposition:'completed'});
  });
  await check('F14 · a ward without a head nurse alerts setup staff without naming a patient',async()=>{
    const unit=await admin('save_ward',{...wardSetup,name:'Unstaffed wing',head_nurse_id:null});
    const room=await admin('save_room',{...roomSetup,ward_id:unit,room_number:'700',category:'general'});
    const bed=await admin('save_bed',{room_id:room,bed_number:'700A',operational_status:'available'});
    const ipd=await admit(await assess());
    await as('desk');
    assert.equal((await one('select needs_ward_lead from patient.bed_choices where id=$1',[bed])).needs_ward_lead,true);
    await reserve(ipd,bed);
    await as('admin');
    const notice=await one("select * from common.notifications where user_id=$1 and type='nurse_assignment'",[ids.admin]);
    assert.equal(notice.encounter_id,null);
    assert.match(notice.message,/Unstaffed wing/);
    assert.doesNotMatch(notice.message,/Training Patient|MR-/);
    await admin('save_ward',{...wardSetup,id:unit,name:'Unstaffed wing'});
    await as('head');
    const awaiting=await one('select * from patient.encounter_board where id=$1',[ipd]);
    assert.equal(awaiting.needs_ward_lead,false);
    assert.equal(awaiting.needs_nurse,true);
  });
  await check('F02/U08 · no hidden work during admission, completion or discharge including future doses',async()=>{
    const id=await assess();
    const task=await order(id),med=await order(id,'medication',stamp(60*72));
    await assert.rejects(()=>admit(id),/Unfinished orders/);
    await assert.rejects(()=>doctor('complete_visit',{id,disposition:'completed'}),/Unfinished orders/);
    const review=await rows('select * from clinical.transition_review where encounter_id=$1',[id]);
    assert.equal(review.length,2);
    assert.match(review.find(row=>row.id===med.id).description,/1 outstanding.*next/);
    assert.equal((await rows('select * from clinical.nursing_tasks where encounter_id=$1',[id])).length,1);
    await care('stop_order',{id:task.id,reason:'Reviewed before transition'});
    await assert.rejects(()=>admit(id),/Unfinished orders/);
    await care('stop_order',{id:med.id,reason:'Explicit medication review'});
    const ipd=await admit(id);
    await note(ipd,'discharge_summary');
    const active=await order(ipd),dose=await order(ipd,'medication');
    await assert.rejects(()=>doctor('discharge',{id:ipd}),/Unfinished orders/);
    assert.equal((await rows('select * from clinical.scheduled_doses where encounter_id=$1',[ipd])).length,1);
    for(const ord of [active,dose])await care('stop_order',{id:ord.id,reason:'Reviewed at discharge'});
    await doctor('discharge',{id:ipd});
  });
  await check('F03 · one review after correction, no duplicate administration, history and retry',async()=>{
    const encounter_id=await start();
    await nurse('record_vitals',{encounter_id,pulse:70});
    const {id,item}=await order(encounter_id,'medication');
    await as('nurse');
    const occurrence=await one('select * from clinical.scheduled_doses where order_item_id=$1',[item]);
    const held={id:occurrence.id,status:'held',reason:'Training case'};
    const original=await nurse('record_scheduled_dose',held);
    await nurse('correct_medication_outcome',{id:original,reason:'Incorrect chart entry'});
    await assert.rejects(()=>nurse('record_scheduled_dose',held),/already|no longer/);
    assert.equal((await rows('select * from clinical.scheduled_doses where order_item_id=$1',[item])).length,0);
    const reviews=()=>rows('select * from clinical.dose_review_board where order_item_id=$1 and pending_review',[item]);
    assert.equal((await reviews()).length,1);
    const resolution={id:original,outcome:'refused',reason:'Verified original record'};
    await assert.rejects(()=>nurse('reconcile_dose',resolution),/authorized/);
    await assert.rejects(()=>act('other','clinical')('reconcile_dose',resolution),/assigned/);
    await assert.rejects(()=>care('reconcile_dose',{...resolution,outcome:'given'}),/required/);
    await care('reconcile_dose',resolution,'verify-dose');
    await care('reconcile_dose',resolution,'verify-dose');
    await assert.rejects(()=>care('reconcile_dose',resolution),/pending/);
    assert.equal((await reviews()).length,0);
    assert.equal(await status('clinical.clinical_order_items',item),'completed');
    assert.equal(await status('clinical.clinical_orders',id),'completed');
    assert.equal(await status('clinical.medication_administrations',original),'held');
    assert.equal((await one('select effective_outcome from clinical.dose_review_board where id=$1',[original])).effective_outcome,'refused');
  });
  await check('F03 · retrospective given outcome keeps original dose and time distinct',async()=>{
    const encounter_id=await start();
    await nurse('record_vitals',{encounter_id,pulse:72});
    const {item}=await order(encounter_id,'medication');
    await as('nurse');
    const due=await one('select * from clinical.scheduled_doses where order_item_id=$1',[item]);
    const id=await nurse('record_scheduled_dose',{id:due.id,status:'given',dose:'Original'});
    await nurse('correct_medication_outcome',{id,reason:'Transcription error'});
    const resolution={id,outcome:'given',dose:'Verified',reason:'Checked record'};
    await assert.rejects(()=>care('reconcile_dose',{...resolution,administered_at:stamp(60)}),/past/);
    const actual=stamp(-20);
    await care('reconcile_dose',{...resolution,administered_at:actual});
    await as('nurse');
    const history=await one('select * from clinical.medication_history where id=$1',[id]);
    assert.equal(history.dose,'Original');
    assert.equal(history.verified_dose,'Verified');
    assert.equal(history.verified_time.toISOString(),actual);
    assert.notEqual(history.administered_at.toISOString(),actual);
    assert.equal((await rows('select id from clinical.scheduled_doses where order_item_id=$1',[item])).length,0);
  });
  await check('F13 · preserve, edit, discard, sign, early completion and stale cancellation',async()=>{
    const encounter_id=await start();
    await nurse('record_vitals',{encounter_id,pulse:70});
    const startTime=stamp(1440),changed=stamp(1500);
    const {id,item}=await order(encounter_id,'nursing_task',startTime);
    const amend=()=>care('amend_order',{id,reason:'Instructions changed'});
    const discarded=await amend();
    await care('cancel_order',{id:discarded});
    assert.equal(await status('clinical.clinical_orders',id),'signed');
    const fresh=await amend();
    const getItem=()=>one('select * from clinical.item_board where order_id=$1',[fresh]);
    const copy=await getItem();
    assert.equal(copy.previous_item_id,item);
    assert.equal(copy.scheduled_at.toISOString(),startTime);
    await care('edit_order_item',{id:copy.id,instructions:'Updated task'});
    assert.equal((await getItem()).scheduled_at.toISOString(),startTime);
    await care('edit_order_item',{id:copy.id,instructions:'Updated task',scheduled_at:changed});
    await care('sign_order',{id:fresh});
    assert.equal((await getItem()).previous_time.toISOString(),startTime);
    assert.equal((await getItem()).scheduled_at.toISOString(),changed);
    await assert.rejects(()=>nurse('complete_task',{id:item}),/eligible|not found|longer|record/i);
    await assert.rejects(()=>nurse('complete_task',{id:copy.id}),/early/);
    await nurse('complete_task',{id:copy.id,reason:'Training timing exception'});
    assert.ok((await getItem()).performed_at < (await getItem()).scheduled_at);
    assert.equal((await one("select reason from clinical.encounter_history where encounter_id=$1 and action='early_task_completion'",[encounter_id])).reason,'Training timing exception');
  });
  await check('U10 · stable filtered pages across priority, time and ties',async()=>{
    const e=await start();
    await nurse('record_vitals',{encounter_id:e,pulse:70});
    await db.exec('reset role');
    await db.query(`with o as (
      insert into clinical.clinical_orders(encounter_id,ordered_by,order_type,priority,status,signed_at)
      select $1,$2,'nursing_task',(array['routine','stat','urgent'])[1+n%3],'signed',now() from generate_series(1,64) n returning id)
      insert into clinical.clinical_order_items(order_id,instructions,status,scheduled_at) select id,'TimingTest','pending',now() from o`,[e,ids.doctor]);
    await as('nurse');
    const first=await rows("select id,priority from clinical.nursing_tasks where encounter_id=$1 order by priority_rank,scheduled_at nulls last,created_at,id",[e]);
    const search=async offset=>(await rows("select * from security.search_records('clinical','nursing_tasks','TimingTest',$1,$2)",[offset,{encounter_id:e}])).map(x=>x.search_records.id);
    assert.equal(first[0].priority,'stat');
    assert.equal(first.at(-1).priority,'routine');
    assert.deepEqual([...await search(0),...await search(50)],first.map(x=>x.id));
    assert.equal(new Set(first.map(x=>x.id)).size,64);
  });
  await check('U10 · lab and doctor queues use identical ordering in ordinary and searched pages',async()=>{
    const e=await start();
    const laboratory=await admin('save_department',{name:'Training Laboratory',code:'LAB',status:'active',department_type:'laboratory'});
    const service=await admin('save_service',{name:'Training panel',department_id:laboratory,type:'lab',code:'TP',price:20,status:'active'});
    await db.exec('reset role');
    await db.query(`with orders as (
      insert into clinical.clinical_orders(encounter_id,ordered_by,order_type,priority,status,signed_at,created_at)
      select $1,$2,'lab',(array['routine','urgent','stat'])[1+n%3],'signed',now(),now()-interval '1 minute'*(n%7)
      from generate_series(1,66) n returning id,created_at)
      insert into clinical.clinical_order_items(order_id,service_id,status,scheduled_at)
      select id,$3,'pending',case when created_at<now() then created_at+interval '1 day' end from orders`,[e,ids.doctor,service]);
    for(const [role,schema,table] of [['lab','laboratory','pending_orders'],['doctor','clinical','order_directory']]){
      await as(role);
      const ordered=await rows('select * from '+schema+'.'+table+' where encounter_id=$1 order by priority_rank,scheduled_at nulls last,created_at,id',[e]);
      assert.equal(ordered.length,66);
      assert.equal(ordered[0].priority,'stat');
      assert.equal(ordered.at(-1).priority,'routine');
      assert.equal(ordered.at(-1).scheduled_at,null);
      const search=async offset=>(await rows("select * from security.search_records($1,$2,'Training Patient',$3,$4)",
        [schema,table,offset,{encounter_id:e}])).map(x=>x.search_records.id);
      assert.deepEqual([...await search(0),...await search(50)],ordered.map(x=>x.id));
    }
  });
  console.log('PASS all',count,'care workflow groups');
}finally{await db.close();}
