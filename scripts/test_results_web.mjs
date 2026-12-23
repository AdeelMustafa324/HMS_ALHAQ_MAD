// Run with npm run test:results:web. All sessions and network requests stay on loopback.
import assert from 'node:assert/strict';
import {mkdir} from 'node:fs/promises';
import {chromium} from 'playwright-core';

const origin='http://127.0.0.1:5244';
const evidence='build/qa-findings/';
await mkdir(evidence,{recursive:true});
const browser=await chromium.launch({channel:'chrome',headless:true});
let page,staleSave=false,offline=false,stage='';
const errors=[],writes=[];
const settle=(ms=360)=>page.waitForTimeout(ms);
const tree=()=>page.locator('body').ariaSnapshot();
const button=name=>page.getByRole('button',{name,exact:typeof name==='string'}).first();
const click=async name=>{await button(name).click();await settle()};
const menu=async name=>{await page.getByRole('menuitem',{name,exact:true}).first().click();await settle()};
const check=async pattern=>{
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
const search=async text=>{await enter('Search all records',text);await settle(550)};
const summaryResponse=()=>page.waitForResponse(r=>r.url().includes('/notification_summary')&&r.ok());
async function login(name,width=360,height=800){
  if(page)await page.close();
  page=await browser.newPage({viewport:{width,height},serviceWorkers:'block'});
  page.setDefaultTimeout(7500);
  page.on('pageerror',e=>errors.push(e.message));
  page.on('response',r=>{
    if(r.status()>=400&&!(staleSave&&r.status()===400&&r.url().endsWith('/rpc/hms_command'))&&
       !(offline&&r.status()===400&&r.url().includes('/notification_summary')))errors.push(r.status()+' '+r.url());
  });
  page.on('request',r=>{if(r.url().includes('/rpc/hms_command'))writes.push(r.postDataJSON())});
  await page.route('**/*',route=>{
    const url=new URL(route.request().url());
    if(url.origin!==origin)return route.abort();
    if(offline&&url.pathname.endsWith('/notification_summary'))return route.fulfill({
      status:400,contentType:'application/json',body:JSON.stringify({message:'Simulated refresh error',code:'P0001'}),
    });
    return route.continue();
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
try{
  stage='create fictional visit';
  const desk=await session('receptionist'),doc=await session('doctor'),author=await session('lab'),verify=await session('verifier');
  const [unit]=await desk.list('hospital','departments?code=eq.MED');
  const [service]=await author.list('hospital','services?code=eq.LAB-PLT');
  const patient_id=await desk.save('patient','register_patient',{full_name:'Fictional Lab Review'});
  const encounter_id=await desk.save('patient','create_encounter',{patient_id,doctor_id:doc.id,department_id:unit.id,type:'opd'});
  const [{mr_number:mr}]=await desk.list('patient','encounter_board?id=eq.'+encounter_id);
  const order=async()=>{
    const order_id=await doc.save('clinical','create_order',{encounter_id,order_type:'lab',priority:'urgent'});
    const item=await doc.save('clinical','add_order_item',{order_id,service_id:service.id,quantity:1});
    await doc.save('clinical','sign_order',{id:order_id});
    return item;
  };
  const lab=(action,data)=>author.save('laboratory',action,data);
  const specimen_id=await lab('collect_specimen',{id:await order(),barcode:'SIM-REVIEW',specimen_type:'Whole blood'});
  await lab('receive_specimen',{id:specimen_id});
  const result_id=await lab('save_result_draft',{specimen_id});
  const value=value=>lab('save_result_value',{result_id,component_code:'PLT',value});
  const snapshot=async()=>(await verify.list('laboratory','review_snapshot?id=eq.'+result_id))[0];
  await value('246');
  const before=await snapshot();

  stage='F01 verify stale draft';
  await login('Laboratory verifier',320,640);
  await navigate('Verification');await search(mr);await click('Record actions');await menu('Verify result');
  await check(/\b246\b/);await check(new RegExp(mr));
  const priorWrites=writes.length;
  await check(/Platelet count · Version 1/);await check(/Release is a separate step/);
  await click('Cancel');
  assert.equal(writes.length,priorWrites);
  assert.equal((await snapshot()).status,'draft');
  await click('Record actions');await menu('Verify result');await check(/\b246\b/);
  const component=await value('81');
  await lab('override_result_flag',{id:component,flag:'critical_low',reason:'Fictional escalation exercise'});
  await check(/Verification locks the values/);await screenshot('verify-version');
  staleSave=true;
  await click('Verify version 1');await settle(500);
  staleSave=false;
  assert.equal(writes.at(-1).p_payload.review_revision,Number(before.review_revision));
  const changed=await snapshot();
  assert.equal(changed.status,'draft');assert.equal(changed.verified_by,null);
  await check(/\b81\b/);await absent(/\b246\b/);await check(/Confirm updated values/);
  await screenshot('result-stale');
  await click('Confirm updated values');await settle(480);
  assert.equal(writes.at(-1).p_payload.review_revision,Number(changed.review_revision));
  assert.equal((await snapshot()).status,'verified');
  await click('Record actions');await menu('Release result');await check(/\b81\b/);
  await click('Confirm');await settle(450);
  assert.equal((await snapshot()).status,'released');
  console.log('PASS F01 / 246 rejected, refreshed 81 and override explicitly verified before release');

  stage='F30 critical count after all read';
  const summary=async()=>(await doc.list('common','notification_summary'))[0];
  await login('Doctor',320,640);
  await navigate('Notifications');await click('Mark all read');await click('Confirm');await settle(450);
  assert.equal(Number((await summary()).unread),0);assert.equal(Number((await summary()).critical),1);
  await navigate('My Patients');await check(/Critical pending · 1/);
  await screenshot('critical-pending');
  offline=true;
  await click('Refresh records');await settle(480);
  await check(/Last known count, refresh failed/);await screenshot('critical-stale');
  offline=false;
  await click('Retry alert count');await absent(/refresh failed/);
  await click('Critical pending · 1');await settle(600);
  await check(/Critical alert/);await check(new RegExp(mr));
  await screenshot('critical-details');
  await click('Acknowledge');await click('Confirm');await settle(500);
  await absent(/Critical pending · 1/);
  assert.equal(Number((await summary()).critical),0);
  const inbox=async()=>(await doc.list('common','result_inbox?id=eq.'+result_id))[0];
  assert.equal((await inbox()).can_review,true);
  console.log('PASS F30 / 320px, zero unread, failed refresh, retry, direct alert and separate acknowledgment');

  stage='F04 owner picker and review';
  await navigate('Results to Review');await search(mr);await click('Record review');await check(/\b81\b/);
  await click(/Review and follow-up action/);await menu('Follow Up');
  await click('Choose Follow-up owner');
  await check(/Dr Amina Shah/);await absent(/Billing/);await click(/Dr Amina Shah/);
  const future=new Date(Date.now()+48*3600000).toISOString().slice(0,10)+' 14:30';
  await enter('Due time',future);await click('Save');await settle(450);
  assert.equal((await inbox()).review_tab,'reviewed');
  const work=async()=>(await doc.list('common','result_worklist?lab_result_id=eq.'+result_id))[0];
  assert.equal((await work()).owner_id,doc.id);
  await filter('Reviewed');await click('Open report');await check(/Clinical review/);
  await check(/\b81\b/);await absent(/Open attachment/);await click('Close');
  await navigate('Notifications');await search(mr);await click('Open follow-up');
  await check(/From notification/);await check(new RegExp(mr));
  await screenshot('result-work');
  await click('Accept request');await click('Confirm');await settle(450);
  assert.equal((await work()).status,'accepted');
  await click('Complete follow-up');await enter('Follow-up outcome','Training review completed');await click('Save');await settle(520);
  assert.equal((await work()).status,'completed');
  console.log('PASS F04 / authorized result owner, notification opens the exact work, accepted and completed');

  stage='F19 reviewed report from history';
  await login('Doctor',1366,950);await search(mr);await click('Record actions');await menu('Patient history');
  await click('Open report');await check(new RegExp(mr));await check(/\b81\b/);await check(/Training review completed/);
  await absent(/Open attachment/);await screenshot('report-reviewed');
  console.log('PASS F19 / same reviewed values and decision from history without PDF');

  stage='F19 amendment and F04 repeat request';
  const amendment=await lab('amend_result',{id:result_id,reason:'Training amendment'});
  await lab('save_result_value',{result_id:amendment,component_code:'PLT',value:'82'});
  const [updated]=await verify.list('laboratory','review_snapshot?id=eq.'+amendment);
  assert.equal(updated.components[0].value,'82');
  await verify.save('laboratory','verify_result',{id:amendment,review_revision:Number(updated.review_revision)});
  await verify.save('laboratory','release_result',{id:amendment});
  await login('Doctor',320,640);await navigate('Results to Review');await search(mr);
  await click('Record actions');await menu('Open report');await check(/Latest version/);
  await check(/82 10/);await absent(/Training review completed/);
  await filter('Version 1');await check(/Earlier version/);await check(/81 10/);await check(/Training review completed/);
  await filter('Version 2');await check(/Training amendment/);await screenshot('report-amended');
  await click('Close');await click('Record review');await click(/Review and follow-up action/);await menu('Repeat Test');
  await page.mouse.move(135,385);await page.mouse.wheel(0,450);await settle(600);
  await click('Choose Follow-up owner');await click(/Dr Amina Shah/);
  await enter('Due time',future);await click('Save');await settle(540);
  const repeat=async()=>(await doc.list('common','result_worklist?lab_result_id=eq.'+amendment))[0];
  assert.equal((await repeat()).status,'pending');
  await navigate('Result follow-up');await search(mr);await click('Accept request');await click('Confirm');await settle(500);
  const review=(await repeat()).id;
  assert.equal((await doc.list('common','repeat_order_choices?review_id=eq.'+review)).length,0);
  const signed=await order();
  await click('Link repeat order');await click('Choose Signed repeat test');
  await check(new RegExp(mr));await click(/Signed .*Karachi/);await screenshot('repeat-link');
  await click('Save');await settle(540);
  assert.equal((await repeat()).repeat_item_id,signed);
  assert.equal((await repeat()).status,'linked');
  console.log('PASS F19 and F04 / switch reviewed versions and link a new signed repeat order for the same patient');

  stage='F20 recollection';
  const [returned]=await author.list('laboratory','pending_orders?recollection_required=eq.true');
  assert.ok(returned.previous_barcode&&returned.rejection_reason);
  await login('Laboratory');await navigate('Pending Orders');await filter('Recollection required');
  await check(new RegExp(returned.previous_barcode));await check(/Training sample returned/);await screenshot('recollection');
  await navigate('Notifications');await search(returned.mr_number);await click('Recollect specimen');
  await enter('Barcode','SIM-REPLACEMENT');await enter('Specimen type','Whole blood');
  await click('Save');await settle(500);
  assert.equal(writes.at(-1).p_payload.id,returned.id);
  assert.equal(writes.at(-1).p_payload.expected_rejected_specimen_id,returned.rejected_specimen_id);
  assert.equal((await author.list('laboratory','pending_orders?id=eq.'+returned.id)).length,0);
  await absent(/Recollect specimen/);await check(/Recollected|Replacement collected/);
  console.log('PASS F20 / original barcode and reason, direct replacement, marker cleared');

  stage='F16 stale admission and handover';
  const [placement]=await desk.list('common','notification_board?work_type=eq.placement');
  assert.ok(placement?.work_id);
  await login('Receptionist');await navigate('Notifications');await search(placement.mr_number);
  await click('Allocate bed');await check(new RegExp(placement.mr_number));await check(/Choose Available bed/);await click('Cancel');
  const [bed]=await desk.list('patient','bed_choices?bed_number=eq.102A');
  await desk.save('patient','allocate_bed',{encounter_id:placement.work_id,bed_id:bed.id,placement_reason:'Fictional placement'});
  await click('Allocate bed');await settle(450);
  await check(/Bed allocated/);await absent(/button "Allocate bed"/);
  const [latest]=await desk.list('common','notification_board?id=eq.'+placement.id);
  assert.equal(latest.read_at,null);assert.equal(latest.work_id,null);
  await screenshot('notice-resolved');
  const relief=await session('relief');
  const [handover]=await relief.list('common','notification_board?work_type=eq.handover');
  assert.ok(handover?.work_id);
  await login('Relief nurse',320,640);await navigate('Notifications');await search(handover.mr_number);
  await click('Open handover');await check(/Accept handover/);await check(/Evening shift handover/);
  await check(new RegExp(handover.mr_number));await check(/Outgoing nurse/);await check(/Receiving nurse/);
  const beforeCancel=writes.length;
  await check(/replace the outgoing nurse/);await check(/Accept care/);await screenshot('handover');await click('Cancel');
  assert.equal(writes.length,beforeCancel);
  await relief.save('clinical','accept_handover',{id:handover.work_id});
  await click('Open handover');await settle(480);
  await check(/Handover accepted/);await absent(/button "Open handover"/);
  assert.equal((await relief.list('common','notification_board?id=eq.'+handover.id))[0].read_at,null);
  console.log('PASS F16 / stale placement and handover refresh without repeating work or marking read');
  assert.deepEqual(errors,[]);
  console.log('PASS 05–06 local browser workflows');
}catch(error){
  console.error(stage,error.stack?.slice(0,1300));
  if(page){console.log((await tree()).slice(-2100));await screenshot('failure')}
  console.log(errors);process.exitCode=1;
}finally{await browser.close()}
