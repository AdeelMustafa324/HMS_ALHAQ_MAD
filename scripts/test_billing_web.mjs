// Run with npm run test:billing:web. All sessions and network requests stay on loopback.
import assert from 'node:assert/strict';
import {mkdir,writeFile} from 'node:fs/promises';
import {chromium} from 'playwright-core';

const origin='http://127.0.0.1:5244';
const evidence='build/qa-billing-identity/';
await mkdir(evidence,{recursive:true});
const browser=await chromium.launch({channel:'chrome',headless:true});
let page,staleSave=false,lookup='normal',stage='';
const selected=process.env.HMS_CHECK_GROUP;
const run=group=>!selected||selected===group;
const errors=[],writes=[];
const settle=(ms=360)=>page.waitForTimeout(ms);
const tree=()=>page.locator('body').ariaSnapshot();
const button=name=>page.getByRole('button',{name,exact:typeof name==='string'}).first();
const click=async name=>{await button(name).click();await settle()};
const menu=async name=>{await page.getByRole('menuitem',{name,exact:true}).first().click();await settle()};
const check=async pattern=>{
  // Flutter may still be rebuilding the accessibility tree after the RPC.
  const until=Date.now()+7500;
  let current=await tree();
  while(!pattern.test(current)&&Date.now()<until){
    await settle(100);
    current=await tree();
  }
  assert.match(current,pattern,stage+' '+pattern);
};
const absent=async pattern=>assert.doesNotMatch(await tree(),pattern);
const filter=async name=>{await page.getByRole('checkbox',{name,exact:true}).first().click();await settle(500)};
const screenshot=async name=>{
  if(name!=='failure')await absent(/\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b|\b(?:work_id|review_revision|entry_id|patient_id|order_id|encounter_id|technical references)\b/i);
  await page.screenshot({path:evidence+name+'.png'});
};
const enter=async(name,text)=>{
  await page.getByRole('textbox',{name}).first().click();
  await settle(150);
  await page.keyboard.press('Control+A');
  await page.keyboard.insertText(text);
  await settle(350);
};
const search=async text=>{
  const response=page.waitForResponse(r=>r.url().endsWith('/rpc/search_records') &&
    r.request().method()==='POST' && r.request().postDataJSON().p_search===text);
  const [result]=await Promise.all([response,enter('Search all records',text)]);
  assert.ok(result.ok(),stage+' search failed');
  await result.finished();
  await page.getByRole('button',{name:'Refresh records',disabled:false}).waitFor();
  await settle(150);
};
const summaryResponse=()=>page.waitForResponse(r=>r.url().includes('/notification_summary')&&r.ok());
async function login(name,width=360,height=800){
  if(page)await page.close();
  page=await browser.newPage({viewport:{width,height},serviceWorkers:'block'});
  page.setDefaultTimeout(7500);
  page.on('pageerror',e=>errors.push(e.message));
  page.on('response',r=>{
    if(r.status()>=400&&!(staleSave&&r.status()===400&&r.url().endsWith('/rpc/hms_command'))&&
       !(lookup==='deny'&&r.status()===403&&r.url().includes('/patients?')))errors.push(r.status()+' '+r.url());
  });
  page.on('request',r=>{
    if(r.url().includes('/rpc/hms_command'))writes.push(r.postDataJSON());
    if(r.url().includes('/patient_documents?'))privateReads++;
  });
  await page.route('**/*',async route=>{
    const url=new URL(route.request().url());
    if(url.origin!==origin)return route.abort();
    if(url.pathname.endsWith('/patients')&&url.searchParams.has('id')){
      if(lookup==='deny')return route.fulfill({status:403,contentType:'application/json',body:JSON.stringify({code:'42501',message:'Access denied'})});
      if(lookup==='delay')await new Promise(resolve=>setTimeout(resolve,3600));
    }
    return route.continue();
  });
  await page.addInitScript(()=>{
    // Keep the acceptance run's copy buffer within this page.
    Object.defineProperty(navigator,'clipboard',{configurable:true,value:{
      writeText:async text=>{window.testCopy=text},readText:async()=>window.testCopy||''}});
    document.addEventListener('copy',e=>{
      e.preventDefault();
      const value=e.clipboardData?.getData('text/plain')||window.getSelection()?.toString();
      if(value)window.testCopy=value;
    });
    const create=URL.createObjectURL.bind(URL);
    URL.createObjectURL=object=>{
      if(object.type==='application/pdf')window.lastPrint=object;
      return create(object);
    };
  });
  await page.goto(origin);
  await page.locator('flt-semantics-placeholder').evaluate(e=>e.click());
  await Promise.all([summaryResponse(),button(name).click()]);
  await settle(500);
}
async function navigate(name){
  if(page.viewportSize().width<1000&&name!=='Notifications')await click('Open navigation');
  if(name==='Notifications')name=/^Notifications( \d+)?$/;
  if(!(await button(name).count())){
    await page.mouse.move(100,460);
    await page.mouse.wheel(0,580);
    await settle();
  }
  await Promise.all([summaryResponse(),click(name)]);
  await settle();
}
async function session(role){
  const auth=await fetch(origin+'/auth/v1/token',{method:'POST',body:JSON.stringify({email:role+'@hms.local',password:'local-practice'})});
  assert.equal(auth.status,200);
  const {access_token,user}=await auth.json();
  const list=async(schema,route,body)=>{
    const result=await fetch(origin+'/rest/v1/'+route,{method:body?'POST':'GET',
      headers:{Authorization:'Bearer '+access_token,[body?'Content-Profile':'Accept-Profile']:schema},
      body:body?JSON.stringify(body):undefined});
    const data=await result.json();
    assert.ok(result.ok,data.message);
    return data;
  };
  return {id:user.id,list,save:async(schema,p_action,payload)=>(await list(schema,'rpc/hms_command',
    {p_action,p_payload:{...payload,request_id:crypto.randomUUID()}})).id};
}
let privateReads=0;
const print=async(kind,ref)=>{
  await click('Record actions');await menu('Print '+kind);
  await button('Open PDF').waitFor({timeout:20000});
  const popup=page.waitForEvent('popup');
  await click('Open PDF');
  const tab=await popup;
  const bytes=await page.evaluate(async()=>Array.from(new Uint8Array(await window.lastPrint.arrayBuffer())));
  await tab.close();
  assert.equal(Buffer.from(bytes).subarray(0,5).toString(),'%PDF-');
  await writeFile(evidence+kind+'.pdf',Buffer.from(bytes));
  assert.match(ref,/^(INV|RCPT)-\d+$/);
};
try{
  const desk=await session('receptionist'),doc=await session('doctor'),finance=await session('billing'),
    second=await session('hamza.rauf');
  const [unit]=await desk.list('hospital','departments?code=eq.MED');
  if(run('identity')){
    stage='F06 order review race';
    const patient_id=await desk.save('patient','register_patient',{full_name:'Fictional Test Patient'});
    const encounter_id=await desk.save('patient','create_encounter',{patient_id,department_id:unit.id,doctor_id:doc.id,type:'opd'});
    const [encounter]=await doc.list('patient','encounter_board?id=eq.'+encounter_id);
    const mr=encounter.mr_number;
    const [service]=await doc.list('hospital','services?type=eq.procedure&department_id=eq.'+unit.id);
    await doc.save('clinical','save_note',{encounter_id,note_type:'progress',content:'Practice assessment'});
    await doc.save('clinical','record_vitals',{encounter_id,pulse:80});
    await login('Doctor',360,800);
    stage='F27 create doctor procedure';
    await search(mr);await click('Record actions');await menu('Create order');
    await click('Order type Lab');await menu('Procedure');await click('Save');await settle(500);
    await check(/Procedure draft/);await click('Add item');await check(new RegExp(mr));
    await click('Choose Procedure');await check(/Dressing change/);
    await absent(/Cardiology|Follow-up|Consultation|Blood glucose/i);
    await screenshot('procedure-picker');await click(/Dressing change/);
    await click('Save');await settle(450);
    assert.equal(writes.at(-1).p_action,'add_order_item');
    const {order_id,service_id,quantity}=writes.at(-1).p_payload;
    assert.equal(service_id,service.id);assert.equal(Number(quantity),1);
    const [{id:item}]=await doc.list('clinical','item_board?order_id=eq.'+order_id);
    await check(/Dressing change/);await click('Resume later');
    stage='F06 order review race';
    await navigate('Orders');await search(mr);
    await check(/Fictional Test Patient/);await check(new RegExp(mr));
    await click('Record actions');await menu('Sign order');await check(/Dressing change/);
    const before=writes.length;
    await desk.save('patient','update_patient',{id:patient_id,full_name:'Updated Practice Patient',allergy_status:'unknown'});
    await click('Confirm');
    assert.equal(writes.length,before);
    await check(/Patient details changed/);await check(/Updated Practice Patient/);await absent(/Fictional Test Patient/);
    await screenshot('order-identity-change');
    await click('Confirm');await settle(700);
    assert.equal(writes.at(-1).p_payload.reviewed_visit.mr_number,mr);
    await click('Refresh records');await page.mouse.move(2,2);await settle(950);
    await check(/Updated Practice Patient/);await absent(/Fictional Test Patient/);
    await screenshot('orders-after-refresh');
    for(const title of ['My Patients','Notes and Handover','Vitals and Triage','Orders']){
      stage='U14 '+title;
      await navigate(title);await search('Updated Practice Patient');
      await check(new RegExp(mr));
      await search(mr);await check(/Updated Practice Patient/);
      await search('registered_by');await absent(/Updated Practice Patient/);
    }
    console.log('PASS F06/U14 stale signing stops, current name and MR across four screens, no metadata matches');
    stage='F27 complete procedure once';
    await navigate('Procedures');await search(mr);await click('Complete procedure');
    await enter('Completion note','Performed for practice');await settle(550);await screenshot('procedure-completion');
    await click('Confirm');await settle(500);
    assert.equal((await finance.list('finance','unbilled_charges?order_item_id=eq.'+item)).length,1);
    await absent(/button "Complete procedure"/);
    console.log('PASS F27 doctor chose an active procedure, signed and completed it once');
    stage='U01 slow, denied and recovered names';
    lookup='delay';await navigate('Allergies');await check(/Loading name/);await screenshot('loading-identity');
    await click('Record actions');await absent(/Mark allergy entered in error/);await page.keyboard.press('Escape');
    await settle(3500);await check(/MR-/);await absent(/Loading name/);
    lookup='deny';await click('Refresh records');await page.mouse.move(2,2);await settle(750);await check(/Name unavailable/);
    await screenshot('unavailable-identity');
    lookup='normal';await click('Retry patient lookup');await settle(600);await check(/MR-/);
    await absent(/Name unavailable|Retry patient lookup/);
    console.log('PASS U01 3.6-second delay, denial, disabled action and recovered name plus MR');
    stage='F22 price at first billing';
    const administrator=await session('admin');
    const reprice=price=>administrator.save('hospital','update_service',
      {id:service.id,name:service.name,status:'active',price});
    await reprice(933);
    const bill=await finance.save('finance','create_invoice',{encounter_id});
    const [draft]=await finance.list('finance','invoice_dues?id=eq.'+bill);
    await login('Billing',390,844);await navigate('Invoices');await search(draft.invoice_number);
    await click('Resume draft');await check(/Estimate until added/);await check(/PKR 933.00/);
    await click(/Dressing change/);await check(/The price is fixed/);await screenshot('procedure-charge');
    await click('Save');await settle(550);
    const submitted=writes.at(-1);
    assert.equal(submitted.p_action,'add_charge');assert.equal(submitted.p_payload.id,item);
    assert.equal(Number(submitted.p_payload.expected_price),933);
    await reprice(service.price);
    await check(/Draft charges.*933.00/);await check(/No outstanding services/);
    await click('Review and issue');await check(/Total PKR 933.00/);await click('Confirm');await settle(600);
    const [issued]=await finance.list('finance','invoice_review?id=eq.'+bill);
    assert.deepEqual([issued.status,Number(issued.total),issued.lines.length,Number(issued.lines[0].quantity)],
      ['issued',933,1,1]);
    assert.equal((await finance.list('finance','unbilled_charges?order_item_id=eq.'+item)).length,0);
    console.log('PASS F22 completed procedure appears once, new price binds on add and survives the next tariff');
  }
  if(run('documents')){
    const documents=new Set();
    let expires;
    for(const role of ['Doctor','Nurse','Laboratory']){
      stage='U02 documents '+role;
      await login(role,390,844);
      const reads=privateReads;
      await navigate('Patient Documents');
      await click('Record actions');await menu('View details');
      await check(/Uploaded by/i);await check(/Released/i);await check(/Version/);
      await absent(/file path|\.pdf|technical references|registered by|\/lab\//i);
      assert.equal(privateReads,reads);
      await screenshot('document-'+role.toLowerCase());
      await page.mouse.click(106,292);await page.keyboard.press('Control+A');await settle(150);
      await page.keyboard.press('Control+C');await settle(250);
      const copied=await page.evaluate(()=>window.testCopy||'');
      assert.match(copied,/Uploaded by/i);
      assert.doesNotMatch(copied,/file path|\.pdf|technical references|\/lab\/|[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}/i);
      await click('Close');
      for(let i=1;i<=2;i++){
        await click('Record actions');
        const sign=page.waitForResponse(r=>r.url().includes('/storage/v1/object/sign/patient-documents/')&&r.request().method()==='POST');
        await menu('Open document');
        const result=await sign;assert.ok(result.ok());const {signedURL}=await result.json();
        assert.equal(documents.has(signedURL),false);
        if(!expires)expires=Date.now()+61000;
        documents.add(signedURL);
        const file=await fetch(origin+'/storage/v1'+signedURL);
        assert.equal(Buffer.from(await file.arrayBuffer()).subarray(0,5).toString(),'%PDF-');
        assert.equal(privateReads,reads+i);
      }
    }
    stage='U02 patient details';
    await login('Receptionist',360,800);
    await navigate('Patients');await click('Record actions');await menu('View details');
    await absent(/registered by|technical references|file path/i);await screenshot('patient-details');
    stage='U15 shared settings';
    await login('Administrator',360,800);
    for(const [title,action,help] of [['Rooms','Add room',/Bed capacity limits/],['Departments','Add department',/Department type determines/]]){
      await navigate(title);await click(action);await check(help);await absent(/saved in this browser|only on this device/i);
      await screenshot('shared-'+title.toLowerCase());await click('Cancel');
    }
    stage='U15 create and edit in shared settings';
    await navigate('Rooms');await click('Add room');await click('Choose Ward');
    await click(/East Medical Ward/);
    await enter('Room number','QA-807');await enter('Bed capacity','3');await enter('Daily rate','500');
    await click('Save');await settle(600);await search('QA-807');
    await check(/Bed Capacity\s+3/i);
    await click('Record actions');await menu('Edit room');
    await enter('Bed capacity','5');await click('Save');await settle(550);
    await check(/Bed Capacity\s+5/i);
    await login('Administrator',390,844);await navigate('Rooms');await search('QA-807');
    await check(/Bed Capacity\s+5/i);await absent(/this browser|only on this device|suggested default/i);
    const [room]=await desk.list('hospital','rooms?room_number=eq.QA-807');
    assert.equal(Number(room.bed_capacity),5);
    await screenshot('room-reopened');
    console.log('PASS U15 create and edit shared capacity, second session and desk read agree');
    stage='U02 renew expired document';
    await login('Doctor',390,844);await navigate('Patient Documents');
    if(expires>Date.now())await settle(expires-Date.now());
    const old=documents.values().next().value;
    assert.equal((await fetch(origin+'/storage/v1'+old)).status,404);
    await click('Record actions');
    const again=page.waitForResponse(r=>r.url().includes('/storage/v1/object/sign/patient-documents/')&&r.request().method()==='POST');
    await menu('Open document');
    const {signedURL}=await (await again).json();
    assert.ok(!documents.has(signedURL));
    const renewed=await fetch(origin+'/storage/v1'+signedURL);
    assert.equal(Buffer.from(await renewed.arrayBuffer()).subarray(0,5).toString(),'%PDF-');
    console.log('PASS U02 protected details, reads only on open, expired link denied and renewed');
  }
  if(run('billing')){
    stage='F21 open reviewed invoice';
    const list=await finance.list('finance','invoice_dues?status=eq.draft');
    const bill=list.find(r=>Number(r.total)===1500);
    assert.ok(bill);
    const {mr_number:mr,invoice_number:ref,id,patient_id}=bill;
    const receiptId=await finance.save('finance','record_payment',{patient_id,amount:500});
    const [receipt]=await finance.list('finance','receipt_board?id=eq.'+receiptId);
    const number=receipt.receipt_number;
    await login('Billing',360,800);await navigate('Invoices');await search(ref);
    await check(new RegExp(mr));await check(/PKR 1500\.00/);
    await click('Resume draft');await check(/Outstanding charges/);await screenshot('resume-draft');
    await click('Review and issue');await check(/Total PKR 1500\.00/);
    const [initial]=await finance.list('finance','invoice_review?id=eq.'+id);
    await second.save('finance','set_discount',{id:initial.lines[0].id,discount:100});
    staleSave=true;await click('Confirm');await settle(500);staleSave=false;
    assert.equal(Number(writes.at(-1).p_payload.draft_revision),Number(initial.draft_revision));
    await check(/The draft changed/);await check(/Total PKR 1400\.00/);
    assert.equal((await finance.list('finance','invoice_dues?id=eq.'+id))[0].status,'draft');
    assert.equal(Number((await finance.list('finance','receipt_board?id=eq.'+receiptId))[0].advance),500);
    await screenshot('reconfirm-invoice');await click('Issue updated invoice');await settle(600);
    const [issued]=await finance.list('finance','invoice_dues?id=eq.'+id);
    assert.deepEqual([issued.status,Number(issued.total),Number(issued.paid),Number(issued.due)],['issued',1400,500,900]);
    await check(/PKR 900\.00/);await screenshot('issued-invoice');
    console.log('PASS F21/F24 resumed draft, stale discount blocked before allocation, updated total confirmed');
    stage='F23 request and approve';
    await navigate('Applied Payments');await search(number);
    await check(new RegExp(ref));await check(new RegExp(mr));
    await click('Request correction');await click(/Correction/);await menu('Refund');
    await enter('Amount','200');await enter('Reason','Practice refund confirmed');
    await screenshot('request-refund');await click('Confirm');await settle(600);
    await navigate('Billing Approvals');await search(number);await check(/Pending/i);
    await absent(/button "Approve request"/);
    await login('Second billing staff',390,844);await navigate('Billing Approvals');await search(number);
    await click('Approve request');await check(/PKR 200\.00/);
    await enter('Approval note','Cash handed back and confirmed');await screenshot('approve-refund');
    await click('Confirm');await settle(650);
    const [final]=await finance.list('finance','invoice_dues?id=eq.'+id);
    assert.deepEqual([Number(final.paid),Number(final.due)],[300,1100]);
    const [net]=await finance.list('finance','receipt_review?id=eq.'+receiptId);
    assert.deepEqual([Number(net.refunded),Number(net.net_received)],[200,300]);
    console.log('PASS F23 second billing staff approves the linked partial refund and balances agree');
    stage='U03 invoice and receipt printing';
    await navigate('Invoices');await search(ref);await check(new RegExp(mr));
    await print('invoice',ref);
    await navigate('Invoice Lines');await search(ref);await check(new RegExp(mr));await check(/PKR 1400\.00/);
    await screenshot('invoice-lines');
    await navigate('Dues');await search(mr);await check(new RegExp(ref));await check(/PKR 1100\.00/);
    await login('Receptionist',360,800);await navigate('Collect Payment');await search(number);
    await check(new RegExp(mr));await check(/PKR 300\.00/);await screenshot('receipt');
    await print('receipt',number);
    await writeFile(evidence+'expected.json',JSON.stringify({mr,ref,number,patient:bill.full_name,
      total:final.total,due:final.due,paid:final.paid,amount:net.amount,net:net.net_received,refund:net.refunded}));
    console.log('PASS U03 short reference, patient, MR and amounts on invoice, lines, dues and receipt, both PDFs generated');
  }
  if(run('fees')){
    stage='F25 prepare closed visit';
    // Use an unpaid, completed visit in the disposable seed. The doctor has
    // an active consultation already, so a second simultaneous one is invalid.
    const original=(await finance.list('finance','invoice_dues?status=eq.issued')).find(
      r=>Number(r.total)===1500&&!r.has_allocations&&r.visit_label.includes('OPD'));
    const {encounter_id}=original;
    await finance.save('finance','void_invoice',{id:original.id,reason:'Replace fee on practice invoice'});
    const id=await finance.save('finance','create_invoice',{encounter_id});
    const [bill]=await finance.list('finance','invoice_dues?id=eq.'+id);
    await login('Billing',390,844);await navigate('Invoices');await search(bill.invoice_number);
    await click('Resume draft');await click('Add consultation charge');
    await check(/Booking/);await check(/Existing Fee/i);await check(/Only one consultation/);
    await click('Choose Consultation or follow-up');
    await check(/General Medicine Consultation/);await check(/Follow-up/);await absent(/Dressing change|Cardiology/);
    await click(/General Medicine Follow-up/);await check(/Proposed fee/);await check(/PKR 900.00/);
    await screenshot('visit-fee');await click('Save');await settle(500);
    assert.equal(Number(writes.at(-1).p_payload.expected_price),900);
    assert.equal(Number(writes.at(-1).p_payload.tariff_version),1);
    await check(/Draft charges.*900.00/);await absent(/Add consultation charge/);
    stage='F24 separate draft and abandonment';
    await click('Request split invoice');await enter('Reason','Separate training statement');await click('Confirm');await settle(500);
    await navigate('Billing Approvals');await search(bill.invoice_number);await check(/Pending/i);
    await absent(/button "Approve request"/);
    await login('Second billing staff',390,844);await navigate('Billing Approvals');await search(bill.invoice_number);
    await click('Approve request');await enter('Approval note','Separate bill checked');await click('Confirm');await settle(650);
    const drafts=await finance.list('finance','invoice_dues?status=eq.draft&encounter_id=eq.'+encounter_id);
    assert.equal(drafts.length,2);
    const split=drafts.find(r=>r.id!==id);
    await check(new RegExp(split.invoice_number));await check(new RegExp(bill.invoice_number));
    await check(/No lines yet/);await absent(/Add consultation charge/);
    await screenshot('separate-draft');
    await click('Abandon draft');await enter('Reason','Second statement no longer needed');await click('Confirm');await settle(500);
    assert.equal((await finance.list('finance','invoice_dues?id=eq.'+split.id))[0].status,'abandoned');
    const [kept]=await finance.list('finance','invoice_dues?id=eq.'+id);
    assert.deepEqual([kept.status,Number(kept.total)],['draft',900]);
    console.log('PASS F22/F24/F25 chosen tariff, separate staff split approval, visit fee across drafts and abandonment');
  }
  if(run('draft')){
    stage='F24 new invoice offers resume';
    const drafts=await finance.list('finance','invoice_dues?status=eq.draft');
    const pending=await finance.list('finance','approval_board?status=eq.pending');
    const draft=drafts.find(d=>d.visit_label.includes('Token ') && !pending.some(a=>a.invoice_id===d.id));
    const token=draft.visit_label.match(/Token [0-9]+/)[0];
    await login('Billing',390,844);await navigate('Invoices');await click('New invoice');
    await click('Choose Visit');await page.getByRole('textbox',{name:/Search/}).last().click();await settle(150);await page.keyboard.insertText(draft.mr_number);await settle(750);
    await click(new RegExp(draft.mr_number+'.*'+token+'\\b','i'));await settle(300);
    await check(new RegExp(draft.invoice_number));await check(/Existing drafts/);await check(/Outstanding charges/);
    await screenshot('existing-drafts');await click('Resume draft');
    // A resume reloads the invoice list, the selected draft and its outstanding
    // charges. Wait for the actual dialog and verify the same draft was opened.
    await button('Review and issue').waitFor();
    await check(new RegExp('Draft · '+draft.invoice_number));
    await check(new RegExp(draft.mr_number));await click('Close');
    stage='F26 bed day';
    await navigate('Bed Reconciliation');await check(/Provisional estimate/);await screenshot('bed-day');
    await click('Review admission');await check(/Billing settles/);await click('Done');
    console.log('PASS F24/F26 new invoice offers resume and outstanding charges, provisional day opens admission');
  }
  assert.deepEqual(errors,[]);
  console.log('PASS local billing and identity browser checks');
}catch(error){
  console.error(stage,error.stack?.slice(0,1100));
  if(page){console.log((await tree()).slice(-2500));await screenshot('failure')}
  console.log(errors);process.exitCode=1;
}finally{await browser.close()}
