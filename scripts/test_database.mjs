import {reviewedInvoice} from './local_database.mjs';
import {verifyRestore} from './test_restore.mjs';
import {testOnboarding} from './test_onboarding.mjs';
import {testDuplicates} from './test_duplicates.mjs';
import {exportSchemaContract} from './export_schema_contract.mjs';
process.on('uncaughtException',e=>{console.error(e.message,e.where??'',e.stack?.split('\n').slice(1,3).join('\n'));process.exit(1);});
import {runRegressionTests} from './audit_database.mjs';
import {testCompletion} from './test_completion.mjs';

import {installLocalSchema,reviewedResult} from './local_database.mjs';
import assert from 'node:assert/strict';
import {PGlite} from '@electric-sql/pglite';
const db=await PGlite.create();
let serial=0;
const ids={};for(const [index,role] of ['admin','receptionist','doctor','nurse','head_nurse','lab','lab2','billing','nurse2'].entries())ids[role]=`10000000-0000-4000-8000-${String(index+1).padStart(12,'0')}`;
const dept='20000000-0000-4000-8000-000000000001';
async function as(role){await db.query(`select set_config('request.jwt.claim.sub',$1,false)`,[ids[role]]);}
async function command(role,schema,action,payload={},request){await as(role);const r=await db.query(`select ${schema}.hms_command($1,$2::jsonb) as result`,[action,JSON.stringify({...(action==='approve_admission'?{reason:'Synthetic admission',expected_ward_type:'general',admission_urgency:'routine'}:{}),request_id:request??`test-${++serial}`,...payload})]);return r.rows[0].result.id;}
async function rejects(role,schema,action,payload,pattern){await assert.rejects(()=>command(role,schema,action,payload),pattern);}
try{
 // The historical cleanup has a fixed pre-118 inventory. Exercise it at that revision.
 await installLocalSchema(db,{before118:testDuplicates});
 await db.exec('begin');
 await db.query(`insert into hospital.departments(id,name,code,status)values($1,'Test department','TEST','active')`,[dept]);
 for(const [role,id] of Object.entries(ids)){
  await db.query(`insert into auth.users(id)values($1)`,[id]);
  await db.query(`insert into security.profiles(id,username,full_name,roles,department_id,status)values($1,$2,$2,$3,$4,'active')`,[id,role,[role==='lab2'?'lab':role==='nurse2'?'nurse':role],dept]);
 }
 await db.query(`insert into security.doctors(id,specialization,registration_number,availability_status)values($1,'Test','TEST-1','available')`,[ids.doctor]);
 await db.exec('commit;set role authenticated');
 await rejects('admin','security','update_profile',{id:ids.nurse,full_name:'Test Nurse',roles:['nurse'],phone:'not-a-phone'},/mobile number/);
 await rejects('admin','security','update_profile',{id:ids.nurse,full_name:'Test Nurse',roles:['nurse','lab']},/allowed_roles/);
 for(const patch of [{full_name:'1234'},{full_name:'x'.repeat(161)},{gender:'invalid'},{address:'a'.repeat(1001)},{phone:123},{date_of_birth:'yesterday'}]){
   await rejects('receptionist','patient','register_patient',{full_name:'Test',...patch},/letter|maximum|gender|invalid/i);
 }
 await rejects('admin','hospital','save_department',{name:'Test',code:'?!!',status:'active'},/letter or digit/);
 await rejects('receptionist','patient','book_appointment',{scheduled_at:'2020-01-01T12:00:00Z',end_at:'2020-01-01T13:00:00Z'},/future/);
 await rejects('lab','laboratory','save_test_component',{code:'A',name:'Component',critical_low:8,high:5},/ordering/);
 await db.exec('reset role');
 for(const code of ['a'.repeat(33),'?123','ABC 123']){
   await assert.rejects(()=>db.query('update security.profiles set employee_code=$1 where id=$2',[code,ids.nurse]),/employee code/);
 }
 await db.exec('set role authenticated');
 console.log('PASS server checks for staff, patient, setup, appointment and lab inputs');
 await rejects('receptionist','patient','register_patient',{full_name:'Test',emergency_contact_name:'Qqqqqqq'},/repeated letters/);
 const patient=await command('receptionist','patient','register_patient',{full_name:'Synthetic test patient',allergy_status:'unknown',cnic:'1234567890123'},'register-once');
 assert.equal(patient,await command('receptionist','patient','register_patient',{full_name:'Synthetic test patient',allergy_status:'unknown',cnic:'1234567890123'},'register-once'));
 await rejects('receptionist','patient','register_patient',{full_name:'Duplicate',allergy_status:'unknown',cnic:'1234567890123'},/unique|duplicate/i);
 const visit=await command('receptionist','patient','create_encounter',{patient_id:patient,department_id:dept,doctor_id:ids.doctor,type:'opd',priority:'routine'});
 await rejects('admin','hospital','save_department',{id:dept,name:'Test department',code:'TEST',status:'inactive'},/open visits/);
 await command('doctor','patient','call',{id:visit});await command('doctor','patient','start_consultation',{id:visit});
 await rejects('nurse','patient','approve_admission',{id:visit},/unavailable|authorized|assignment/i);
 await rejects('doctor','clinical','save_note',{encounter_id:visit,note_type:'progress',content:'Test',diagnosis_data:[{kind:'primary',text:'x'.repeat(32000)}]},/diagnosis lines/);
 const note=await command('doctor','clinical','save_note',{encounter_id:visit,note_type:'consultation',content:'Synthetic note'});
 await command('doctor','clinical','sign_note',{id:note});
 await rejects('doctor','clinical','save_note',{id:note,encounter_id:visit,note_type:'consultation',content:'Change'},/draft|locked/i);
 const ipd=await command('doctor','patient','approve_admission',{id:visit});
 const ward=await command('admin','hospital','save_ward',{name:'Test ward',department_id:dept,head_nurse_id:ids.head_nurse,status:'active'});
 const room=await command('admin','hospital','save_room',{ward_id:ward,room_number:'1',category:'general',daily_rate:'100',status:'active'});
 await as('admin');
 assert.equal((await db.query('select bed_capacity from hospital.rooms where id=$1',[room])).rows[0].bed_capacity,4);
 const capWard=await command('admin','hospital','save_ward',{name:'Capacity test ward',department_id:dept,status:'active'});
 const roomInput={ward_id:capWard,room_number:2,category:'general',daily_rate:200,status:'active'};
 const setup=(action,body,request)=>command('admin','hospital',action,body,request);
 const invalid=(action,body,pattern)=>rejects('admin','hospital',action,body,pattern);
 for (const patch of [{room_number:'q'.repeat(20)},{category:'abc123'},{daily_rate:'111111111111'},{bed_capacity:0},{bed_capacity:51}])
   await invalid('save_room',{...roomInput,...patch},/room|rate|beds/);
 const target=await setup('save_room',{...roomInput,bed_capacity:2},'capacity-create');
 for(const room_number of ['A','QA-2','001','0','-1','1.2',' 1','',10000,0,-1,1.25,null]) {
   await invalid('save_room',{...roomInput,room_number},/room number/i);
   await invalid('save_room',{...roomInput,id:target,room_number},/room number/i);
 }
 await invalid('save_room',{...roomInput,room_number:'2'},/already in use/);
 assert.equal((await db.query('select room_number from hospital.rooms where id=$1',[target])).rows[0].room_number,2);
 const add=n=>({room_id:target,bed_number:n,operational_status:'available'});
 await invalid('save_bed',add('111111111111111111'),/bed number/);
 const firstBed=await setup('save_bed',add('A'));
 await invalid('save_bed',add('a'),/already in use/);
 const secondBed=await setup('save_bed',{...add('2'),operational_status:'maintenance'});
 await invalid('save_bed',add('3'),/Room full/);
 await setup('save_bed',{...add('A-1'),id:firstBed});
 await invalid('save_room',{...roomInput,id:target,bed_capacity:1},/reducing/);
 await setup('save_room',{...roomInput,id:target,bed_capacity:3});
 await setup('save_room',{...roomInput,bed_capacity:2},'capacity-create');
 await setup('save_bed',add('3'));
 await invalid('save_bed',add('4'),/Room full/);
 await setup('save_bed',{...add('2'),id:secondBed,operational_status:'maintenance'});
 console.log('PASS default capacity, full room, same-room edits, retries, rate, label and category guards');
 const bed=await command('admin','hospital','save_bed',{room_id:room,bed_number:'1',operational_status:'available'});
 await invalid('save_bed',{...add('4'),id:bed},/Room full/);
 await as('receptionist');
 assert.equal((await db.query('select id from patient.awaiting_bed where id=$1',[ipd])).rows.length,1);
 assert.equal((await db.query('select id from patient.bed_choices where id=$1 and department_id=$2',[bed,dept])).rows.length,1);
 const allocation=await command('receptionist','patient','allocate_bed',{encounter_id:ipd,bed_id:bed});
 await command('receptionist','patient','occupy_bed',{id:allocation});
 assert.equal((await db.query('select id from patient.awaiting_bed where id=$1',[ipd])).rows.length,0);
 assert.equal((await db.query('select encounter_status from patient.bed_history where id=$1',[allocation])).rows[0].encounter_status,'admitted');
 await rejects('receptionist','patient','allocate_bed',{encounter_id:ipd,bed_id:bed},/taken/i);
 await command('head_nurse','hospital','set_nurse_ward',{ward_id:ward,nurse_id:ids.nurse,status:'active'});
 await command('head_nurse','hospital','set_nurse_ward',{ward_id:ward,nurse_id:ids.nurse2,status:'active'});
 assert.equal((await db.query('select * from patient.assignment_choices where encounter_id=$1',[ipd])).rows.length,2);
 await command('head_nurse','patient','assign_nurse',{id:ipd,nurse_id:ids.nurse,reason:'Test assignment'});
 await rejects('nurse','clinical','record_vitals',{encounter_id:ipd,spo2:101},/100 percent/);
 for (const bp_diastolic of [80,120]) {
   await rejects('nurse','clinical','record_vitals',{encounter_id:ipd,bp_systolic:80,bp_diastolic},/systolic/i);
 }
 await rejects('nurse','clinical','record_vitals',{encounter_id:ipd,pain_score:11},/pain score/i);
 await command('nurse','clinical','record_vitals',{encounter_id:ipd,pain_score:10});
 await command('nurse','clinical','record_vitals',{encounter_id:ipd,pulse:80});
 const labDept=await command('admin','hospital','save_department',{name:'Synthetic Laboratory',code:'LAB',status:'active',department_type:'laboratory'});
 await rejects('receptionist','patient','create_encounter',{patient_id:patient,department_id:labDept,type:'emergency'},/clinical department/);
 await rejects('admin','hospital','save_ward',{name:'Test ward',department_id:labDept,status:'active'},/clinical department/);
 await rejects('admin','hospital','save_service',{department_id:labDept,name:'Synthetic consultation',code:'CON',type:'consultation',price:5,status:'active'},/matching/);
 for(const patch of [{name:'sqqqqqqqq'},{code:'qqqqqqq'},{code:'X'.repeat(17)},{price:'111111111111'}]){
   await invalid('save_service',{department_id:labDept,name:'Valid test',code:'DEMO-1',type:'lab',price:10,status:'active',...patch},/name|code|price/);
 }
 await invalid('save_department',{id:dept,name:'Test department',code:'TEST',status:'active',department_type:'support'},/active wards/);
 const service=await command('admin','hospital','save_service',{department_id:labDept,name:'Synthetic lab test',code:'LAB-TEST',type:'lab',price:'500',status:'active'});
 await invalid('save_department',{id:labDept,name:'Synthetic Laboratory',code:'LAB',status:'inactive',department_type:'laboratory'},/services/);
 await invalid('save_department',{id:labDept,name:'Other unit',code:'UNIT',status:'active',department_type:'support'},/services/);
 await db.exec('reset role');await db.query(`update hospital.services set test_config=$1 where id=$2`,[{approved:true,components:[{code:'A',name:'Test component',unit:'test',reference_range:'Lab-approved test fixture',low:1,high:10,critical_high:20}]},service]);await db.exec('set role authenticated');
 const order=await command('doctor','clinical','create_order',{encounter_id:ipd,order_type:'lab',priority:'routine'});
 const item=await command('doctor','clinical','add_order_item',{order_id:order,service_id:service,quantity:1});await command('doctor','clinical','sign_order',{id:order});
 await rejects('lab','laboratory','collect_specimen',{id:item,barcode:'TEST-ONLY',specimen_type:'qqqqq'},/repeated letters/);
 await rejects('lab','laboratory','save_test_component',{id:service,code:'qqqqqq',name:'Test'},/repeated letters/);
 const specimen=await command('lab','laboratory','collect_specimen',{id:item,barcode:'TEST-ONLY',specimen_type:'test'});await command('lab','laboratory','receive_specimen',{id:specimen});
 const report=await command('lab','laboratory','save_result_draft',{specimen_id:specimen});await command('lab','laboratory','save_result_value',{result_id:report,component_code:'A',value:'25'});
 await rejects('lab','laboratory','verify_result',{id:report},/another/i);
 await as('lab2');
 await command('lab2','laboratory','verify_result',await reviewedResult(db,report));await command('lab2','laboratory','release_result',{id:report});
 await rejects('lab','laboratory','save_result_value',{result_id:report,component_code:'A',value:'1'},/draft/i);
 const invoice=await command('billing','finance','create_invoice',{encounter_id:ipd});await command('billing','finance','add_charge',{id:item,invoice_id:invoice});await command('billing','finance','issue_invoice',await reviewedInvoice(db,invoice));
 const receipt=await command('receptionist','finance','record_payment',{patient_id:patient,amount:'300'});assert.equal((await db.query('select amount from finance.payment_allocations where payment_id=$1',[receipt])).rows[0].amount,'300.00');
 await rejects('receptionist','finance','allocate_payment',{id:receipt,invoice_id:invoice,amount:'1'},/exceeds/i);
 await rejects('billing','finance','set_discount',{id:item,discount:'1'},/draft/i);

 // Emergency intake must remain usable before an encounter grants patient access.
 const emergencyPatient=await command('nurse','patient','register_patient',{full_name:'Unknown emergency patient',allergy_status:'unknown'});
 await as('nurse');assert.equal((await db.query('select id from patient.patients where id=$1',[emergencyPatient])).rows.length,1);
 const emergency=await command('nurse','patient','create_encounter',{patient_id:emergencyPatient,department_id:dept,type:'emergency',priority:'emergency'});
 await command('nurse','clinical','record_vitals',{encounter_id:emergency,pulse:90});
 const allergy=await command('nurse','clinical','record_allergy',{encounter_id:ipd,allergen:'Synthetic allergen',reaction:'Synthetic reaction'});
 assert.ok(allergy);
 assert.equal((await db.query('select allergy_status from patient.patients where id=$1',[patient])).rows[0].allergy_status,'known');
 await rejects('nurse','clinical','set_allergy_status',{encounter_id:ipd,allergy_status:'none_known'},/Active allergies/);
 await rejects('nurse2','clinical','record_allergy',{encounter_id:ipd,allergen:'Denied'},/assignment/);
 // Private clinical and message content cannot leak through the admin audit log.
 await command('nurse','common','send_staff_message',{recipient_id:ids.doctor,message:'PRIVATE_MESSAGE_FIXTURE'});
 const progressNote=await command('doctor','clinical','save_note',{encounter_id:ipd,note_type:'progress',content:'PRIVATE_NOTE_FIXTURE'});
 await as('admin');
 const audits=(await db.query('select changes from security.audit_logs')).rows;
 assert.ok(audits.some(r=>r.changes.content_redacted===true));
 assert.ok(!JSON.stringify(audits).includes('PRIVATE_MESSAGE_FIXTURE'));
 assert.ok(!JSON.stringify(audits).includes('PRIVATE_NOTE_FIXTURE'));
 // Handover cannot override a newer ward assignment.
 const candidates=async role=>{
   await as(role);
   return (await db.query('select id from patient.handover_choices where encounter_id=$1',[ipd])).rows.map(r=>r.id);
 };
 assert.deepEqual(await candidates('nurse'),[ids.nurse2]);
 assert.deepEqual(await candidates('nurse2'),[]);
 assert.deepEqual(await candidates('billing'),[]);
 const handover=await command('nurse','clinical','save_note',{encounter_id:ipd,note_type:'handover',content:'Handover fixture',recipient_id:ids.nurse2});
 const changeMembership=status=>command('head_nurse','hospital','set_nurse_ward',{ward_id:ward,nurse_id:ids.nurse2,status});
 await changeMembership('inactive');
 assert.deepEqual(await candidates('nurse'),[]);
 await rejects('nurse','clinical','sign_note',{id:handover},/assigned to this ward/);
 await changeMembership('active');
 await command('nurse','clinical','sign_note',{id:handover});
 await as('nurse2');assert.equal((await db.query('select id from patient.encounters where id=$1',[ipd])).rows.length,1);
 await command('nurse2','clinical','accept_handover',{id:handover});
 await command('head_nurse','patient','assign_nurse',{id:ipd,nurse_id:ids.nurse,expected_nurse_id:ids.nurse2,reason:'New assignment'});
 await as('nurse2');assert.equal((await db.query('select id from patient.encounters where id=$1',[ipd])).rows.length,0);
 await rejects('nurse2','clinical','accept_handover',{id:handover},/assignment/);
 await rejects('nurse','clinical','save_note',{encounter_id:ipd,note_type:'handover',content:'Invalid recipient',recipient_id:ids.billing},/required role/);
 const taskOrder=await command('doctor','clinical','create_order',{encounter_id:ipd,order_type:'nursing_task',priority:'routine'});
 const task=await command('doctor','clinical','add_order_item',{order_id:taskOrder,instructions:'Synthetic nursing task'});
 await command('doctor','clinical','sign_order',{id:taskOrder});
 await as('nurse');assert.equal((await db.query('select id from clinical.nursing_tasks where id=$1',[task])).rows.length,1);
 await command('nurse','clinical','complete_task',{id:task});
 assert.equal((await db.query('select id from clinical.nursing_tasks where id=$1',[task])).rows.length,0);
 await rejects('receptionist','finance','record_payment',{patient_id:patient,amount:'1.001'},/decimal places/);
 await rejects('receptionist','finance','record_payment',{patient_id:patient,amount:'NaN'},/decimal places/);
 await rejects('nurse','finance','record_payment',{patient_id:patient,amount:'100'},/authorized/);
 // An advance settles a later invoice and leaves its remainder available.
 const advance=await command('receptionist','finance','record_payment',{patient_id:patient,amount:'1000'});
 assert.equal((await db.query('select amount from finance.payment_allocations where payment_id=$1',[advance])).rows[0].amount,'200.00');
 const secondOrder=await command('doctor','clinical','create_order',{encounter_id:ipd,order_type:'nursing_task',priority:'routine'});
 const secondItem=await command('doctor','clinical','add_order_item',{order_id:secondOrder,service_id:service,instructions:'Synthetic billable task',quantity:1});
 await command('doctor','clinical','sign_order',{id:secondOrder});await command('nurse','clinical','complete_task',{id:secondItem});
 const secondInvoice=await command('billing','finance','create_invoice',{encounter_id:ipd});
 await command('billing','finance','add_charge',{id:secondItem,invoice_id:secondInvoice});
 await command('billing','finance','issue_invoice',await reviewedInvoice(db,secondInvoice));
 assert.equal((await db.query('select due from finance.invoice_dues where id=$1',[secondInvoice])).rows[0].due,'0.00');
 assert.equal((await db.query('select sum(amount) as amount from finance.payment_allocations where payment_id=$1',[advance])).rows[0].amount,'700.00');


 // Fractional quantities must yield a payable, two-decimal invoice balance.
 const fractionalOrder=await command('doctor','clinical','create_order',{encounter_id:ipd,order_type:'nursing_task',priority:'routine'});
 await rejects('doctor','clinical','add_order_item',{order_id:fractionalOrder,service_id:service,quantity:'0.333333'},/4 decimal/);
 const fractionalItem=await command('doctor','clinical','add_order_item',{order_id:fractionalOrder,service_id:service,instructions:'Synthetic fractional unit',quantity:'0.3333'});
 await command('doctor','clinical','sign_order',{id:fractionalOrder});await command('nurse','clinical','complete_task',{id:fractionalItem});
 const fractionalInvoice=await command('billing','finance','create_invoice',{encounter_id:ipd});
 await command('billing','finance','add_charge',{id:fractionalItem,invoice_id:fractionalInvoice});
 await command('billing','finance','issue_invoice',await reviewedInvoice(db,fractionalInvoice));
 const fractionalDues=(await db.query('select total,due from finance.invoice_dues where id=$1',[fractionalInvoice])).rows[0];
 assert.equal(fractionalDues.total,'166.65');assert.equal(fractionalDues.due,'0.00');
 // Exercise the actual storage policy SQL against a minimal Storage catalog.
 await as('nurse');
 const documentPath=`${ipd}/synthetic.pdf`;
 await db.query("insert into storage.objects(bucket_id,name)values('patient-documents',$1)",[documentPath]);
 await command('nurse','common','attach_document',{encounter_id:ipd,file_path:documentPath,document_type:'other'});
 assert.equal((await db.query('select name from storage.objects')).rows.length,1);
 assert.equal((await db.query('delete from storage.objects returning name')).rows.length,0);
 await as('admin');assert.equal((await db.query('select name from storage.objects')).rows.length,0);
 await assert.rejects(()=>db.query("insert into storage.objects(bucket_id,name)values('patient-documents',$1)",[documentPath]),/row-level security/i);
 await as('nurse2');assert.equal((await db.query('select name from storage.objects')).rows.length,0);
 await assert.rejects(()=>db.query("insert into storage.objects(bucket_id,name)values('patient-documents','invalid/path.pdf')"),/row-level security/i);
 console.log('PASS private document upload/read policies, assignment scope, and immutable storage objects');
 await testCompletion({db,command,rejects,as,ids,dept,patient,visit,ipd,ward,service,report});
 // Closed visits still allow authors to sign a linked correction.
 const summary=await command('doctor','clinical','save_note',{encounter_id:ipd,note_type:'discharge_summary',content:'Synthetic discharge'});
 await command('doctor','clinical','sign_note',{id:summary});
 await rejects('doctor','patient','discharge',{id:ipd},/Unsigned notes/);
 await command('doctor','clinical','sign_note',{id:progressNote});
 await command('doctor','patient','discharge',{id:ipd});
 const correction=await command('doctor','clinical','amend_note',{id:summary,content:'Corrected discharge',reason:'Correction fixture'});
 await command('doctor','clinical','sign_note',{id:correction});
 await rejects('doctor','clinical','save_note',{encounter_id:ipd,note_type:'progress',content:'New note after closure'},/closed/);
 // Critical alerts escalate only while unacknowledged; marking read is not acknowledgment.
 await as('doctor');const critical=(await db.query("select id from common.notifications where lab_result_id=$1 and type='critical_result'",[report])).rows[0].id;
 await command('doctor','common','read_notification',{id:critical});
 assert.equal((await db.query('select critical_pending from common.notification_board where id=$1',[critical])).rows[0].critical_pending,true);
 await db.exec('reset role');await db.query("update common.notifications set created_at=now()-interval '16 minutes' where id=$1",[critical]);
 await db.exec('set role service_role');assert.equal((await db.query('select common.escalate_critical_results() as n')).rows[0].n,1);
 assert.equal((await db.query('select common.escalate_critical_results() as n')).rows[0].n,0);
 await db.exec('reset role;set role authenticated');await command('doctor','common','acknowledge_notification',{id:critical});
 assert.equal((await db.query('select critical_pending from common.notification_board where id=$1',[critical])).rows[0].critical_pending,false);
 console.log('PASS emergency intake, allergies, audit privacy, handover revocation, nursing tasks, cash precision, advances, closed-note amendments and critical escalation');
 await as('admin');assert.equal((await db.query('select * from clinical.clinical_notes')).rows.length,0);
 await as('nurse');await assert.rejects(()=>db.query(`update security.profiles set roles=array['admin'] where id=$1`,[ids.nurse]),/permission/i);
 await db.exec('reset role');await db.query(`update security.profiles set status='inactive' where id=$1`,[ids.nurse2]);await db.exec('set role authenticated');await as('nurse2');assert.equal((await db.query('select * from patient.encounters')).rows.length,0);
 console.log('PASS registration retry, duplicate identity, queue, admission, bed collision, assignment, signed notes, lab verification, release immutability, payments and RLS');
 for(const schema of ['security','hospital','patient','clinical','laboratory','finance','common']){
  await as('admin');for(const {viewname} of (await db.query('select viewname from pg_views where schemaname=$1',[schema])).rows)await db.query(`select * from ${schema}.${viewname} limit 1`);
 }
 console.log('PASS all custom-schema views compile and execute under RLS');
 await testOnboarding(db,ids,as);
 await runRegressionTests({db,command,rejects,as,ids,dept,patient,visit,ipd,ward,service,report});
 if(process.argv.includes('--restore'))await verifyRestore(db,ids);
 if(process.argv.includes('--export-schema'))await exportSchemaContract(db);
}finally{await db.close();}
