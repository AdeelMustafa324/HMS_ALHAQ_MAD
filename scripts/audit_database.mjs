import {reviewedInvoice} from './local_database.mjs';
import {testIntegrity} from './test_integrity.mjs';
// Local regression suite. No network or hosted credentials are used.
import assert from 'node:assert/strict';
import {readFile,writeFile} from 'node:fs/promises';
export async function runRegressionTests(c){
 const {db,command,as,ids,dept,patient,ipd,ward,service,report}=c;const results=[];
 async function failure(fn,pattern){await db.exec('savepoint negative');try{await assert.rejects(fn,pattern);}finally{await db.exec('rollback to savepoint negative;release savepoint negative');}}
 async function check(name,fn){await db.exec('reset role;begin');try{await fn();results.push({name,status:'PASS'});console.log('PASS regression',name);}finally{await db.exec('rollback;reset role');}}
 const cmd=command;
 async function freshVisit(){await db.exec('set role authenticated');const p=await cmd('receptionist','patient','register_patient',{full_name:'Regression patient'});const e=await cmd('receptionist','patient','create_encounter',{patient_id:p,department_id:dept,doctor_id:ids.doctor,type:'opd'});await cmd('nurse','clinical','record_vitals',{encounter_id:e,triage_priority:'green',pulse:80});return {p,e};}
 await check('A01_all_foreign_keys_and_orphan_diagnostics',async()=>{
  const contract=JSON.parse(await readFile('docs/schema_contract.json','utf8'));
  for(const [table,cols] of Object.entries(contract))for(const [column,,spec] of cols){const m=spec.match(/FK → (\w+)\.(\w+)\.(\w+)/);if(!m)continue;
   const n=(await db.query("select count(*)::int n from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=any(c.conkey) join pg_attribute b on b.attrelid=c.confrelid and b.attnum=any(c.confkey) where c.contype='f' and c.conrelid=$1::regclass and c.confrelid=$2::regclass and a.attname=$3 and b.attname=$4 and c.confdeltype='r'",[table,m[1]+'.'+m[2],column,m[3]])).rows[0].n;assert.ok(n>0,table+'.'+column);}
  const diagnostics=await db.exec(await readFile('docs/DATABASE_ORPHAN_CHECK.sql','utf8'));
  assert.equal(diagnostics.length,119);for(const result of diagnostics)for(const row of result.rows)assert.equal(Number(row.orphan_count),0,row.relationship);
 });
 await check('A02_nonexistent_references_rejected',async()=>{
  await db.exec('set role authenticated');await failure(()=>cmd('receptionist','patient','create_encounter',{patient_id:'99999999-9999-4999-8999-999999999999',department_id:dept,doctor_id:ids.doctor,type:'opd'}),/does not exist/);
  await failure(()=>cmd('billing','finance','record_payment',{patient_id:'99999999-9999-4999-8999-999999999999',amount:'10'}),/does not exist/);
 });
 await check('A03_history_and_active_assignment_protect_staff',async()=>{
  const id='90000000-0000-4000-8000-000000000001';ids.registrar=id;
  await db.query('insert into auth.users(id)values($1)',[id]);await db.query("insert into security.profiles(id,username,full_name,roles,status)values($1,'regression','Regression',array['receptionist'],'active')",[id]);
  await db.exec('set role authenticated');await cmd('registrar','patient','register_patient',{full_name:'Historical registration'});
  await db.exec('reset role;set role service_role');await failure(()=>db.query('select security.remove_unused_staff($1)',[id]),/history/);
  await failure(()=>db.query("select security.set_staff_status($1,'inactive')",[ids.nurse]),/Reassign first/);
 });
 await check('A04_role_combinations_and_assignment_isolation',async()=>{
  await failure(()=>db.query("update security.profiles set roles=array['nurse','receptionist'] where id=$1",[ids.nurse2]),/allowed_roles|Reassign/);
  await db.query("update security.profiles set status='active',roles=array['nurse','head_nurse'] where id=$1",[ids.nurse2]);
  await db.exec('set role authenticated');await as('nurse2');assert.equal((await db.query('select id from clinical.clinical_notes where encounter_id=$1',[ipd])).rows.length,0);
  const {e}=await freshVisit();await failure(()=>cmd('nurse2','clinical','save_note',{encounter_id:e,note_type:'nursing',content:'Denied'}),/clinical assignment/);
  await db.exec('reset role');await db.query("update security.profiles set roles=array['receptionist','billing'] where id=$1",[ids.billing]);await db.exec('set role authenticated');await as('billing');assert.equal((await db.query('select * from clinical.clinical_notes')).rows.length,0);
 });
 await check('A05_billing_projection_has_no_clinical_contents',async()=>{
  await db.exec('set role authenticated');await as('billing');
  for(const table of ['clinical.clinical_notes','clinical.clinical_orders','clinical.clinical_order_items','laboratory.lab_result_values'])assert.equal((await db.query('select * from '+table)).rows.length,0,table);
  const rows=(await db.query('select * from finance.unbilled_charges')).rows;
  for(const row of rows)assert.ok(!('dose'in row)&&!('value'in row)&&!('instructions'in row));
 });
 await check('A06_all_triage_colors_and_OPD_assignment',async()=>{
  const {e}=await freshVisit();
  for(const [color,priority] of [['red','emergency'],['orange','emergency'],['yellow','urgent'],['green','routine']]){
   await cmd('nurse','clinical','record_vitals',{encounter_id:e,triage_priority:color,pulse:80});
   const row=(await db.query('select priority,nurse_id from patient.encounters where id=$1',[e])).rows[0];assert.equal(row.priority,priority);assert.equal(row.nurse_id,ids.nurse);
  }
 });
 await check('A07_void_replacement_and_draft_line_removal',async()=>{
  const {e}=await freshVisit();const o=await cmd('doctor','clinical','create_order',{encounter_id:e,order_type:'nursing_task',priority:'routine'});
  const i=await cmd('doctor','clinical','add_order_item',{order_id:o,service_id:service,quantity:1,instructions:'Synthetic charge'});await cmd('doctor','clinical','sign_order',{id:o});await cmd('nurse','clinical','complete_task',{id:i});
  const inv=await cmd('billing','finance','create_invoice',{encounter_id:e});await cmd('billing','finance','add_charge',{id:i,invoice_id:inv});await cmd('billing','finance','issue_invoice',await reviewedInvoice(db,inv));await cmd('billing','finance','void_invoice',{id:inv,reason:'Correction'});
  assert.equal((await db.query('select id from finance.unbilled_charges where id=$1',[i])).rows.length,1);
  const next=await cmd('billing','finance','create_invoice',{encounter_id:e});const line=await cmd('billing','finance','add_charge',{id:i,invoice_id:next});
  await failure(()=>cmd('billing','finance','add_charge',{id:i,invoice_id:next}),/already|billed|unique/);
  await cmd('billing','finance','remove_invoice_line',{id:line,reason:'Draft correction'});
  const replacement=await cmd('billing','finance','add_charge',{id:i,invoice_id:next});await cmd('billing','finance','issue_invoice',await reviewedInvoice(db,next));
  await failure(()=>cmd('billing','finance','remove_invoice_line',{id:replacement,reason:'Denied'}),/eligible/);
 });
 await check('A08_one_patient_day_maximum_occupied_rate',async()=>{
  const beds=(await db.query('select id from hospital.beds order by id')).rows;
  const t=(await db.query("select ((now() at time zone 'Asia/Karachi')::date-10)::text as day")).rows[0].day;
  const t2=(await db.query("select ((now() at time zone 'Asia/Karachi')::date-9)::text as day")).rows[0].day;
  await db.query("insert into patient.bed_allocations(encounter_id,bed_id,start_at,occupied_at,end_at,status,allocated_by,daily_rate)values($1,$2,$4::date+interval '8 hours',$4::date+interval '8 hours',$4::date+interval '12 hours','transferred',$3,100),($1,$2,$4::date+interval '12 hours',$4::date+interval '12 hours',$5::date+interval '12 hours','ended',$3,200)",[ipd,beds[0].id,ids.receptionist,t,t2]);
  await db.query("insert into patient.bed_allocations(encounter_id,bed_id,start_at,end_at,status,allocated_by,daily_rate)values($1,$2,$4::date+interval '1 hour',$4::date+interval '2 hours','ended',$3,9999)",[ipd,beds[0].id,ids.receptionist,t]);
  await db.exec('set role authenticated');await as('billing');
  const rows=(await db.query("select * from finance.unbilled_charges where bed_allocation_id is not null and charge_date between $1::date and $2::date",[t,t2])).rows;
  assert.equal(rows.length,2);for(const r of rows)assert.equal(r.unit_price,'200.00');
 });
 await check('A09_restricted_reason_history',async()=>{
  await db.exec('set role authenticated');await as('doctor');const n=(await db.query("select id from clinical.clinical_notes where encounter_id=$1 and author_id=$2 and signed_at is not null limit 1",[ipd,ids.doctor])).rows[0].id;
  await cmd('doctor','clinical','amend_note',{id:n,content:'Correction',reason:'PRIVATE_REASON_FIXTURE'});
  assert.ok((await db.query("select * from clinical.encounter_history where reason='PRIVATE_REASON_FIXTURE'")).rows.length>0);
  await as('admin');assert.equal((await db.query('select * from clinical.encounter_history')).rows.length,0);assert.ok(!JSON.stringify((await db.query('select changes from security.audit_logs')).rows).includes('PRIVATE_REASON_FIXTURE'));
 });
 await check('A10_conditional_NULL_reasons_and_actual_dose',async()=>{
  const i=(await db.query("select i.id from clinical.clinical_order_items i join clinical.clinical_orders o on o.id=i.order_id where o.order_type='medication' limit 1")).rows[0].id;
  await failure(()=>db.query("insert into clinical.medication_administrations(order_item_id,nurse_id,scheduled_at,status)values($1,$2,now(),'held')",[i,ids.nurse]),/administration_details/);
  await failure(()=>db.query("insert into clinical.medication_administrations(order_item_id,nurse_id,scheduled_at,administered_at,status)values($1,$2,now(),now(),'given')",[i,ids.nurse]),/administration_details/);
 });
 await check('A11_lab_document_policy_matches_storage',async()=>{
  const r=(await db.query('select order_item_id from laboratory.lab_results where id=$1',[report])).rows[0];
  const path=ipd+'/lab/'+r.order_item_id+'/regression.pdf';
  await db.exec('set role authenticated');await as('lab');
  await db.query("insert into storage.objects(bucket_id,name)values('patient-documents',$1)",[path]);
  const d=await cmd('lab','common','attach_document',{encounter_id:ipd,order_item_id:r.order_item_id,lab_result_id:report,file_path:path,document_type:'lab_report'});
  assert.equal((await db.query('select id from common.patient_documents where id=$1',[d])).rows.length,1);assert.equal((await db.query('select name from storage.objects where name=$1',[path])).rows.length,1);
  await failure(()=>cmd('lab','common','attach_document',{encounter_id:ipd,file_path:ipd+'/absent.pdf',document_type:'other'}),/outside/);
  await as('billing');assert.equal((await db.query('select name from storage.objects where name=$1',[path])).rows.length,0);
 });
 await check('A12_controlled_values_and_structural_history',async()=>{
  await db.exec('set role authenticated');await failure(()=>cmd('admin','hospital','save_department',{name:'Bad',code:'BAD',status:'banana'}),/department_status/);
  await db.exec('reset role');const rm=(await db.query('select rm.* from hospital.rooms rm join hospital.beds b on b.room_id=rm.id join patient.bed_allocations a on a.bed_id=b.id limit 1')).rows[0];
  const w=(await db.query('select id from hospital.wards where id<>$1 limit 1',[rm.ward_id])).rows[0].id;await failure(()=>db.query('update hospital.rooms set ward_id=$1 where id=$2',[w,rm.id]),/cannot move/);
 });
 await check('A13_cross_department_transfer_rejected_without_loss',async()=>{
  await db.query("update patient.encounters set status='admitted',ended_at=null where id=$1",[ipd]);
  await db.exec('set role authenticated');const d=await cmd('admin','hospital','save_department',{name:'Other',code:'OTHER',status:'active'});const w=await cmd('admin','hospital','save_ward',{name:'Other',department_id:d,status:'active'});const r=await cmd('admin','hospital','save_room',{ward_id:w,room_number:'X',category:'general',daily_rate:'200',status:'active'});const b=await cmd('admin','hospital','save_bed',{room_id:r,bed_number:'X',operational_status:'available'});
  await as('receptionist');const a=(await db.query('select id from patient.bed_allocations where encounter_id=$1 and end_at is null',[ipd])).rows[0].id;
  await failure(()=>cmd('receptionist','patient','transfer_bed',{id:a,bed_id:b,reason:'Denied'}),/Cross-department/);assert.equal((await db.query('select nurse_id from patient.encounters where id=$1',[ipd])).rows[0].nurse_id,ids.nurse);
 });
 await check('A14_fields_roundtrip_and_invalid_values',async()=>{
  const {p,e}=await freshVisit();await cmd('receptionist','patient','update_patient',{id:p,full_name:'Round trip',allergy_status:'unknown',blood_group:'AB+'});
  const n=await cmd('doctor','clinical','save_note',{encounter_id:e,note_type:'consultation',content:'Round trip',diagnosis_data:[{text:'Synthetic',kind:'primary'}]});
  const v=await cmd('nurse','clinical','record_vitals',{encounter_id:e,weight_kg:'70.5',temperature:'37'});
  assert.equal((await db.query('select weight_kg from clinical.vital_signs where id=$1',[v])).rows[0].weight_kg,'70.5');await as('doctor');
  assert.deepEqual((await db.query('select diagnosis_data from clinical.clinical_notes where id=$1',[n])).rows[0].diagnosis_data,[{text:'Synthetic',kind:'primary'}]);
  assert.equal((await db.query('select blood_group from patient.patients where id=$1',[p])).rows[0].blood_group,'AB+');
  await failure(()=>cmd('doctor','clinical','save_note',{encounter_id:e,note_type:'progress',content:'Bad',diagnosis_data:{text:'wrong'}}),/diagnosis_shape/);
  await failure(()=>cmd('nurse','clinical','record_vitals',{encounter_id:e,temperature:'NaN'}),/observation_values|finite_temperature/);
 });
 await testIntegrity({db,cmd,as,ids,dept,ipd,patient,service,report,check,failure,freshVisit});
 await db.exec('reset role');await db.exec(await readFile('docs/DATABASE_CATALOG_REVIEW.sql','utf8'));
 await writeFile('docs/DATABASE_AUDIT_EVIDENCE.json',JSON.stringify({scope:'Local PGlite regression results; no hosted execution',findings:results},null,2)+'\n');
}
if(process.argv[1]?.replaceAll('\\','/').endsWith('/audit_database.mjs'))await import('./test_database.mjs');
