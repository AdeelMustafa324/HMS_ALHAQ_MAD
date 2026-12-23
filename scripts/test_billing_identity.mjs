// Disposable registration, clinical, billing and upgrade checks for findings 07/08.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {installLocalSchema,upgradePractice,reviewedInvoice} from './local_database.mjs';

const db=await PGlite.create(), dept=randomUUID(), ids={};
const report=async (file,version=126)=>{
  const sql=await readFile('docs/'+file+'.sql','utf8');
  const results=await db.exec(sql.replace('target(revision) as (values (126))','target(revision) as (values ('+version+'))'));
  return results.flatMap(r=>r.rows);
};
const rows=async(sql,args=[])=>(await db.query(sql,args)).rows;
const one=async(sql,args=[])=>(await rows(sql,args))[0];
const as=async user=>{
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[user]]);
};
const command=async(user,schema,action,payload={},key=randomUUID())=>{
  await as(user);
  return (await one('select '+schema+'.hms_command($1,$2::jsonb) result',[action,{...payload,request_id:key}])).result;
};
const act=(user,schema)=>async(...args)=>(await command(user,schema,...args)).id;
const rec=act('desk','patient'), doctor=act('doctor','patient'), care=act('doctor','clinical'),
  admin=act('admin','hospital'), cash=act('billing','finance'), other=act('second','finance');
const service=(name,code,type,price,department_id=dept)=>admin('save_service',{name,code,type,price,department_id,status:'active'});
const person=full_name=>rec('register_patient',{full_name,allergy_status:'unknown'});
const visit=async(p,close=true)=>{
  const id=await rec('create_encounter',{patient_id:p,doctor_id:ids.doctor,department_id:dept,type:'opd'});
  await doctor('call',{id});
  await doctor('start_consultation',{id});
  const note=await care('save_note',{encounter_id:id,note_type:'consultation',content:'Fictional assessment'});
  await care('sign_note',{id:note});
  if(close)await doctor('complete_visit',{id,disposition:'completed'});
  return id;
};
const view=async(table,id,user='billing')=>{
  await as(user); return one('select * from '+table+' where id=$1',[id]);
};
const find=async(user,schema,table,term,filters={},offset=0)=>{
  await as(user);return (await rows('select * from security.search_records($1,$2,$3,$4,$5)',[schema,table,term,offset,filters])).map(r=>r.search_records);
};
const review=async id=>{await as('billing');return reviewedInvoice(db,id);};
const newBill=encounter_id=>cash('create_invoice',{encounter_id});
const fee=(id,service_id,data)=>cash('add_consultation_charge',{id,service_id,...data});
const issue=async id=>cash('issue_invoice',await review(id));
const receipt=(patient_id,amount)=>cash('record_payment',{patient_id,amount});
const reject=assert.rejects;
const count=async(table,where,args)=>(await one('select count(*)::int n from '+table+' where '+where,args)).n;
let groups=0;
const check=async(name,fn)=>{
  try{await fn(); console.log('PASS',++groups,name);}
  catch(e){console.error('FAIL',name,e.message,e.where||'',e.detail||'');throw e;}
};
try{
  await installLocalSchema(db,{through:123});
  await db.query("insert into hospital.departments(id,name,code,status)values($1,'General Medicine','MED','active')",[dept]);
  await db.exec('begin');
  for(const [user,role] of Object.entries({admin:'admin',desk:'receptionist',doctor:'doctor',other:'doctor',
    billing:'billing',second:'billing',nurse:'nurse',head:'head_nurse',lab:'lab'})){
    const id=ids[user]=randomUUID();
    await db.query('insert into auth.users(id)values($1)',[id]);
    await db.query("insert into security.profiles(id,username,full_name,roles,department_id,status)values($1,$2,$2,$3,$4,'active')",[id,user,[role],dept]);
    if(role==='doctor')await db.query("insert into security.doctors(id,specialization,registration_number,availability_status)values($1,'General Medicine',$2,'available')",[id,'REG-'+user]);
  }
  await db.exec('commit');
  const consult=await service('Consultation','CONS','consultation',1500);
  const follow=await service('Follow up','FOLLOW','consultation',900);
  const same=await service('Same price visit','SAME','consultation',1500);
  const procedure=await service('Dressing change','DRESS','procedure',600);
  await check('U03 · populated 123 upgrade, old printed references, unchanged totals and repeat startup',async()=>{
    const p=await person('Prior Posting'),e=await visit(p),id=await newBill(e);
    const line=await fee(id,consult);
    await cash('issue_invoice',{id});
    const payment=await receipt(p,500);
    const original=await view('finance.invoices',id),prior=await view('finance.payments',payment);
    assert.equal(original.invoice_number,'INV-'+id.replaceAll('-','').toUpperCase());
    // Revision 123 permitted two visit fees and extra drafts. Retain both
    // histories during migration, require reconciliation before issue.
    const priorVisit=await visit(await person('Legacy Split'));
    const retained=await newBill(priorVisit),duplicate=await newBill(priorVisit);
    await fee(retained,consult);await fee(duplicate,follow);
    await db.exec('reset role');
    const baseline=await report('POST_MIGRATION_CHECK',123);
    assert.equal(baseline.length,19);assert.deepEqual(baseline.filter(c=>!c.passed),[]);
    const preflight=await report('BILLING_UPGRADE_CHECK');
    assert.equal(preflight.length,16);
    assert.deepEqual(preflight.filter(r=>r.category==='review'&&Number(r.affected)>0).map(r=>r.finding).sort(),
      ['visits with multiple consultation or follow-up fees','visits with multiple drafts']);
    await upgradePractice(db);await upgradePractice(db);
    const check=await report('POST_MIGRATION_CHECK');
    assert.equal(check.length,19);assert.deepEqual(check.filter(c=>!c.passed),[]);
    assert.deepEqual((await report('BILLING_RECONCILIATION')).filter(r=>Number(r.exceptions)).map(r=>r.finding),
      ['more than one active visit fee']);
    await reject(issue(retained),/one consultation/);
    await cash('abandon_draft',{id:duplicate,reason:'Resolve two fees on the pre-upgrade visit'});
    await issue(retained);
    assert.equal(Number((await view('finance.invoice_dues',retained)).total),1500);
    assert.equal(Number((await view('finance.invoice_dues',duplicate)).total),900);
    const bill=await view('finance.invoice_review',id),paid=await view('finance.receipt_review',payment);
    assert.equal((await view('finance.invoices',id)).invoice_number,original.invoice_number);
    assert.equal((await view('finance.payments',payment)).receipt_number,prior.receipt_number);
    assert.equal(Number(bill.total),1500);assert.equal(Number(bill.due),1000);
    assert.equal(Number(paid.allocated),500);assert.equal(paid.allocations[0].invoice_number,bill.invoice_number);
    assert.match(bill.invoice_number,/^INV-\d{6}$/);assert.match(paid.receipt_number,/^RCPT-\d{6}$/);
    for(const ref of [original.invoice_number,bill.invoice_number]){
      assert.equal((await find('billing','finance','invoice_dues',ref))[0].id,id);
      assert.equal((await find('billing','finance','line_board',ref))[0].id,line);
      assert.equal((await find('billing','finance','outstanding_dues',ref))[0].id,id);
    }
    for(const ref of [prior.receipt_number,paid.receipt_number]){
      assert.equal((await find('desk','finance','receipt_board',ref))[0].id,payment);
    }
    assert.equal((await find('billing','finance','invoice_dues',id)).length,0);
    assert.equal((await view('finance.line_board',line)).price_basis,'historical');
    assert.equal((await view('finance.line_board',line)).priced_at,null);
  });
  await check('A2 · apply cash to a reviewed invoice and retain only the excess as an advance',async()=>{
    const p=await person('Cash Control'),e=await visit(p),id=await newBill(e);
    await fee(id,consult);await issue(id);
    const payment=await receipt(p,1700);
    const invoice=await view('finance.invoice_dues',id);
    const paid=await view('finance.receipt_board',payment,'desk');
    assert.deepEqual([invoice.total,invoice.paid,invoice.due].map(Number),[1500,1500,0]);
    assert.deepEqual([paid.amount,paid.allocated,paid.advance].map(Number),[1700,1500,200]);
    assert.equal(await count('finance.outstanding_dues','encounter_id=$1',[e]),0);
  });
  await check('F21 · stale discount, advance protection, exact confirmation and retry',async()=>{
    const p=await person('Draft Review'),e=await visit(p),id=await newBill(e),advance=await receipt(p,750);
    const line=await fee(id,consult),snapshot=await review(id);
    assert.equal(Number(snapshot.reviewed_total),1500);
    await other('set_discount',{id:line,discount:100});
    await reject(cash('issue_invoice',snapshot),/draft changed/);
    await reject(cash('issue_invoice',{id}),/draft changed/);
    assert.equal((await view('finance.invoice_dues',id)).status,'draft');
    assert.equal(Number((await view('finance.receipt_board',advance)).advance),750);
    const current=await review(id);
    assert.equal(Number(current.reviewed_total),1400);
    await reject(cash('issue_invoice',{...current,reviewed_total:1500}),/draft changed/);
    const key=randomUUID();
    for(let i=0;i<2;i++)assert.equal(await cash('issue_invoice',current,key),id);
    await reject(cash('issue_invoice',current),/current draft/);
    assert.equal(await count('finance.payment_allocations','invoice_id=$1',[id]),1);
    const final=await view('finance.invoice_dues',id);
    assert.deepEqual([final.total,final.paid,final.due].map(Number),[1400,750,650]);
  });
  await check('F21/F25 · same-total replacement, repeated code, mixed class and separate draft',async()=>{
    const e=await visit(await person('Equal Rate')),id=await newBill(e);
    const first=await fee(id,consult),snapshot=await review(id);
    await reject(fee(id,consult),/already/);
    await reject(fee(id,follow),/one visit fee/);
    const request=await cash('request_split',{id,reason:'Two statements'});
    await reject(cash('approve_billing',{id:request,reason:'Self review'}),/different billing/);
    await reject(command('desk','finance','approve_billing',{id:request,reason:'Desk'}),/authorized/);
    const key=randomUUID(),decision={id:request,reason:'Confirmed separate statements'};
    const split=await other('approve_billing',decision,key);
    assert.equal(split,await other('approve_billing',decision,key));
    assert.notEqual(split,id);
    await reject(fee(split,follow),/one visit fee/);
    await cash('remove_invoice_line',{id:first,reason:'Changed visit classification'});
    await fee(id,same);
    assert.equal((await review(id)).reviewed_total,snapshot.reviewed_total);
    await reject(cash('issue_invoice',snapshot),/draft changed/);
    await issue(id);
    await reject(fee(split,follow),/already/);
  });
  await check('F23 · partial credit, reapply, cash refund, reversal, denial, replay and paid-void guard',async()=>{
    const p=await person('Correction Example'),e=await visit(p),id=await newBill(e);
    await fee(id,consult);await issue(id);
    const payment_id=await receipt(p,500);
    const allocation=await one('select * from finance.allocation_board where payment_id=$1',[payment_id]);
    const payload={id:allocation.id,invoice_id:id,payment_id,kind:'credit',amount:150,reason:'Move to patient advance'};
    const totals=async expected=>{
      const bill=await view('finance.invoice_dues',id);
      const r=await view('finance.receipt_review',payment_id,'desk');
      assert.deepEqual([bill.paid,bill.due,r.amount,r.allocated,r.advance,r.net_received,r.refunded,r.reversed].map(Number),expected);
      assert.equal(Number(r.allocations[0].amount),Number(bill.paid));
    };
    await reject(command('desk','finance','request_correction',payload),/authorized/);
    for(const amount of [0,-1,0.001,501,'NaN'])await reject(cash('request_correction',{...payload,amount}),/amount/);
    await reject(cash('request_correction',{...payload,reason:' '}),/reason/);
    const key=randomUUID();
    const req=await cash('request_correction',payload,key);
    assert.equal(await cash('request_correction',payload,key),req);
    await reject(cash('request_correction',{...payload,amount:100},key),/retry differs/);
    await reject(other('request_correction',payload),/already pending/);
    await reject(cash('approve_billing',{id:req,reason:'Self'}),/different billing/);
    await reject(command('doctor','finance','approve_billing',{id:req,reason:'Not authorized'}),/authorized/);
    await totals([500,1000,500,500,0,500,0,0]);
    const decision={id:req,reason:'Checked original receipt'},decisionKey=randomUUID();
    for(let i=0;i<2;i++)assert.equal(await other('approve_billing',decision,decisionKey),req);
    await reject(other('approve_billing',decision),/no longer pending/);
    await totals([350,1150,500,350,150,500,0,0]);
    await reject(cash('allocate_payment',{id:payment_id,invoice_id:id,amount:151}),/exceeds/);
    await cash('allocate_payment',{id:payment_id,invoice_id:id,amount:150});
    await totals([500,1000,500,500,0,500,0,0]);
    const refund=await cash('request_correction',{...payload,kind:'refund',amount:200,reason:'Cash returned'});
    await other('approve_billing',{id:refund,reason:'Receipt and cash confirmed'});
    await totals([300,1200,500,300,0,300,200,0]);
    await reject(cash('request_correction',{...payload,amount:301}),/exceeds/);
    const reversal=await cash('request_correction',{...payload,kind:'reversal',amount:300,reason:'Correct wrong entry'});
    await other('approve_billing',{id:reversal,reason:'Correction checked'});
    await totals([0,1500,500,0,0,0,200,300]);
    await reject(cash('request_correction',{...payload,amount:1}),/exceeds/);
    await reject(cash('void_invoice',{id,reason:'Original payment'}),/has payments/);
    await reject(cash('allocate_payment',{id:payment_id,invoice_id:id,amount:1}),/exceeds/);
    await as('desk');assert.equal(await count('finance.approvals','true',[]),0);
    await as('billing');
    assert.equal(await count('finance.approval_board',"payment_id=$1 and status='approved'",[payment_id]),3);
    await reject(db.query('delete from finance.approvals where id=$1',[req]),/permission/);
    await db.exec('reset role');
    await db.exec("select set_config('request.jwt.claim.sub','',false)");
    for(const role of ['none','service_role']){
      await db.exec(role==='none'?'reset role':'set role service_role');
      const balance=await one('select due,paid from finance.invoice_dues where id=$1',[id]);
      assert.deepEqual([Number(balance.due),Number(balance.paid)],[1500,0]);
    }
    await as('other');
    assert.equal(await count('finance.adjustment_totals()','true',[]),0);
    await db.exec('reset role');
    await reject(db.query("update finance.approvals set reason='Changed' where id=$1",[req]),/cannot be edited/);
    assert.equal(await count('security.audit_logs',"record_key=$1 and action='command'",[decisionKey]),1);
  });
  await check('F24 · resume, split, rejected request, retained draft history and source release',async()=>{
    const e=await visit(await person('Resume Example')),bill=await newBill(e);
    const resumed=await command('second','finance','create_invoice',{encounter_id:e});
    assert.equal(resumed.resumed,true);assert.equal(resumed.id,bill);
    const id=await cash('request_split',{id:bill,reason:'Split the statements'});
    await other('reject_billing',{id,reason:'No split requested'});
    await reject(other('approve_billing',{id,reason:'Late review'}),/no longer pending/);
    assert.equal(await count('finance.invoices','encounter_id=$1',[e]),1);
    const next=await cash('request_split',{id:bill,reason:'Second statement required'});
    const split=await other('approve_billing',{id:next,reason:'Two statements confirmed'});
    const line=await fee(split,consult),before=await view('finance.invoice_dues',bill);
    await reject(cash('abandon_draft',{id:split}),/reason/);
    const stale=await review(split);
    await cash('abandon_draft',{id:split,reason:'Created in error'});
    const abandoned=await view('finance.invoice_dues',split);
    assert.equal(abandoned.status,'abandoned');assert.equal(abandoned.abandon_reason,'Created in error');
    assert.equal(Number(abandoned.due),0);assert.equal(Number(abandoned.total),1500);
    assert.deepEqual(await view('finance.invoice_dues',bill),{...before,existing_fee:null});
    await reject(cash('issue_invoice',stale),/draft/);
    await reject(cash('remove_invoice_line',{id:line,reason:'Remove'}),/draft|eligible/);
    assert.equal((await view('finance.invoice_items',line)).active_claim,false);
    await fee(bill,consult);await issue(bill);
    await reject(cash('abandon_draft',{id:bill,reason:'Too late'}),/draft/);
  });
  await check('F06/U14 · corrected name, similar names, current visit label, MR, filtered pages and RLS',async()=>{
    const p=await person('Identity Patient'),e=await visit(p,false);
    const before=await view('patient.encounter_board',e,'doctor');
    await care('record_vitals',{encounter_id:e,pulse:78});
    const id=await care('create_order',{encounter_id:e,order_type:'nursing_task',priority:'routine'});
    await care('add_order_item',{order_id:id,instructions:'Synthetic check'});
    const old={id:e,full_name:before.full_name,mr_number:before.mr_number};
    await rec('update_patient',{id:p,full_name:'Corrected Example',allergy_status:'unknown'});
    await reject(care('sign_order',{id,reviewed_visit:old}),/Patient details changed/);
    await reject(care('create_order',{encounter_id:e,order_type:'lab',priority:'routine',reviewed_visit:old}),/Patient details changed/);
    const now=await view('patient.encounter_board',e,'doctor');
    await care('sign_order',{id,reviewed_visit:{...old,full_name:now.full_name}});
    const similar=await person('Corrected Example Two');
    const elsewhere=await rec('create_encounter',{patient_id:similar,doctor_id:ids.other,department_id:dept,type:'opd'});
    await act('other','clinical')('create_order',{encounter_id:elsewhere,order_type:'lab',priority:'routine'});
    const extra=await person('Corrected Example Three');
    const another=await rec('create_encounter',{patient_id:extra,doctor_id:ids.doctor,department_id:dept,type:'opd'});
    await care('create_order',{encounter_id:another,order_type:'lab',priority:'routine'});
    assert.equal((await find('doctor','clinical','order_directory','Corrected Example')).length,2);
    for(const table of ['order_directory','note_board','observation_board','clinical_orders','vital_signs','clinical_notes']){
      const [display]=await find('doctor','clinical',table,now.full_name,{encounter_id:e});
      assert.equal(display.mr_number,now.mr_number,table);
      assert.ok(display.visit_label.includes('OPD'));
      for(const term of [now.mr_number,display.visit_label]){
        assert.equal((await find('doctor','clinical',table,term,{encounter_id:e}))[0].id,display.id);
        assert.equal((await find('other','clinical',table,term,{encounter_id:e})).length,0);
      }
      for(const term of [before.full_name,'registered_by','encounter_id',e])
        assert.equal((await find('doctor','clinical',table,term)).length,0,table+' '+term);
      assert.equal((await find('doctor','clinical',table,now.mr_number,{},1)).length,0);
    }
    assert.equal((await find('doctor','patient','encounter_board',now.mr_number))[0].full_name,now.full_name);
    await care('stop_order',{id,reason:'End fixture'});await doctor('complete_visit',{id:e,disposition:'completed'});
  });
  await check('F27/F22 · procedure authorization, one completion, price at billing, reissue and cancellation',async()=>{
    const p=await person('Procedure Example'),e=await visit(p,false);
    const origin={encounter_id:e,order_type:'procedure',priority:'routine'};
    const outsider=await admin('save_department',{name:'Other Clinic',code:'OUT',status:'active'});
    const wrong=await service('Outside procedure','OUTP','procedure',10,outsider);
    await reject(command('nurse','clinical','create_order',origin),/authorized/);
    await reject(command('other','clinical','create_order',origin),/assigned/);
    const order_id=await care('create_order',origin);
    for(const service_id of [wrong,consult,null])await reject(care('add_order_item',{order_id,service_id}),/active procedure/);
    await reject(care('add_order_item',{order_id,service_id:procedure,quantity:2}),/once/);
    const id=await care('add_order_item',{order_id,service_id:procedure});
    const done={id,reason:'Training completed'};
    await reject(care('add_order_item',{order_id,service_id:procedure}),/already/);
    await reject(care('complete_procedure',done),/active signed/);
    const price=(price,status='active')=>admin('update_service',{id:procedure,name:'Dressing change',price,status});
    await price(600,'inactive');
    await reject(care('sign_order',{id:order_id}),/active procedure/);
    await price(600);await care('sign_order',{id:order_id});
    assert.equal((await view('clinical.procedure_board',id,'doctor')).service_name,'Dressing change');
    await reject(doctor('complete_visit',{id:e,disposition:'completed'}),/procedure/);
    assert.equal(await view('clinical.procedure_board',id,'other'),undefined);
    assert.equal(await view('laboratory.pending_orders',id,'lab'),undefined);
    assert.equal(await view('finance.unbilled_charges',id),undefined);
    for(const user of ['other','nurse','billing','lab'])
      await reject(command(user,'clinical','complete_procedure',done),/assigned|authorized/);
    const key=randomUUID();
    await price(600,'inactive');await reject(care('complete_procedure',done),/active procedure/);
    await price(600);
    assert.equal(await care('complete_procedure',done,key),id);
    assert.equal(await care('complete_procedure',done,key),id);
    await reject(care('complete_procedure',done),/active signed/);
    assert.equal((await view('clinical.order_directory',order_id,'doctor')).status,'completed');
    assert.equal((await view('clinical.item_board',id,'doctor')).performed_by,ids.doctor);
    const row=await view('finance.unbilled_charges',id);
    assert.equal(Number(row.quantity),1);assert.equal(Number(row.unit_price),600);
    const invoice_id=await newBill(e);
    await price(933);
    await reject(cash('add_charge',{id,invoice_id,expected_price:600,tariff_version:row.tariff_version}),/tariff changed/);
    const current=await view('finance.unbilled_charges',id);
    assert.equal(Number(current.unit_price),933);assert.equal(Number(current.tariff_version),2);
    const line=await cash('add_charge',{id,invoice_id,expected_price:933,tariff_version:current.tariff_version});
    await reject(cash('add_charge',{id,invoice_id}),/already billed/);
    const bound=await view('finance.line_board',line);assert.ok(bound.priced_at);
    assert.equal(Number(bound.tariff_version),2);assert.equal(bound.price_basis,'billing');
    await price(1200);
    await issue(invoice_id);
    assert.equal(Number((await view('finance.invoice_dues',invoice_id)).total),933);
    await cash('void_invoice',{id:invoice_id,reason:'Statement corrected'});
    assert.equal(Number((await view('finance.unbilled_charges',id)).unit_price),933);
    const replacement=await newBill(e);
    const next=await cash('add_charge',{id,invoice_id:replacement});
    const reissued=await view('finance.line_board',next);
    assert.equal(Number(reissued.unit_price),933);
    assert.deepEqual(reissued.priced_at,bound.priced_at);
    assert.equal(reissued.tariff_version,bound.tariff_version);
    await issue(replacement);
    const stopped=await care('create_order',origin);
    const noCharge=await care('add_order_item',{order_id:stopped,service_id:procedure});
    await care('sign_order',{id:stopped});await care('stop_order',{id:stopped,reason:'No longer needed'});
    await reject(care('complete_procedure',{...done,id:noCharge}),/active signed/);
    assert.equal(await view('finance.unbilled_charges',noCharge),undefined);
    const task=await care('create_order',{...origin,order_type:'nursing_task'});
    await reject(care('add_order_item',{order_id:task,service_id:procedure,instructions:'Invalid route'}),/doctor procedure/);
    await care('cancel_order',{id:task});
    await doctor('complete_visit',{id:e,disposition:'completed'});
  });
  await check('F26/U15 · shared setup, reservation, discharge estimate, transfer maximum and next-day settlement',async()=>{
    const ward_id=await admin('save_ward',{name:'Practice ward',department_id:dept,head_nurse_id:ids.head,status:'active'});
    const makeBed=async(room_number,daily_rate)=>{
      const input={room_number,daily_rate,category:'general',ward_id,bed_capacity:3,status:'active'};
      const created=await command('admin','hospital','save_room',input);
      assert.equal(created.bed_capacity,3);
      const edited=await command('admin','hospital','save_room',{...input,id:created.id,bed_capacity:5});
      assert.equal(edited.bed_capacity,5);
      assert.equal((await view('hospital.rooms',created.id,'desk')).bed_capacity,5);
      return admin('save_bed',{bed_number:room_number,room_id:created.id,operational_status:'available'});
    };
    const first=await makeBed('101',550),second=await makeBed('102',970);
    const p=await person('Bed Day Example');
    const encounter_id=await doctor('approve_admission',{id:await visit(p,false),reason:'Synthetic stay',
      expected_ward_type:'general',admission_urgency:'routine'});
    const id=await rec('allocate_bed',{encounter_id,bed_id:first});
    await as('billing');
    const days=()=>rows('select * from finance.bed_reconciliation where encounter_id=$1',[encounter_id]);
    assert.equal((await days()).length,0);
    await rec('occupy_bed',{id});
    const transfer=await rec('transfer_bed',{id,bed_id:second,reason:'Training move'});
    const summary=await care('save_note',{encounter_id,note_type:'discharge_summary',content:'Discharge fixture'});
    await care('sign_note',{id:summary});
    assert.equal(Number((await view('patient.checkout_bed',encounter_id,'doctor')).unit_price),970);
    await doctor('discharge',{id:encounter_id});await rec('release_bed',{id:transfer});
    await as('billing');
    const [estimate]=await days();assert.equal(estimate.provisional,true);assert.equal(Number(estimate.unit_price),970);
    assert.equal(estimate.responsible,'Billing');assert.equal(estimate.bed_allocation_id,transfer);
    assert.equal(await count('finance.unbilled_charges','encounter_id=$1',[encounter_id]),0);
    const invoice_id=await newBill(encounter_id);
    await reject(cash('add_charge',{invoice_id,id:estimate.id}),/already billed|another encounter/);
    // A same-day readmission at the lower rate must have an estimate at
    // checkout but cannot create a second day or replace the winning stay.
    const again=await doctor('approve_admission',{id:await visit(p,false),reason:'Second synthetic stay',
      expected_ward_type:'general',admission_urgency:'routine'});
    const allocation=await rec('allocate_bed',{encounter_id:again,bed_id:first});
    assert.equal(await view('patient.checkout_bed',again,'desk'),undefined);
    await rec('occupy_bed',{id:allocation});
    assert.equal(Number((await view('patient.checkout_bed',again,'doctor')).unit_price),970);
    assert.equal(Number((await view('patient.checkout_bed',again,'desk')).unit_price),970);
    const repeatSummary=await care('save_note',{encounter_id:again,note_type:'discharge_summary',content:'Second stay note'});
    await care('sign_note',{id:repeatSummary});await doctor('discharge',{id:again});await rec('release_bed',{id:allocation});
    assert.equal(await count('finance.bed_reconciliation','patient_id=$1',[p]),1);
    // Shift only the occupied intervals of both synthetic stays back a local day.
    await db.exec('reset role');
    await db.query("update patient.bed_allocations set start_at=start_at-interval '1 day',occupied_at=occupied_at-interval '1 day',end_at=end_at-interval '1 day' where encounter_id in ($1,$2)",[encounter_id,again]);
    await as('billing');
    assert.equal(await count('finance.bed_reconciliation','patient_id=$1',[p]),1);
    const finalized=await days();
    assert.equal(finalized.length,1);
    assert.equal(finalized[0].provisional,false);assert.equal(finalized[0].charge_state,'Ready to bill');
    assert.equal(finalized[0].bed_allocation_id,transfer);
    const [source]=await rows('select * from finance.unbilled_charges where encounter_id=$1',[encounter_id]);
    assert.equal(source.id,finalized[0].id);assert.equal(Number(source.unit_price),970);
    await cash('add_charge',{id:source.id,invoice_id});
    assert.equal((await days())[0].charge_state,'Awaiting issue');
    await cash('abandon_draft',{id:invoice_id,reason:'Replace draft'});
    assert.equal(await count('finance.unbilled_charges','encounter_id=$1',[encounter_id]),1);
    const replacement=await newBill(encounter_id);
    await cash('add_charge',{id:source.id,invoice_id:replacement});
    await issue(replacement);
    assert.equal((await days()).length,0);
    assert.equal(Number((await view('finance.invoice_dues',replacement)).due),970);
    assert.equal(await count('finance.unbilled_charges','encounter_id=$1',[encounter_id]),0);
  });
  await check('F22/F23 · new consultation price, held credit, stale decision and no re-spending refunded cash',async()=>{
    const p=await person('Cash Guard'),e=await visit(p),id=await newBill(e);
    const update=price=>admin('update_service',{id:same,name:'Same price visit',price,status:'active'});
    await update(1800);
    await reject(fee(id,same,{expected_price:1500,tariff_version:1}),/tariff changed/);
    await fee(id,same,{expected_price:1800,tariff_version:2});await update(2200);await issue(id);
    assert.equal(Number((await view('finance.invoice_dues',id)).total),1800);
    await cash('void_invoice',{id,reason:'Reissue this statement'});
    const next=await newBill(e);
    assert.equal(Number((await one('select price from finance.fee_choices where encounter_id=$1 and id=$2',[e,same])).price),1800);
    await fee(next,same);await issue(next);
    const payment_id=await receipt(p,1800);
    const [row]=await rows('select * from finance.allocation_board where payment_id=$1',[payment_id]);
    const correction=(kind,amount)=>cash('request_correction',{id:row.id,invoice_id:next,payment_id,kind,amount,reason:'Correction test'});
    const approve=id=>other('approve_billing',{id,reason:'Original receipt reviewed'});
    await approve(await correction('credit',500));
    const pending=await correction('refund',100);
    await cash('allocate_payment',{id:payment_id,invoice_id:next,amount:200});
    await reject(approve(pending),/applied amount changed/);
    await other('reject_billing',{id:pending,reason:'Balance changed'});
    await approve(await correction('refund',1500));
    const secondVisit=await visit(p);
    const secondBill=await newBill(secondVisit);
    await fee(secondBill,consult);await issue(secondBill);
    const after=await view('finance.invoice_dues',secondBill);
    assert.equal(Number(after.paid),300);
    const cashRow=await view('finance.receipt_board',payment_id);
    assert.equal(Number(cashRow.net_received),300);assert.equal(Number(cashRow.advance),0);
    assert.equal(Number((await view('finance.invoice_dues',next)).due),1800);
  });
  await check('U02 · path-free lists, authorized on-demand access and unrelated staff denial',async()=>{
    const e=await visit(await person('Document Review'),false);
    const file_path=e+'/'+randomUUID().replaceAll('-','')+'.pdf';
    await db.exec('reset role');
    await db.query("insert into storage.objects(bucket_id,name)values('patient-documents',$1)",[file_path]);
    const id=await command('doctor','common','attach_document',{encounter_id:e,document_type:'referral',file_path});
    const summary=await view('common.document_board',id.id,'doctor');
    assert.equal(summary.report_title,'Referral');assert.equal(summary.uploader_name,'doctor');
    assert(!('file_path' in summary));assert(!JSON.stringify(summary).includes(file_path));
    assert.equal((await view('common.patient_documents',id.id,'doctor')).file_path,file_path);
    assert.equal((await find('doctor','common','document_board',file_path)).length,0);
    for(const role of ['other','billing','lab']){
      assert.equal(await view('common.document_board',id.id,role),undefined);
      assert.equal(await view('common.patient_documents',id.id,role),undefined);
      assert.equal(await count('storage.objects','name=$1',[file_path]),0);
    }
  });
  await check('Revision 126 · independent reconciliation of claims, tariffs, references and adjusted cash',async()=>{
    await db.exec("reset role;select set_config('request.jwt.claim.sub','',false)");
    const checks=await report('BILLING_RECONCILIATION');
    assert.equal(checks.length,11);
    assert.deepEqual(checks.filter(c=>Number(c.exceptions)!==0),[]);
    const findings=await report('FINDINGS_RECHECK');
    assert.equal(new Set(findings.map(row=>row.issue)).size,11);
    assert.equal(findings.length,19);
    assert.deepEqual(findings.filter(row=>['D01','D02','D10'].includes(row.issue)&&Number(row.affected)),[]);
  });
  console.log('PASS all',groups,'billing and identity groups');
}catch(e){
  console.error(e.message,e.where??'',e.stack?.split('\n').slice(1,6).join('\n'));
  process.exitCode=1;
}finally{await db.close()}
