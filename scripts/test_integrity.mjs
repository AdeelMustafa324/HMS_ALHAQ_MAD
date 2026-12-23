import assert from 'node:assert/strict';
import {reviewedResult} from './local_database.mjs';
export async function testIntegrity({db,cmd,as,ids,dept,ipd,patient,service,report,check,failure,freshVisit}){
 await check('B01_entered_in_error_retains_original_and_reason',async()=>{
  const {e}=await freshVisit();const allergy=await cmd('nurse','clinical','record_allergy',{encounter_id:e,allergen:'Synthetic mistake'});
  await cmd('nurse','clinical','correct_allergy',{id:allergy,reason:'Entered on wrong chart'});
  assert.equal((await db.query('select allergen,status,correction_reason from patient.patient_allergies where id=$1',[allergy])).rows[0].allergen,'Synthetic mistake');
  const vital=await cmd('nurse','clinical','record_vitals',{encounter_id:e,pulse:80});await cmd('doctor','clinical','correct_vitals',{id:vital,reason:'Wrong reading'});
  assert.equal((await db.query('select pulse,correction_reason from clinical.vital_signs where id=$1',[vital])).rows[0].pulse,80);
  await failure(()=>cmd('doctor','clinical','correct_vitals',{id:vital,reason:'Repeat'}),/eligible/);
  await db.exec('reset role');await db.query("update security.profiles set status='active' where id=$1",[ids.nurse2]);await db.exec('set role authenticated');
  const another=await cmd('nurse','clinical','record_vitals',{encounter_id:e,pulse:81});await failure(()=>cmd('nurse2','clinical','correct_vitals',{id:another,reason:'Denied'}),/recorder|assigned/);
  await as('doctor');const med=(await db.query('select id,status from clinical.medication_administrations where nurse_id=$1 limit 1',[ids.nurse])).rows[0];
  await cmd('doctor','clinical','correct_medication_outcome',{id:med.id,reason:'Wrong outcome'});
  assert.equal((await db.query('select status from clinical.medication_administrations where id=$1',[med.id])).rows[0].status,med.status);
 });
 await check('B02_lab_snapshot_reuse_and_explicit_replacement',async()=>{
  const latest=(await db.query('select id,status from laboratory.lab_results where order_item_id=(select order_item_id from laboratory.lab_results where id=$1) order by version_number desc limit 1',[report])).rows[0];
  await db.exec('set role authenticated');if(latest.status==='verified')await cmd('lab2','laboratory','release_result',{id:latest.id});const amendment=await cmd('lab','laboratory','amend_result',{id:latest.id,reason:'Snapshot test'});
  await db.exec('reset role');const definition=(await db.query('select test_definition from laboratory.lab_results where id=$1',[report])).rows[0].test_definition;
  await db.query("update hospital.services set test_config=jsonb_set(test_config,'{components,0,unit}','\"changed-unit\"') where id=$1",[service]);
  assert.deepEqual((await db.query('select test_definition from laboratory.lab_results where id=$1',[amendment])).rows[0].test_definition,definition);
  await db.exec('set role authenticated');await cmd('lab','laboratory','save_result_value',{result_id:amendment,component_code:'A',value:'25'});await as('lab');
  assert.equal((await db.query('select unit from laboratory.lab_result_values where result_id=$1',[amendment])).rows[0].unit,definition.components[0].unit);
  await as('lab2');
  await cmd('lab2','laboratory','verify_result',await reviewedResult(db,amendment));await cmd('lab2','laboratory','release_result',{id:amendment});
  await failure(()=>cmd('lab','laboratory','amend_result',{id:amendment,reason:'New config',use_current_definition:true}),/required/);
  const newer=await cmd('lab','laboratory','amend_result',{id:amendment,reason:'New config',use_current_definition:true,definition_change_reason:'Use revised approved definition'});
  assert.equal((await db.query('select test_definition from laboratory.lab_results where id=$1',[newer])).rows[0].test_definition.components[0].unit,'changed-unit');
 });
 await check('B03_critical_fallback_and_ack_resolves_escalations',async()=>{
  const {e}=await freshVisit();const other='90000000-0000-4000-8000-000000000077';ids.fallback=other;
  await db.exec('reset role');await db.query('insert into auth.users(id)values($1)',[other]);await db.query("insert into security.profiles(id,username,full_name,roles,department_id,status)values($1,'fallback','Fallback doctor',array['doctor'],$2,'active')",[other,dept]);await db.query("insert into security.doctors(id,specialization,registration_number,availability_status)values($1,'Test','FALLBACK','available')",[other]);
  await db.exec('set role authenticated');const o=await cmd('doctor','clinical','create_order',{encounter_id:e,order_type:'lab',priority:'stat'});const i=await cmd('doctor','clinical','add_order_item',{order_id:o,service_id:service,quantity:1});await cmd('doctor','clinical','sign_order',{id:o});
  const sp=await cmd('lab','laboratory','collect_specimen',{id:i,barcode:'CRITICAL-REGRESSION',specimen_type:'test'});await cmd('lab','laboratory','receive_specimen',{id:sp});const r=await cmd('lab','laboratory','save_result_draft',{specimen_id:sp});await cmd('lab','laboratory','save_result_value',{result_id:r,component_code:'A',value:'25'});
  await as('lab2');
  await cmd('lab2','laboratory','verify_result',await reviewedResult(db,r));
  await db.exec('reset role');await failure(()=>db.query("select security.set_staff_status($1,'inactive')",[ids.doctor]),/Reassign first/);
  // Simulate an already-inactive imported requester, not an allowed staff action.
  await db.exec('set constraints all immediate;alter table security.profiles disable trigger staff_assignment_guard');await db.query("update security.profiles set status='inactive' where id=$1",[ids.doctor]);await db.exec('alter table security.profiles enable trigger staff_assignment_guard;set role authenticated');
  await cmd('lab2','laboratory','release_result',{id:r});await as('fallback');const alert=(await db.query("select id from common.notifications where lab_result_id=$1 and type='critical_result'",[r])).rows[0].id;
  assert.equal((await db.query('select id from laboratory.released_reports where id=$1',[r])).rows.length,1);
  await db.exec('reset role');await db.query("update common.notifications set created_at=now()-interval '16 minutes' where lab_result_id=$1",[r]);await db.exec('set role service_role');await db.query('select common.escalate_critical_results()');
  await db.exec('reset role;set role authenticated');await cmd('fallback','common','acknowledge_notification',{id:alert});await db.exec('reset role');
  assert.equal((await db.query("select id from common.notifications where lab_result_id=$1 and type='critical_escalated' and acknowledged_at is null",[r])).rows.length,0);
 });
 await check('B04_doctor_followup_availability_and_cash_authority',async()=>{
  const {p}=await freshVisit();const consult=await cmd('admin','hospital','save_service',{department_id:dept,name:'Followup',code:'FOLLOWUP',type:'consultation',price:'50',status:'active'});
  await cmd('doctor','security','update_doctor',{id:ids.doctor,availability_status:'unavailable'});await cmd('doctor','security','update_doctor',{id:ids.doctor,availability_status:'available'});
  const start=new Date(Date.now()+86400000).toISOString(),end=new Date(Date.now()+90000000).toISOString();
  await cmd('doctor','patient','book_appointment',{patient_id:p,doctor_id:ids.doctor,service_id:consult,scheduled_at:start,end_at:end});
  await failure(()=>cmd('receptionist','patient','book_appointment',{patient_id:p,doctor_id:ids.doctor,service_id:consult,scheduled_at:start,end_at:end}),/overlapping/);
  const payment=await cmd('billing','finance','record_payment',{patient_id:p,amount:'100'});assert.ok(payment);
 });
 await check('patient_booking_conflicts_and_consult_recipient_changes',async()=>{
  const other='90000000-0000-4000-8000-000000000078';
  await db.query('insert into auth.users(id) values($1)',[other]);
  await db.query("insert into security.profiles(id,username,full_name,roles,department_id,status) values($1,'consultant','Other doctor',array['doctor'],$2,'active')",[other,dept]);
  await db.query("insert into security.doctors(id,specialization,registration_number,availability_status) values($1,'Test','OTHER-1','available')",[other]);
  const {p,e}=await freshVisit();
  const consult=await cmd('admin','hospital','save_service',{department_id:dept,name:'Consult',code:'OTHER',type:'consultation',price:'50',status:'active'});
  const base=Date.now()+86400000;
  const book=(doctor_id,from,to)=>cmd('receptionist','patient','book_appointment',{
   patient_id:p,doctor_id,service_id:consult,
   scheduled_at:new Date(base+from*60000).toISOString(),end_at:new Date(base+to*60000).toISOString(),
  });
  const first=await book(ids.doctor,0,30);
  await failure(()=>book(other,15,45),/patient.*overlapping/i);
  await failure(()=>book(other,-1,31),/patient.*overlapping/i);
  const next=await book(other,30,60);
  await cmd('receptionist','patient','cancel_appointment',{id:first});
  const replacement=await book(other,0,30);
  for(const id of [next,replacement])await cmd('receptionist','patient','cancel_appointment',{id});
  const id=await cmd('doctor','clinical','save_note',{encounter_id:e,note_type:'consult_request',recipient_id:other,content:'Review requested'});
  await db.exec('reset role');
  await db.query("update security.profiles set status='inactive' where id=$1",[other]);
  await db.exec('set role authenticated');
  await failure(()=>cmd('doctor','clinical','sign_note',{id}),/active doctor/i);
  await db.exec('reset role');
  await db.query("update security.profiles set status='active' where id=$1",[other]);
  await db.exec('set role authenticated');
  await cmd('doctor','clinical','sign_note',{id});
 });
 await check('B05_admission_details_counter_and_header_completion',async()=>{
  const {e}=await freshVisit();await cmd('doctor','patient','call',{id:e});await cmd('doctor','patient','start_consultation',{id:e});
  const note=await cmd('doctor','clinical','save_note',{encounter_id:e,note_type:'consultation',content:'Admission assessment'});
  await cmd('doctor','clinical','sign_note',{id:note});
  const child=await cmd('doctor','patient','approve_admission',{id:e,reason:'Clinical admission',expected_ward_type:'general',admission_urgency:'urgent'});
  const row=(await db.query('select admission_reason,expected_ward_type,admission_urgency from patient.encounters where id=$1',[child])).rows[0];assert.equal(row.admission_reason,'Clinical admission');assert.equal(row.admission_urgency,'urgent');
  const o=await cmd('doctor','clinical','create_order',{encounter_id:child,order_type:'nursing_task',priority:'routine'});const item=await cmd('doctor','clinical','add_order_item',{order_id:o,instructions:'Test task'});await cmd('doctor','clinical','sign_order',{id:o});
  await db.exec('reset role');await db.query('update patient.encounters set nurse_id=$1 where id=$2',[ids.nurse,child]);await db.exec('set role authenticated');await cmd('nurse','clinical','complete_task',{id:item});await as('doctor');assert.equal((await db.query('select status from clinical.clinical_orders where id=$1',[o])).rows[0].status,'completed');
  await db.exec('reset role');assert.equal((await db.query('select patient.next_mr_sequence(2098) n')).rows[0].n,1);assert.equal((await db.query('select patient.next_mr_sequence(2098) n')).rows[0].n,2);assert.equal((await db.query('select patient.next_mr_sequence(2099) n')).rows[0].n,1);
 });
 await check('B06_objects_links_and_invoice_source_validation',async()=>{
  await db.exec('set role authenticated');await failure(()=>cmd('doctor','common','attach_document',{encounter_id:ipd,document_type:'other',file_path:ipd+'/missing.pdf'}),/Upload/);
  await db.exec('reset role');await failure(()=>db.query("insert into laboratory.lab_results(order_item_id,specimen_id,version_number,entered_by,status) select order_item_id,specimen_id,7,entered_by,'draft' from laboratory.lab_results where id=$1",[report]),/version one|unique/);
  const p=(await db.query('select id from patient.patients where id<>$1 limit 1',[patient])).rows[0].id;
  await failure(()=>db.query('update patient.encounters set patient_id=$1 where id=$2',[p,ipd]),/identity|same-patient/);
 });
 await check('B07_cross_table_links_and_issued_line_integrity',async()=>{
  const {p,e}=await freshVisit();
  const consult=await cmd('admin','hospital','save_service',{department_id:dept,name:'Link check',code:'LINKCHECK',type:'consultation',price:'50',status:'active'});
  const appointment=await cmd('doctor','patient','book_appointment',{patient_id:p,doctor_id:ids.doctor,service_id:consult,scheduled_at:new Date(Date.now()+3*86400000).toISOString(),end_at:new Date(Date.now()+3*86400000+3600000).toISOString()});
  const order=await cmd('doctor','clinical','create_order',{encounter_id:e,order_type:'lab',priority:'routine'});
  const item=await cmd('doctor','clinical','add_order_item',{order_id:order,service_id:service,quantity:1});await cmd('doctor','clinical','sign_order',{id:order});
  const specimen=await cmd('lab','laboratory','collect_specimen',{id:item,barcode:'LINK-CHECK',specimen_type:'test'});await cmd('lab','laboratory','receive_specimen',{id:specimen});
  await db.exec('reset role');
  await failure(()=>db.query("insert into patient.encounters(patient_id,department_id,type,status,appointment_id,registered_by)values($1,$2,'opd','open',$3,$4)",[patient,dept,appointment,ids.receptionist]),/Appointment must belong/);
  await failure(()=>db.query("insert into patient.encounters(patient_id,department_id,type,status,parent_encounter_id,registered_by)values($1,$2,'opd','open',$3,$4)",[patient,dept,e,ids.receptionist]),/same-patient/);
  const original=(await db.query('select * from laboratory.lab_results where id=$1',[report])).rows[0];
  await failure(()=>db.query("insert into laboratory.lab_results(order_item_id,specimen_id,entered_by,status)values($1,$2,$3,'draft')",[item,original.specimen_id,ids.lab]),/same order item/);
  await failure(()=>db.query("insert into laboratory.lab_results(order_item_id,specimen_id,version_number,previous_result_id,amendment_reason,entered_by,status)values($1,$2,2,$3,'Mismatch',$4,'draft')",[item,specimen,report,ids.lab]),/ancestry/);
  const note=(await db.query('select id from clinical.clinical_notes where encounter_id=$1 and signed_at is not null limit 1',[ipd])).rows[0].id;
  await failure(()=>db.query("insert into clinical.clinical_notes(encounter_id,author_id,note_type,content,previous_note_id)values($1,$2,'progress','Mismatch',$3)",[e,ids.doctor,note]),/same encounter/);
  const inv=(await db.query("insert into finance.invoices(encounter_id,invoice_number,created_by,status)values($1,'SOURCE-CHECK',$2,'draft') returning id",[ipd,ids.billing])).rows[0].id;
  const allocation=(await db.query('select id from patient.bed_allocations where encounter_id=$1 limit 1',[ipd])).rows[0].id;
  await failure(()=>db.query("insert into finance.invoice_items(invoice_id,service_id,order_item_id,bed_allocation_id,description,quantity,unit_price,charge_date,discount,tax) values($1,$2,$3,$4,'Mixed',1,10,current_date,0,0)",[inv,service,original.order_item_id,allocation]),/source_exclusivity|already|unique/);
  await db.query("update finance.invoices set status='issued',issued_by=$2,issued_at=now() where id=$1",[inv,ids.billing]);
  await failure(()=>db.query("insert into finance.invoice_items(invoice_id,service_id,description,quantity,unit_price,charge_date,discount,tax)values($1,$2,'Late',1,10,current_date,0,0)",[inv,consult]),/draft invoice/);
  await failure(()=>db.query('delete from auth.users where id=$1',[ids.receptionist]),/foreign key|violates/);
 });
 await check('B08_catalog_privileges_and_complete_value_roundtrip',async()=>{
  const fks=(await db.query("select c.confdeltype from pg_constraint c join pg_namespace n on n.oid=c.connamespace where c.contype='f' and n.nspname=any($1)",[['security','hospital','patient','clinical','laboratory','finance','common']])).rows;
  assert.equal(fks.length,119);assert.ok(fks.every(x=>x.confdeltype==='r'));
  assert.equal((await db.query("select count(*)::int n from pg_tables where schemaname=any($1)",[['security','hospital','patient','clinical','laboratory','finance','common']])).rows[0].n,39);
  for(const signature of ['security.execute_command(text,text,jsonb)','security.execute_command_v1(text,text,jsonb)','security.execute_command_v2(text,text,jsonb)','security.execute_command_v3(text,text,jsonb)','security.execute_command_pre118(text,text,jsonb)','finance.charge_rows_internal()','patient.next_mr_sequence(integer)','security.set_staff_status(uuid,text)'])assert.equal((await db.query("select has_function_privilege('authenticated',$1,'execute') allowed",[signature])).rows[0].allowed,false,signature);
  const {p,e}=await freshVisit();
  for(const blood_group of ['A+','A-','B+','B-','AB+','AB-','O+','O-','unknown']){
   await cmd('receptionist','patient','update_patient',{id:p,full_name:'Roundtrip',allergy_status:'unknown',blood_group});assert.equal((await db.query('select blood_group from patient.patients where id=$1',[p])).rows[0].blood_group,blood_group);
  }
  await failure(()=>cmd('receptionist','patient','update_patient',{id:p,full_name:'Roundtrip',allergy_status:'unknown',blood_group:'X'}),/blood_group/);
  const observations={bp_systolic:120,bp_diastolic:80,temperature:37,pulse:80,spo2:99,respiratory_rate:16,pain_score:0,consciousness:'alert',weight_kg:70.5};
  const v=await cmd('nurse','clinical','record_vitals',{encounter_id:e,...observations});const row=(await db.query('select * from clinical.vital_signs where id=$1',[v])).rows[0];for(const [key,value] of Object.entries(observations))assert.equal(String(row[key]),String(value),key);
  for(const value of ['0','-1','NaN','Infinity'])await failure(()=>cmd('nurse','clinical','record_vitals',{encounter_id:e,weight_kg:value}),/observation_values|finite_weight/);
  await cmd('doctor','clinical','correct_vitals',{id:v,reason:'Timeline correction'});await as('doctor');
  const timeline=(await db.query('select * from clinical.encounter_timeline where id=$1',['vital:'+v])).rows[0];assert.match(timeline.title,/entered in error/);assert.match(timeline.details,/Timeline correction/);
  await as('admin');assert.equal((await db.query('select id from clinical.encounter_timeline where encounter_id=$1',[e])).rows.length,0);
 });
 await check('B09_department_transfer_and_history_ownership',async()=>{
  const {e}=await freshVisit();await cmd('doctor','patient','call',{id:e});await cmd('doctor','patient','start_consultation',{id:e});
  const note=await cmd('doctor','clinical','save_note',{encounter_id:e,note_type:'consultation',content:'Admission assessment'});
  await cmd('doctor','clinical','sign_note',{id:note});
  const child=await cmd('doctor','patient','approve_admission',{id:e,reason:'Transfer test',expected_ward_type:'general',admission_urgency:'routine'});
  const w1=await cmd('admin','hospital','save_ward',{name:'Transfer source',department_id:dept,head_nurse_id:ids.head_nurse,status:'active'});
  const w2=await cmd('admin','hospital','save_ward',{name:'Transfer destination',department_id:dept,head_nurse_id:ids.head_nurse,status:'active'});
  const room=async(w,n)=>cmd('admin','hospital','save_room',{ward_id:w,room_number:n,category:'general',daily_rate:'150',status:'active'});
  const r1=await room(w1,'S'),r2=await room(w2,'D');
  const b1=await cmd('admin','hospital','save_bed',{room_id:r1,bed_number:'S',operational_status:'available'}),b2=await cmd('admin','hospital','save_bed',{room_id:r2,bed_number:'D',operational_status:'available'});
  await cmd('admin','hospital','set_nurse_ward',{ward_id:w1,nurse_id:ids.nurse,status:'active'});
  const allocation=await cmd('receptionist','patient','allocate_bed',{encounter_id:child,bed_id:b1});await cmd('receptionist','patient','occupy_bed',{id:allocation});
  await cmd('head_nurse','patient','assign_nurse',{id:child,nurse_id:ids.nurse,reason:'Initial ownership'});
  await cmd('receptionist','patient','transfer_bed',{id:allocation,bed_id:b2,reason:'Move within department'});
  await as('doctor');assert.equal((await db.query('select nurse_id from patient.encounters where id=$1',[child])).rows[0].nurse_id,null);
  const history=(await db.query("select * from clinical.encounter_history where encounter_id=$1 and action='transfer_bed'",[child])).rows[0];assert.equal(history.before_ids.nurse_id,ids.nurse);assert.equal(history.after_ids.nurse_id,null);
  await cmd('admin','hospital','set_nurse_ward',{ward_id:w2,nurse_id:ids.nurse,status:'active'});await cmd('head_nurse','patient','assign_nurse',{id:child,nurse_id:ids.nurse,reason:'Receiving ownership'});
  await as('nurse');assert.equal((await db.query('select nurse_id from patient.encounters where id=$1',[child])).rows[0].nurse_id,ids.nurse);
 });

}
