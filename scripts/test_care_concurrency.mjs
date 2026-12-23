import {billingRaces} from './billing_concurrency.mjs';
// Optional Windows acceptance test. Only a fresh temporary loopback instance is used.
// npm install --prefix build/qa-care-postgres --ignore-scripts @embedded-postgres/windows-x64@17.12.0-beta.19 pg@8
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';
import {createServer} from 'node:net';
import {resolve,join,dirname} from 'node:path';
import {mkdtemp,writeFile,unlink,rm} from 'node:fs/promises';
import {installLocalSchema} from './local_database.mjs';

const home=resolve('build/qa-care-postgres');
const {Client}=createRequire(join(home,'package.json'))('pg');
const bin=join(home,'node_modules/@embedded-postgres/windows-x64/native/bin');
const server=createServer();
await new Promise((ok,fail)=>server.once('error',fail).listen(0,'127.0.0.1',ok));
const port=server.address().port;
await new Promise(done=>server.close(done));
const tmp=await mkdtemp(join(home,'care-'));
const data=join(tmp,'cluster'),pw=join(tmp,'pw'),password=randomUUID(),clients=[];
const run=(exe,...args)=>execFileSync(join(bin,exe+'.exe'),args,{windowsHide:true,stdio:'ignore',timeout:60000});
let started=false;
try{
  await writeFile(pw,password+'\n');
  run('initdb','-D',data,'-U','postgres','--locale=C','--encoding=UTF8','--auth=scram-sha-256','--pwfile='+pw);
  await unlink(pw);
  run('pg_ctl','-D',data,'-l',join(tmp,'postgres.log'),'-o','-h 127.0.0.1 -p '+port,'-w','start');
  started=true;
  for(let i=0;i<3;i++){
    const c=new Client({host:'127.0.0.1',port,user:'postgres',database:'postgres',password,statement_timeout:15000});
    await c.connect();
    clients.push(c);
  }
  const [db,a,b]=clients;
  await installLocalSchema({exec:sql=>db.query(sql)});
  const dept=randomUUID(),staff={};
  await db.query('begin');
  await db.query("insert into hospital.departments(id,name,code,status) values($1,'Medicine','MED','active')",[dept]);
  const roles={a:'receptionist',b:'receptionist',dr:'doctor',other:'doctor',admin:'admin',nurse:'nurse',
    relief:'nurse',author:'lab',verifier:'lab',bill:'billing',cashier:'billing',reviewer:'billing'};
  for(const [key,role] of Object.entries(roles)){
    const id=staff[key]=randomUUID();
    await db.query('insert into auth.users(id) values($1)',[id]);
    await db.query("insert into security.profiles(id,username,full_name,department_id,status,roles) values($1,$2,$2,$3,'active',$4)",[id,'team'+key,dept,[role]]);
    if(role==='doctor')await db.query("insert into security.doctors(id,registration_number,specialization,availability_status) values($1,$2,'Medicine','available')",[id,'TEST-'+key]);
  }
  await db.query('commit');
  for(const client of [a,b])await client.query('set role authenticated');
  const act=async (client,key,schema,name,data)=>{
    await client.query("select set_config('request.jwt.claim.sub',$1,false)",[staff[key]]);
    return (await client.query('select '+schema+'.hms_command($1,$2::jsonb) as result',[name,{...data,request_id:randomUUID()}])).rows[0].result;
  };
  const cmd=async(...args)=>(await act(a,...args)).id;
  const race=async (left,right)=>{
    await a.query('begin');
    const first=await left();
    const waiting=right().then(value=>({value}),error=>({error}));
    // Prove overlap at the actual command mutex before releasing the winning transaction.
    for(let i=0;i<100;i++){
      const lock=await db.query("select 1 from pg_locks where pid=$1 and locktype='advisory' and not granted",[b.processID]);
      if(lock.rowCount)break;
      if(i===99)throw Error('Second connection did not reach the command lock');
      await db.query('select pg_sleep(0.01)');
    }
    await a.query('commit');
    return [first,await waiting];
  };
  const register=()=>cmd('a','patient','register_patient',{full_name:'Concurrency Fixture'});
  const walkIn=(patient_id,doctor_id)=>({department_id:dept,patient_id,doctor_id,type:'opd'});
  const p=await register();
  const [ticket,duplicate]=await race(
    ()=>act(a,'a','patient','create_encounter',walkIn(p,staff.dr)),
    ()=>act(b,'b','patient','create_encounter',walkIn(p,staff.dr)));
  assert.deepEqual(duplicate.value,{id:ticket.id,existing_ticket:true});
  console.log('PASS two desks return one ticket');
  const prepare=async (who,encounter_id)=>{
    for(const action of ['call','start_consultation'])await cmd(who,'patient',action,{id:encounter_id});
    const note=await cmd(who,'clinical','save_note',{encounter_id,note_type:'consultation',content:'Synthetic consultation'});
    await cmd(who,'clinical','sign_note',{id:note});
  };
  const second=await cmd('b','patient','create_encounter',walkIn(p,staff.other));
  await prepare('dr',ticket.id);
  await prepare('other',second);
  const admit=(c,key,id)=>act(c,key,'patient','approve_admission',{id,reason:'Training',admission_urgency:'routine',expected_ward_type:'general'});
  const [stay,blocked]=await race(()=>admit(a,'dr',ticket.id),()=>admit(b,'other',second));
  assert.match(blocked.error.message,/already exists/);
  assert.equal((await db.query("select id from patient.encounters where patient_id=$1 and status='admitted'",[p])).rowCount,1);
  assert.equal((await db.query('select status from patient.encounters where id=$1',[second])).rows[0].status,'open');
  console.log('PASS concurrent admissions leave the second consultation open');
  const setup=(kind,data)=>cmd('admin','hospital','save_'+kind,{...data,status:'active'});
  const ward_id=await setup('ward',{department_id:dept,name:'Test Ward'});
  const room_id=await setup('room',{ward_id,room_number:'15',category:'general',daily_rate:100});
  const bed=bed_number=>setup('bed',{room_id,bed_number,operational_status:'available'});
  const left=await bed('A'),right=await bed('B');
  const reserve=(c,key,bed_id)=>act(c,key,'patient','allocate_bed',{encounter_id:stay.id,bed_id});
  const [,lost]=await race(()=>reserve(a,'a',left),()=>reserve(b,'b',right));
  assert.match(lost.error.message,/active bed/);
  assert.equal((await db.query('select id from patient.bed_allocations where end_at is null')).rowCount,1);
  console.log('PASS competing claims leave one active bed');

  // The second doctor's consultation is still open. Save clinical work while another
  // tab attempts to close it. The losing tab must recheck after it obtains the lock.
  const endVisit=()=>act(b,'other','patient','complete_visit',{id:second,disposition:'completed'});
  const [draft,closing]=await race(
    ()=>act(a,'other','clinical','create_order',{encounter_id:second,order_type:'medication',priority:'urgent'}),
    endVisit);
  assert.match(closing.error.message,/Unfinished orders/);
  assert.equal((await db.query('select status from patient.encounters where id=$1',[second])).rows[0].status,'open');
  console.log('PASS concurrent order entry prevents premature visit completion');
  const item=await cmd('other','clinical','add_order_item',{order_id:draft.id,medication_name:'Training',
    dose:'Fictional',frequency:'Once',route:'Example'});
  const when=new Date(Date.now()-3600000).toISOString();
  await cmd('other','clinical','configure_schedule',{id:item,starts_at:when,ends_at:when,interval_minutes:60});
  await cmd('other','clinical','sign_order',{id:draft.id});
  const [assignment,otherClaim]=await race(
    ()=>act(a,'nurse','patient','accept_nursing_work',{id:second}),
    ()=>act(b,'relief','patient','accept_nursing_work',{id:second}));
  assert.equal(assignment.id,second);
  assert.match(otherClaim.error.message,/no longer available/);
  assert.equal((await db.query('select nurse_id from patient.encounters where id=$1',[second])).rows[0].nurse_id,staff.nurse);
  console.log('PASS two nurses cannot take the same outpatient assignment');
  const due=(await a.query('select id from clinical.scheduled_doses where order_item_id=$1',[item])).rows[0];
  const original=await cmd('nurse','clinical','record_scheduled_dose',{id:due.id,status:'held',reason:'Practice'});
  const [,pendingReview]=await race(
    ()=>act(a,'nurse','clinical','correct_medication_outcome',{id:original,reason:'Wrong selection'}),
    endVisit);
  assert.match(pendingReview.error.message,/medication history review/);
  console.log('PASS a concurrent correction blocks closure until review');
  const resolveDose=(client,outcome)=>act(client,'other','clinical','reconcile_dose',{id:original,outcome,reason:'Verified in practice'});
  const [,secondReview]=await race(()=>resolveDose(a,'refused'),()=>resolveDose(b,'missed'));
  assert.match(secondReview.error.message,/pending medication review/);
  assert.deepEqual((await db.query('select outcome from clinical.dose_resolutions where id=$1',[original])).rows,[{outcome:'refused'}]);
  assert.equal((await db.query('select id from clinical.medication_administrations where order_item_id=$1',[item])).rowCount,1);
  assert.equal((await endVisit()).id,second);
  console.log('PASS conflicting retrospective outcomes leave one resolution and one original administration');

  const labDepartment=await setup('department',{name:'Training Lab',code:'LAB',department_type:'laboratory'});
  const service_id=await setup('service',{department_id:labDepartment,type:'lab',code:'SYN',name:'Synthetic panel',price:100});
  const lab=(name,data)=>cmd('author','laboratory',name,data);
  await lab('save_test_component',{id:service_id,code:'TRAIN',name:'Training component',unit:'units',critical_low:90});
  await cmd('verifier','laboratory','approve_test_config',{id:service_id});
  const visit=await cmd('a','patient','create_encounter',walkIn(await register(),staff.dr));
  const order_id=await cmd('dr','clinical','create_order',{encounter_id:visit,order_type:'lab',priority:'urgent'});
  const orderItem=await cmd('dr','clinical','add_order_item',{order_id,service_id,quantity:1});
  await cmd('dr','clinical','sign_order',{id:order_id});
  const specimen_id=await lab('collect_specimen',{id:orderItem,barcode:'FIXTURE',specimen_type:'Training'});
  await lab('receive_specimen',{id:specimen_id});
  const result_id=await lab('save_result_draft',{specimen_id});
  const edit=(c,value)=>act(c,'author','laboratory','save_result_value',{result_id,component_code:'TRAIN',value});
  const review=async()=>{
    await b.query("select set_config('request.jwt.claim.sub',$1,false)",[staff.verifier]);
    return (await b.query('select * from laboratory.review_snapshot where id=$1',[result_id])).rows[0];
  };
  const verify=(c,r)=>act(c,'verifier','laboratory','verify_result',{id:result_id,review_revision:Number(r.review_revision)});
  await edit(a,'246');
  const seen=await review();
  assert.equal(seen.components[0].value,'246');
  const [,stale]=await race(()=>edit(a,'81'),()=>verify(b,seen));
  assert.match(stale.error.message,/result changed/);
  const fresh=await review();
  assert.equal(fresh.components[0].value,'81');
  assert.equal(fresh.status,'draft');
  assert.equal(fresh.verified_by,null);
  assert.equal((await db.query('select id from common.notifications where lab_result_id=$1',[result_id])).rowCount,0);
  console.log('PASS an overlapping author edit invalidates the reviewed revision before verification');
  const [,lateEdit]=await race(()=>verify(a,fresh),()=>edit(b,'99'));
  assert.match(lateEdit.error.message,/draft result/);
  const confirmed=await review();
  assert.equal(confirmed.status,'verified');
  assert.equal(confirmed.components[0].value,'81');
  await cmd('verifier','laboratory','release_result',{id:result_id});
  console.log('PASS verification prevents a waiting edit from changing the released values');

  const doctor=(c,action,payload)=>act(c,'dr','common',action,payload);
  const [alert]=(await db.query("select id from common.notifications where user_id=$1 and lab_result_id=$2 and type='critical_result'",[staff.dr,result_id])).rows;
  const [,ack]=await race(()=>doctor(a,'mark_all_notifications_read',{}),()=>doctor(b,'acknowledge_notification',{id:alert.id}));
  assert.equal(ack.value?.id,alert.id,ack.error?.message);
  const counts=(await b.query('select * from common.notification_summary')).rows[0];
  assert.equal(Number(counts.critical),0);
  assert.equal((await b.query("select * from common.result_inbox where id=$1 and can_review",[result_id])).rowCount,1);
  console.log('PASS concurrent read and acknowledgment leave the report awaiting a clinical decision');
  const follow=c=>doctor(c,'review_result',{id:result_id,action:'follow_up',followup_owner_id:staff.dr,
    due_at:new Date(Date.now()+7200000).toISOString()});
  const [work,otherReview]=await race(()=>follow(a),()=>follow(b));
  assert.match(otherReview.error.message,/already reviewed/);
  assert.equal((await db.query('select id from common.notifications where review_id=$1',[work.id])).rowCount,1);
  const accept=c=>doctor(c,'accept_result_work',{id:work.id,revision:1});
  const [,oldRequest]=await race(()=>accept(a),()=>accept(b));
  assert.match(oldRequest.error.message,/request changed/);
  assert.equal((await b.query('select status from common.result_worklist where id=$1',[work.id])).rows[0].status,'accepted');
  console.log('PASS simultaneous review and acceptance create one work item, one notice and one acceptance');
  await billingRaces({db,a,b,staff,dept,register,walkIn,act,cmd,race,setup,prepare});
}finally{
  await Promise.allSettled(clients.map(c=>c.end()));
  if(started)run('pg_ctl','-D',data,'-m','fast','-w','stop');
  if(dirname(tmp)===home && tmp.startsWith(join(home,'care-')))await rm(tmp,{recursive:true,force:true,maxRetries:3});
}
