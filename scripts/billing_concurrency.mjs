import assert from 'node:assert/strict';
import {reviewedInvoice} from './local_database.mjs';

// Each loser is observed waiting on the actual PostgreSQL command lock.
export async function billingRaces({db,a,b,staff,dept,register,walkIn,act,cmd,race,setup,prepare}) {
  const p=await register(),other=await register();
  const visit=await cmd('a','patient','create_encounter',walkIn(p,staff.dr));
  const second=await cmd('a','patient','create_encounter',walkIn(other,staff.dr));
  const create=(c,encounter_id)=>act(c,c===a?'bill':'cashier','finance','create_invoice',{encounter_id});
  const [draft,resume]=await race(()=>create(a,visit),()=>create(b,visit));
  assert.equal(resume.value.id,draft.id);
  assert.equal(resume.value.resumed,true);
  const third=await cmd('a','patient','create_encounter',walkIn(await register(),staff.dr));
  const [firstBill,nextBill]=await race(()=>create(a,second),()=>create(b,third));
  assert.notEqual(firstBill.id,nextBill.value.id);
  const pay=(c,patient_id)=>act(c,c===a?'bill':'cashier','finance','record_payment',{patient_id,amount:500});
  const [firstPayment,secondPayment]=await race(()=>pay(a,p),()=>pay(b,other));
  const numbers=async(table,ids)=>{
    const {rows}=await db.query('select display_number from finance.'+table+' where id=any($1)',[ids]);
    assert.equal(new Set(rows.map(r=>r.display_number)).size,ids.length);
    for(const r of rows)assert.match(r.display_number,/^(INV|RCPT)-[0-9]{6}$/);
  };
  await numbers('invoices',[draft.id,firstBill.id,nextBill.value.id]);
  await numbers('payments',[firstPayment.id,secondPayment.value.id]);
  console.log('PASS concurrent draft resume and unique short payment references');

  const procedure=await setup('service',{department_id:dept,type:'procedure',code:'PROC',name:'Test procedure',price:1500});
  const order_id=await cmd('dr','clinical','create_order',{encounter_id:visit,order_type:'procedure',priority:'routine'});
  const item=await cmd('dr','clinical','add_order_item',{order_id,service_id:procedure});
  await cmd('dr','clinical','sign_order',{id:order_id});
  const complete=c=>act(c,'dr','clinical','complete_procedure',{id:item,reason:'Performed in practice'});
  const [,repeated]=await race(()=>complete(a),()=>complete(b));
  assert.match(repeated.error.message,/active signed|completed/);
  const charge=c=>act(c,c===a?'bill':'cashier','finance','add_charge',{invoice_id:draft.id,id:item});
  const [line,duplicate]=await race(()=>charge(a),()=>charge(b));
  assert.match(duplicate.error.message,/already billed/);
  assert.equal((await db.query('select * from finance.invoice_items where order_item_id=$1',[item])).rowCount,1);
  console.log('PASS simultaneous procedure completion and charge claims produce one line');
  const issue=(c,review)=>act(c,c===a?'bill':'cashier','finance','issue_invoice',review);
  const stale=await reviewedInvoice(db,draft.id);
  const [,lost]=await race(()=>act(a,'bill','finance','set_discount',{id:line.id,discount:100}),()=>issue(b,stale));
  assert.match(lost.error.message,/draft changed/);
  assert.equal((await db.query('select * from finance.payment_allocations where invoice_id=$1',[draft.id])).rowCount,0);
  const review=await reviewedInvoice(db,draft.id);
  const abandon=(c,id)=>act(c,c===a?'bill':'cashier','finance','abandon_draft',{id,reason:'Practice abandonment'});
  const [,abandonLost]=await race(()=>issue(a,review),()=>abandon(b,draft.id));
  assert.match(abandonLost.error.message,/open draft/);
  const {rows:[posted]}=await db.query('select * from finance.invoice_dues where id=$1',[draft.id]);
  assert.equal(posted.status,'issued');assert.equal(Number(posted.total),1400);assert.equal(Number(posted.paid),500);
  const {rows:[allocation]}=await db.query('select * from finance.allocation_board where invoice_id=$1',[draft.id]);
  const request=await cmd('bill','finance','request_correction',{id:allocation.id,invoice_id:draft.id,
    payment_id:firstPayment.id,amount:100,kind:'refund',reason:'Counter correction'});
  const approve=(c,key)=>act(c,key,'finance','approve_billing',{id:request,reason:'Receipt checked'});
  const [,late]=await race(()=>approve(a,'cashier'),()=>approve(b,'reviewer'));
  assert.match(late.error.message,/no longer pending/);
  const balance=(await a.query('select * from finance.receipt_board where id=$1',[firstPayment.id])).rows[0];
  assert.deepEqual([balance.allocated,balance.refunded,balance.net_received].map(Number),[400,100,400]);
  console.log('PASS stale issue, issue before abandon, and two approvals apply one correction');

  await prepare('dr',second);
  await cmd('dr','patient','complete_visit',{id:second,disposition:'completed'});
  const fee=await setup('service',{department_id:dept,type:'consultation',code:'VIS',name:'Consultation',price:1500});
  const follow=await setup('service',{department_id:dept,type:'consultation',code:'FOL',name:'Follow up',price:900});
  const req=await cmd('bill','finance','request_split',{id:firstBill.id,reason:'Second statement'});
  const split=await cmd('cashier','finance','approve_billing',{id:req,reason:'Separate invoice confirmed'});
  const add=(c,id,service_id)=>act(c,c===a?'bill':'cashier','finance','add_consultation_charge',{id,service_id});
  const [,conflict]=await race(()=>add(a,firstBill.id,fee),()=>add(b,split,follow));
  assert.match(conflict.error.message,/already has/);
  const abandonedReview=await reviewedInvoice(db,firstBill.id);
  const [,issueLost]=await race(()=>abandon(a,firstBill.id),()=>issue(b,abandonedReview));
  assert.match(issueLost.error.message,/current draft/);
  await add(a,split,follow);
  assert.equal((await db.query('select id from finance.invoice_items where invoice_id=$1 and active_claim',[firstBill.id])).rowCount,0);
  assert.equal((await db.query('select id from finance.invoice_items where invoice_id=$1 and active_claim',[split])).rowCount,1);
  console.log('PASS simultaneous split fees, abandon before issue and exclusive claim release');
}
