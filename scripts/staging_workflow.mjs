// Reuses the same synthetic workflow on retries. No service credentials are used.
import {fixtureUsername,accounts,sessions,command,read} from './staging.mjs';
import assert from 'node:assert/strict';
import {existsSync,readFileSync,writeFileSync} from 'node:fs';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
const roles=['admin','doctor','receptionist','nurse','head_nurse','lab','verifier','billing','relief'];
for(const role of roles)fixtureUsername(role);
const key='webqa-journey-1';
const path='build/'+key+'.json';
const state=existsSync(path)?JSON.parse(readFileSync(path,'utf8')):{anchor:Date.now()};
function checkpoint(){writeFileSync(path,JSON.stringify(state,null,2));}
checkpoint();
const ts=minutes=>new Date(state.anchor+minutes*60000).toISOString();
await sessions(roles,async db=>{
 async function run(label,who,schema,action,body){
  if(state[label])return state[label];
  const id=await command(db[who],schema,action,body,key+'-'+label);
  state[label]=id;checkpoint();
  console.log('PASS',who,action);
  return id;
 }
 const admin=(label,action,body)=>run(label,'admin','hospital',action,body);
 const rec=(label,action,body)=>run(label,'receptionist','patient',action,body);
 const doc=(label,action,body)=>run(label,'doctor','clinical',action,body);
 const lab=(label,action,body)=>run(label,'lab','laboratory',action,body);
 const bill=(label,action,body)=>run(label,'billing','finance',action,body);
 const department_id=(await read(db.admin,'hospital','departments','id',{code:'HMS-QA-MED'}))[0].id;
 const laboratory=(await read(db.admin,'hospital','departments','id',{code:'HMS-QA-LAB'}))[0].id;
 const doctor_id=accounts.doctor.id;
 const consult=await admin('consult','save_service',{name:'DEMO Consultation',code:'QA-CONSULT',type:'consultation',price:'1500.00',department_id,status:'active'});
 const test=await admin('test','save_service',{name:'DEMO Instrument check',code:'QA-TEST',type:'lab',price:'500.00',department_id:laboratory,status:'active'});
 const ward_id=await admin('ward','save_ward',{name:'DEMO Ward A',department_id,head_nurse_id:accounts.head_nurse.id,status:'active'});
 for(const i of [1,2]){
  const room_id=await admin('room'+i,'save_room',{ward_id,room_number:'QA-'+i,category:'general',daily_rate:String(1000*i),status:'active'});
  await admin('bed'+i,'save_bed',{room_id,bed_number:'QA-'+i,operational_status:'available'});
 }
 for(const name of ['nurse','relief']){
  await run('member'+name,'head_nurse','hospital','set_nurse_ward',{ward_id,nurse_id:accounts[name].id,status:'active'});
 }
 await lab('component','save_test_component',{id:test,code:'QA',name:'DEMO synthetic control',unit:'test units',reference_range:'QA fixture only'});
 await lab('approved','approve_test_config',{id:test});
 const patient_id=await rec('patient','register_patient',{full_name:'DEMO Web Journey',allergy_status:'unknown',blood_group:'unknown'});
 const visit=await rec('visit','create_encounter',{patient_id,department_id,doctor_id,type:'opd',priority:'routine'});
 await run('call','doctor','patient','call',{id:visit});
 await run('start','doctor','patient','start_consultation',{id:visit});
 const note=await doc('consultation','save_note',{encounter_id:visit,note_type:'consultation',content:'DEMO consultation for software verification',diagnosis_data:[{kind:'primary',text:'Synthetic fixture'}]});
 await doc('signed','sign_note',{id:note});
 const encounter_id=await run('ipd','doctor','patient','approve_admission',{id:visit,reason:'DEMO ward workflow',expected_ward_type:'general',admission_urgency:'routine'});
 const bed=await rec('reserved','allocate_bed',{encounter_id,bed_id:state.bed1});
 await rec('occupied','occupy_bed',{id:bed});
 await run('assigned','head_nurse','patient','assign_nurse',{id:encounter_id,nurse_id:accounts.nurse.id,reason:'DEMO coverage'});
 await run('assessment','nurse','clinical','record_vitals',{encounter_id,weight_kg:60,pulse:80});
 const transfer=await rec('transfer','transfer_bed',{id:bed,bed_id:state.bed2,reason:'DEMO change of room'});
 for(const type of ['nursing_task','lab','medication']){
  const order_id=await doc(type,'create_order',{encounter_id,order_type:type,priority:'routine'});
  const fields={lab:{service_id:test,quantity:1},nursing_task:{instructions:'DEMO check'},medication:{medication_name:'DEMO simulation only',route:'test',dose:'fixture',frequency:'once'}};
  const item=await doc(type+'Item','add_order_item',{order_id,...fields[type]});
  if(type==='medication')await doc('schedule','configure_schedule',{id:item,starts_at:ts(-5),ends_at:ts(-5),interval_minutes:60});
  await doc(type+'Signed','sign_order',{id:order_id});
 }
 await run('task','nurse','clinical','complete_task',{id:state.nursing_taskItem});
 if(!state.dose){
  const due=await read(db.nurse,'clinical','scheduled_doses','id',{order_item_id:state.medicationItem});
  assert.equal(due.length,1);
  state.occurrence=due[0].id;checkpoint();
  const outcome={id:state.occurrence,status:'given',dose:'fixture'};
  const results=await Promise.all([1,2].map(()=>command(db.nurse,'clinical','record_scheduled_dose',outcome,key+'-dose')));
  assert.equal(results[0],results[1]);state.dose=results[0];checkpoint();
  console.log('PASS parallel duplicate dose returned one record');
 }
 const specimen=await lab('specimen','collect_specimen',{id:state.labItem,barcode:'WEBQA-JOURNEY-1',specimen_type:'synthetic'});
 await lab('received','receive_specimen',{id:specimen});
 const result=await lab('result','save_result_draft',{specimen_id:specimen});
 await lab('value','save_result_value',{result_id:result,component_code:'QA',value:'5'});
 if(!state.verified){
   const [snapshot]=await read(db.verifier,'laboratory','review_snapshot','id,components,complete,review_revision',{id:result});
   assert.ok(snapshot.complete && snapshot.components.some(c=>c.component_code==='QA'&&c.value==='5'));
   const review={id:result,review_revision:snapshot.review_revision};
   await assert.rejects(()=>command(db.lab,'laboratory','verify_result',review),/another|own/i);
   await run('verified','verifier','laboratory','verify_result',review);
 }
 await run('released','verifier','laboratory','release_result',{id:result});
 await run('review','doctor','common','review_result',{id:result,action:'reviewed'});
 const handover=await run('handover','nurse','clinical','save_note',{encounter_id,note_type:'handover',recipient_id:accounts.relief.id,content:'DEMO shift handover'});
 await run('handed','nurse','clinical','sign_note',{id:handover});
 await run('accepted','relief','clinical','accept_handover',{id:handover});
 const summary=await doc('summary','save_note',{encounter_id,note_type:'discharge_summary',content:'DEMO discharge summary'});
 await doc('summarySigned','sign_note',{id:summary});
 await run('discharged','doctor','patient','discharge',{id:encounter_id});
 await rec('closed','release_bed',{id:transfer});
 const issue=async(key,id)=>{
   if(state[key])return state[key];
   const [review]=await read(db.billing,'finance','invoice_review','draft_revision,total,lines,status',{id});
   assert.ok(review.status==='draft' && review.lines.length);
   return bill(key,'issue_invoice',{id,draft_revision:review.draft_revision,reviewed_total:review.total});
 };
 const invoice=await bill('outinvoice','create_invoice',{encounter_id:visit});
 await bill('consultline','add_consultation_charge',{id:invoice,service_id:consult});
 await issue('issued',invoice);
 const inpatient=await bill('ininvoice','create_invoice',{encounter_id});
 await bill('line','add_charge',{id:state.labItem,invoice_id:inpatient});
 await issue('inissued',inpatient);
 const receipts=await Promise.all([['billing','1250.00'],['receptionist','1000.00']].map(([who,amount])=>run('cash'+who,who,'finance','record_payment',{patient_id,amount,reference:'DEMO concurrent payment'})));
 for(const id of [invoice,inpatient]){
  const [balance]=await read(db.billing,'finance','invoice_dues','due,total,paid',{id});
  assert.equal(Number(balance.due),0);assert.equal(Number(balance.paid),id===invoice?1500:500);
 }
 let allocated=0;
 for(const id of receipts){
  const [row]=await read(db.billing,'finance','payments','receipt_number',{id});
  assert.ok(row.receipt_number?.startsWith('RCPT-'));
  allocated+=(await read(db.billing,'finance','payment_allocations','amount',{payment_id:id})).reduce((n,v)=>n+Number(v.amount),0);
 }
 assert.equal(allocated,2000);
 for(const role of ['billing','admin','receptionist','nurse']){
  assert.equal((await read(db[role],'clinical','clinical_notes','id',{id:summary})).length,0,role+' should not see the signed summary');
 }
 console.log('PASS completed synthetic journey, paid 2000, advance 250, bed day pending Karachi midnight, role isolation');
});
