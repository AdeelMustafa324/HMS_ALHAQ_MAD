// Two independent receptionist sessions, scoped to two specific synthetic patients.
import {fixtureUsername,sessions,accounts,read,signIn,logout,command} from './staging.mjs';
import {readFileSync,writeFileSync,existsSync} from 'node:fs';
import assert from 'node:assert/strict';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
const base=JSON.parse(readFileSync('build/webqa-journey-1.json'));
const path='build/webqa-race-1.json';
const state=existsSync(path)?JSON.parse(readFileSync(path)):{start:Math.ceil(Date.now()/3600000)*3600000+86400000};
function save(){writeFileSync(path,JSON.stringify(state,null,2));}
save();
const roles=['receptionist','doctor'];
for(const role of roles)fixtureUsername(role);
await sessions(roles,async ({receptionist,doctor})=>{
 const second=await signIn(accounts.receptionist);
 const desks=[receptionist,second];
 const run=async(label,db,action,payload,schema='patient')=>{
   if(!state[label]){
    state[label]=await command(db,schema,action,payload,'webqa-race-1-'+label);
    save();
   }
   return state[label];
 };
 const pair=async(fn)=>Promise.all([0,1].map(fn));
 async function race(label,fn,pattern){
   if(state[label]!==undefined)return state[label];
   const attempts=await Promise.allSettled([0,1].map(fn));
   const winners=attempts.filter(r=>r.status==='fulfilled');
   if(winners.length===0)throw attempts[0].reason;
   assert.equal(winners.length,1,'Expected a single winner');
   assert.match(attempts.find(r=>r.status==='rejected').reason.message,pattern);
   state[label]=attempts.indexOf(winners[0]);
   save();
   return state[label];
 }
 try{
   const patients=await pair(async i=>{
     const records=await read(receptionist,'patient','patients','id,mr_number',{full_name:['DEMO Web Journey','DEMO Browser Registration'][i]});
     assert.equal(records.length,1);
     return records[0].id;
   });
   assert.equal(patients[0],base.patient);
   const doctor_id=accounts.doctor.id;
   const [department]=await read(receptionist,'hospital','departments','id',{code:'HMS-QA-MED'});
   const appointment=await race('appointmentWinner',i=>run('slot'+i,i?second:doctor,'book_appointment',{
     patient_id:patients[i],doctor_id,service_id:base.consult,reason:'DEMO simultaneous booking',
     scheduled_at:new Date(state.start).toISOString(),end_at:new Date(state.start+1800000).toISOString()
   }),/overlapping/);
   await run('cancelSlot',receptionist,'cancel_appointment',{id:state['slot'+appointment]});
   console.log('PASS simultaneous doctor follow-up and desk appointment, one winner, cancellation');
   const visit=await pair(i=>run('visit'+i,desks[i],'create_encounter',{type:'opd',patient_id:patients[i],doctor_id,department_id:department.id,priority:'routine'}));
   const tokens=await pair(async i=>(await read(desks[i],'patient','encounters','token_number',{id:visit[i]}))[0].token_number);
   assert(tokens.every(t=>Number(t)>0)&&new Set(tokens).size===2);
   console.log('PASS distinct queue tokens');
   // A doctor can have only one active consultation. Serialize this preparation.
   const admissions=[];
   for(const i of [0,1]){
     const id=visit[i];
     await run('call'+i,doctor,'call',{id});
     await run('consult'+i,doctor,'start_consultation',{id});
     if(!state['admit'+i]){
       const draft=await run('assessment'+i,doctor,'save_note',{encounter_id:id,note_type:'consultation',content:'DEMO concurrency assessment'},'clinical');
       await run('assessmentSigned'+i,doctor,'sign_note',{id:draft},'clinical');
     }
     admissions.push(await run('admit'+i,doctor,'approve_admission',{id,reason:'DEMO concurrency fixture',expected_ward_type:'general',admission_urgency:'routine'}));
   }
   const bed=await race('bedWinner',i=>run('bed'+i,desks[i],'allocate_bed',{encounter_id:admissions[i],bed_id:base.bed1}),/taken|unavailable/);
   const allocation=state['bed'+bed];
   if(!state['discharge'+bed])await assert.rejects(()=>command(receptionist,'patient','release_bed',{id:allocation}),/discharge/);
   await pair(async i=>{
    const encounter_id=admissions[i];
    const id=await run('note'+i,doctor,'save_note',{encounter_id,note_type:'discharge_summary',content:'DEMO software check complete'},'clinical');
    await run('signed'+i,doctor,'sign_note',{id},'clinical');
    await run('discharge'+i,doctor,'discharge',{id:encounter_id});
   });
   await run('free',receptionist,'release_bed',{id:allocation});
   assert.equal((await read(receptionist,'patient','allocation_board','status',{id:allocation}))[0].status,'ended');
   console.log('PASS one bed winner, premature release denied, both admissions closed, bed released');
 }finally{await logout(second);}
});
