// Run from the Flutter project root. All records are fictional and in memory.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {installLocalSchema} from '../../../../scripts/local_database.mjs';

const db = await PGlite.create();
const department_id = randomUUID(), ids = {};
const rows = async (sql, ...args) => (await db.query(sql, args)).rows;
const first = async (...args) => (await rows(...args))[0];
async function as(user) {
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [ids[user]]);
}
const commands = (user, schema) => async (action, data, request_id = randomUUID()) => {
  await as(user);
  const result = await first('select '+schema+'.hms_command($1,$2::jsonb) as value',
    action, {...data, request_id});
  return result.value.id;
};
const desk = commands('desk','patient'), doctor = commands('doctor','patient');
const care = commands('doctor','clinical'), setup = commands('admin','hospital');
const assign = commands('head','patient');
const register = () => desk('register_patient',{full_name:'Fictional Verification Case'});
const visit = patient_id => desk('create_encounter',{patient_id,department_id,doctor_id:ids.doctor,type:'opd'});
const board = id => first('select * from patient.encounter_board where id=$1',id);
async function admit() {
  const id = await visit(await register());
  await doctor('call',{id});
  await doctor('start_consultation',{id});
  const note = await care('save_note',{encounter_id:id,note_type:'consultation',content:'Synthetic fixture'});
  await care('sign_note',{id:note});
  return doctor('approve_admission',{id,expected_ward_type:'general',admission_urgency:'urgent',reason:'Fixture'});
}
async function metrics() {
  await db.exec('reset role');
  const results = await db.exec(await readFile('docs/FINDINGS_RECHECK.sql','utf8'));
  const data = results.find(r=>r.rows.length===19).rows;
  assert.equal(new Set(data.map(r=>r.issue)).size,11);
  return Object.fromEntries(data.map(r=>[r.measure,Number(r.affected)]));
}
try {
  await installLocalSchema(db);
  await db.exec('begin');
  await db.query("insert into hospital.departments(id,code,name,status) values($1,'MED','Medicine','active')",[department_id]);
  for(const [key,role] of Object.entries({desk:'receptionist',otherDesk:'receptionist',lab:'lab',reviewer:'lab',cashier:'billing',doctor:'doctor',admin:'admin',
    second:'doctor',head:'head_nurse',nurse:'nurse',relief:'nurse'})){
    const id=ids[key]=randomUUID();
    await db.query('insert into auth.users(id) values($1)',[id]);
    await db.query("insert into security.profiles(id,username,full_name,roles,department_id,status) values($1,$2,$2,$3,$4,'active')",
      [id,key.toLowerCase(),[role],department_id]);
    if(role==='doctor') await db.query("insert into security.doctors(id,registration_number,specialization,availability_status) values($1,$2,'Medicine','available')",[id,'REG-'+key]);
  }
  await db.exec('commit');
  const service = await setup('save_service',{department_id,type:'consultation',code:'OPD',name:'Consultation',price:100,status:'active'});
  async function booking(patient, minutes) {
    await db.exec('reset role');
    return (await first(`insert into patient.appointments(patient_id,doctor_id,service_id,scheduled_at,end_at,status,booked_by)
      select $1,$2,$3,t,t+interval '10 minutes','scheduled',$4 from
      (select (date_trunc('day',now() at time zone 'Asia/Karachi') at time zone 'Asia/Karachi')+$5*interval '1 minute' t) z returning id`,
      patient,ids.doctor,service,ids.desk,minutes)).id;
  }
  const p = await register(), slot = await booking(p,100);
  const ticket = await desk('check_in',{id:slot});
  await desk('no_show',{id:ticket});
  const before = await board(ticket);
  const redirect = {id:ticket,doctor_id:ids.second,reason:'Fixture redirect'};
  await assert.rejects(()=>desk('reassign',redirect),/Recall/);
  const after = await board(ticket);
  for(const field of ['doctor_id','token_number','queue_status','status','appointment_id']) assert.equal(after[field],before[field]);
  await desk('recall',{id:ticket,reason:'Returned'});
  await desk('reassign',redirect);
  await as('second');
  const redirected = await board(ticket);
  assert.equal(redirected.queue_status,'waiting');
  assert.equal(redirected.doctor_id,ids.second);
  assert.ok(redirected.token_number>0);
  await as('otherDesk');
  const appt = await first('select * from patient.appointment_board where id=$1',slot);
  assert.equal(appt.status,'checked_in');
  assert.equal(appt.doctor_id,ids.doctor);
  assert.equal((await rows('select id from patient.encounters where patient_id=$1',p)).length,1);
  console.log('PASS F08 rejected redirect preserved ticket, recalled visit reached second doctor, original booking retained');
  await desk('no_show',{id:ticket});
  await desk('close_no_show',{id:ticket,reason:'No return'});
  const closed = await board(ticket);
  assert.equal(closed.queue_rank,2);
  assert.equal(closed.closure_reason,'No return');
  assert.equal((await first('select status from patient.appointments where id=$1',slot)).status,'no_show');
  assert.notEqual(await visit(p),ticket);
  console.log('PASS F12 closed booked no-show left the active queue and retained its reason and booking outcome');
  const absent = await register(), expired = await booking(absent,-90);
  const expiredCount = 'scheduled appointments past their end time';
  assert.equal((await metrics())[expiredCount],1);
  await desk('missed_appointment',{id:expired,reason:'Confirmed non-attendance'});
  assert.equal((await metrics())[expiredCount],0);
  assert.equal((await rows('select id from patient.encounters where patient_id=$1',absent)).length,0);
  for(const source of ['finance.invoices','finance.unbilled_charges']){
    assert.equal((await rows('select f.id from '+source+' f join patient.encounters e on e.id=f.encounter_id where e.patient_id=$1',absent)).length,0,source);
  }
  console.log('PASS F28/D11 confirmed missed booking cleared overdue count without a visit, invoice or charge');
  const person = await register(), encounter_id = await visit(person);
  const old = await board(encounter_id);
  const draft = await care('create_order',{encounter_id,priority:'routine',order_type:'nursing_task'});
  await care('add_order_item',{order_id:draft,instructions:'Synthetic task'});
  await desk('update_patient',{id:person,full_name:'Updated Synthetic Case',allergy_status:'unknown'});
  const reviewed_visit = {id:encounter_id,full_name:old.full_name,mr_number:old.mr_number};
  await assert.rejects(()=>care('sign_order',{id:draft,reviewed_visit}),/Patient details changed/);
  assert.equal((await first('select status from clinical.clinical_orders where id=$1',draft)).status,'draft');
  console.log('PASS F06 stale reviewed identity blocked, order remained a draft');
  try {
    await care('sign_order',{id:draft});
  } catch (error) {
    assert.match(error.message,/identity|patient details|review/i);
  }
  const afterOmission = (await first('select status from clinical.clinical_orders where id=$1',[draft])).status;
  assert.ok(['draft','signed'].includes(afterOmission));
  console.log(afterOmission==='signed'
    ? 'LIMIT F06 older client without reviewed_visit can still sign after name correction'
    : 'PASS F06 missing identity prevented signing');

  const cash = commands('cashier','finance');
  const exception = await visit(await register());
  await doctor('call',{id:exception});
  await doctor('start_consultation',{id:exception});
  await doctor('complete_visit',{id:exception,disposition:'refer',documentation_reason:'Training exception'});
  const invoice = await cash('create_invoice',{encounter_id:exception});
  await cash('add_consultation_charge',{id:invoice,service_id:service});
  const docs = await metrics();
  assert.equal(docs['completed visits with documented exception'],1);
  assert.equal(docs['completed visits without signed treating note or exception'],0);
  console.log('PASS F10/D04 documented exception counted separately and consultation fee added');

  const returning = await register(), source = await visit(returning);
  await doctor('call',{id:source});
  await doctor('start_consultation',{id:source});
  const consultation = await care('save_note',{encounter_id:source,note_type:'consultation',content:'Synthetic follow-up'});
  await care('sign_note',{id:consultation});
  await doctor('complete_visit',{id:source,disposition:'follow_up',requested_for:new Date(Date.now()+259200000).toISOString().slice(0,10)});
  await desk('book_appointment',{patient_id:returning,service_id:service,doctor_id:ids.doctor,
    scheduled_at:new Date(Date.now()+345600000).toISOString(),end_at:new Date(Date.now()+346800000).toISOString()});
  const follow = await first('select * from patient.follow_up_board where encounter_id=$1',source);
  assert.ok(follow.outstanding && !follow.appointment_id);
  assert.equal((await metrics())['pending or deferred follow-up requests'],1);
  console.log('PASS F17/D05 unrelated later booking left the linked return outstanding');

  const lab = commands('lab','laboratory'), reviewer = commands('reviewer','laboratory');
  const labDept = await setup('save_department',{name:'Training Lab',code:'LAB',department_type:'laboratory',status:'active'});
  const panel = await setup('save_service',{department_id:labDept,type:'lab',code:'EXM',name:'Synthetic panel',price:100,status:'active'});
  await lab('save_test_component',{id:panel,code:'TXT',name:'Text sample',reference_range:'Fixture text'});
  await lab('save_test_component',{id:panel,code:'NUM',name:'Numeric sample',unit:'units',low:1,high:100});
  await reviewer('approve_test_config',{id:panel});
  const order_id = await care('create_order',{encounter_id,order_type:'lab',priority:'urgent'});
  const item = await care('add_order_item',{order_id,service_id:panel,quantity:1});
  await care('sign_order',{id:order_id});
  const specimen_id = await lab('collect_specimen',{id:item,barcode:'QA-VER-0001',specimen_type:'Serum'});
  await lab('receive_specimen',{id:specimen_id});
  const result_id = await lab('save_result_draft',{specimen_id});
  await lab('save_result_value',{result_id,component_code:'TXT',value:'Example text'});
  await lab('save_result_value',{result_id,component_code:'NUM',value:'101'});
  const review = await first('select * from laboratory.review_snapshot where id=$1',result_id);
  assert.ok(review.complete && review.test_definition.approved);
  const numeric = review.test_definition.components.find(c=>c.code==='NUM');
  assert.deepEqual([numeric.low,numeric.high],[1,100]);
  const measured = review.components.find(c=>c.component_code==='NUM');
  assert.deepEqual([measured.reference_range,measured.flag],[null,'high']);
  assert.equal(review.components.find(c=>c.component_code==='TXT').reference_range,'Fixture text');
  await reviewer('verify_result',{id:result_id,review_revision:Number(review.review_revision)});
  await reviewer('release_result',{id:result_id});
  assert.equal((await metrics())['result values without reference text'],1);
  console.log('PASS D08 text and numeric results released, missing text counted despite approved numeric limits');

  async function unit(name,nurse_id) {
    const ward = {name,department_id,head_nurse_id:ids.head,status:'active'};
    const ward_id = await setup('save_ward',ward);
    await setup('set_nurse_ward',{ward_id,nurse_id,status:'active'});
    const room = {ward_id,room_number:name==='North'?'401':'402',category:'general',bed_capacity:2,daily_rate:200,status:'active'};
    const room_id = await setup('save_room',room);
    const bed = bed_number => setup('save_bed',{room_id,bed_number,operational_status:'available'});
    return {ward,ward_id,room,room_id,bed};
  }
  const a = await unit('North',ids.nurse), b = await unit('South',ids.relief);
  const original = await a.bed('401A'), taken = await b.bed('402A'), free = await b.bed('402C');
  const stay = await admit(), other = await admit();
  const place = (encounter_id,bed_id) => desk('allocate_bed',{encounter_id,bed_id});
  const alloc = await place(stay,original);
  const awaiting = 'admissions awaiting placement', noCover = 'reservations without current ward nurse coverage';
  const reserved = await metrics();
  assert.equal(reserved[awaiting],1);
  assert.equal(reserved[noCover],1);
  assert.equal(reserved['placed or ended stays with unread admission notices'],1);
  const reservedOnly = await place(other,taken);
  await desk('occupy_bed',{id:alloc});
  await assign('assign_nurse',{id:stay,nurse_id:ids.nurse,reason:'Training shift'});
  const task = async type=>{
    const id = await care('create_order',{encounter_id:stay,order_type:type,priority:'urgent'});
    const medication = type==='medication';
    const item = await care('add_order_item',{order_id:id,...(medication?
      {medication_name:'Synthetic',dose:'Training',frequency:'Once',route:'Training'}:{instructions:'Synthetic observation'})});
    if(medication){
      const due = new Date(Date.now()+600000).toISOString();
      await care('configure_schedule',{id:item,starts_at:due,ends_at:due,interval_minutes:60});
    }
    await care('sign_order',{id});
  };
  await task('nursing_task');
  await task('medication');
  async function visible(user) {
    await as(user);
    const work = [];
    for(const source of ['clinical.nursing_tasks','clinical.scheduled_doses']){
      const set = await rows('select id from '+source+' where encounter_id=$1',stay);
      assert.equal(set.length,1,source);
      work.push(set[0].id);
    }
    return work;
  }
  const initial = await visible('nurse');
  const transfer = bed_id => desk('transfer_bed',{id:alloc,bed_id,reason:'Fixture move'});
  await assert.rejects(()=>transfer(taken),/available|occupied|taken|reserved/i);
  assert.deepEqual(await visible('nurse'),initial);
  assert.equal((await board(stay)).bed_number,'401A');
  console.log('PASS F02 failed transfer preserved original nurse, bed, task and single dose IDs');
  await transfer(free);
  await as('head');
  const next = await board(stay);
  assert.equal(next.needs_nurse,true);
  assert.equal(next.nurse_id,null);
  assert.equal(next.bed_number,'402C');
  assert.equal((await metrics())['occupied stays without current ward nurse coverage'],1);
  await assign('assign_nurse',{id:stay,nurse_id:ids.relief,reason:'Receiving shift'});
  assert.deepEqual(await visible('relief'),initial);
  assert.equal((await metrics())['occupied stays without current ward nurse coverage'],0);
  console.log('PASS F14/D06/D07 two receptionists, distinct admission counts, roster change, receiving nurse sees same work');
  // Model historical cancelled reservations in the disposable fixture only.
  await db.exec('reset role');
  await db.query("update patient.bed_allocations set status='cancelled',end_at=now() where id=$1",[reservedOnly]);
  const afterCancel=await metrics();
  assert.equal(afterCancel[awaiting],1);
  assert.equal(afterCancel[noCover],0);
  assert.equal(afterCancel['placed or ended stays with unread admission notices'],1);
  console.log('PASS D06 historical cancelled reservation counted as awaiting placement exactly once');

  const pending = await admit();
  await setup('save_room',{...a.room,id:a.room_id,status:'inactive'});
  await assert.rejects(()=>place(pending,original),/unavailable|inactive|available|taken/i);
  await setup('save_room',{...a.room,id:a.room_id});
  await setup('save_ward',{...a.ward,id:a.ward_id,status:'inactive'});
  await assert.rejects(()=>place(pending,original),/unavailable|inactive|available|taken/i);
  assert.equal((await board(pending)).bed_status,null);
  console.log('PASS F15 direct allocation failed for inactive room and separately inactive ward');
  const flagged = await desk('register_patient',{full_name:'Allergy Fixture',allergy_status:'known'});
  const checkVisit = await visit(flagged);
  const missing = 'reported allergies awaiting detail', inverse = 'active details without a positive flag';
  assert.equal((await metrics())[missing],1);
  await as('doctor');
  assert.equal((await board(checkVisit)).allergy_pending,true);
  await care('record_allergy',{encounter_id:checkVisit,allergen:'Synthetic material',reaction:'Training reaction'});
  assert.equal((await metrics())[missing],0);
  await as('doctor');
  assert.equal((await board(checkVisit)).allergy_status,'known');
  await assert.rejects(()=>desk('update_patient',{id:flagged,full_name:'Allergy Fixture',allergy_status:'none_known'}),/clinical review/);
  console.log('PASS F31/D10 pending-to-known path and refusal to clear the warning through reception');
  // Direct seed for the opposite data-quality case, not a staff action.
  await db.exec('reset role');
  await db.query("update patient.patients set allergy_status='none_known' where id=$1",[flagged]);
  assert.equal((await metrics())[inverse],1);
  await as('doctor');
  const current=await board(checkVisit);
  assert.equal((await rows("select id from patient.patient_allergies where patient_id=$1 and status='active'",flagged)).length,1);
  console.log('D10 seeded conflicting history with one active detail. Doctor board:',JSON.stringify({
    allergy_status:current.allergy_status,allergy_review:current.allergy_review,allergy_pending:current.allergy_pending
  }));
} catch (err) {
  console.error(err.message,err.where??'',err.stack?.split('\n').slice(1,5).join('\n'));
  process.exitCode=1;
} finally {
  await db.close();
}
