// Run against a fresh npm run care:serve instance. Fictional records only.
import {chromium} from 'playwright-core';
import assert from 'node:assert/strict';
const origin='http://127.0.0.1:5244';
const browser=await chromium.launch({channel:'chrome',headless:true});
const errors=[],writes=[];
let expectTaken=false;
let page;
const settle=(t=380)=>page.waitForTimeout(t);
const body=()=>page.locator('body').ariaSnapshot();
const button=name=>page.getByRole('button',{name,exact:true}).first();
const click=async name=>{await button(name).click();await settle()};
const screenshot=async label=>{
  if(label!=='failure'){
    assert.doesNotMatch(await body(),/\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b|\b\d{14,30}\b|\b(?:patient_id|order_id|encounter_id|queue_rank|technical references)\b/i,
      'Technical key visible on '+label);
  }
  await page.screenshot({path:'build/care-'+label+'.png'});
};
const enter=async(name,value)=>{
  await page.getByRole('textbox',{name}).first().click();
  await settle(150);
  await page.keyboard.press('Control+A');
  await page.keyboard.insertText(value);
  await settle(350);
};
async function login(name,width=360,height=800){
  if(page)await page.close();
  page=await browser.newPage({viewport:{width,height},serviceWorkers:'block'});
  page.setDefaultTimeout(6500);
  page.on('pageerror',e=>errors.push(e.message));
  page.on('response',r=>{if(r.status()>=400 && !(expectTaken && r.status()===400 && r.url().endsWith('/rpc/hms_command')))errors.push(r.status()+' '+r.url())});
  page.on('request',r=>{if(r.url().includes('rpc/hms_command'))writes.push(r.postDataJSON())});
  await page.route('**/*',route=>new URL(route.request().url()).origin===origin?route.continue():route.abort());
  await page.goto(origin);
  await page.locator('flt-semantics-placeholder').evaluate(e=>e.click());
  await Promise.all([page.waitForResponse(r=>r.url().includes('/notification_summary') && r.ok()),button(name).click()]);
  await settle(500);
}
async function navigate(name){
  if(page.viewportSize().width<1000)await click('Open navigation');
  await Promise.all([page.waitForResponse(r=>r.url().includes('/notification_summary') && r.ok()),click(name)]);
  await settle();
}

async function menu(name){
  await page.getByRole('menuitem',{name,exact:true}).first().click();
  await settle();
}
const check=async pattern=>assert.match(await body(),pattern);
const filter=async name=>{await page.getByRole('checkbox',{name,exact:true}).click();await settle(450)};

try{

// This acceptance run writes only to the disposable practice server at port 5244.
const loginApi=async role=>{
  const auth=await fetch(origin+'/auth/v1/token',{method:'POST',body:JSON.stringify({email:role+'@hms.local',password:'local-practice'})});
  assert.equal(auth.status,200);
  const {access_token,user}=await auth.json();
  const request=async (schema,route,body)=>{
    const response=await fetch(origin+'/rest/v1/'+route,{method:body?'POST':'GET',
      headers:{Authorization:'Bearer '+access_token,[body?'Content-Profile':'Accept-Profile']:schema},
      body:body?JSON.stringify(body):undefined});
    const data=await response.json();
    assert.ok(response.ok,data.message);
    return data;
  };
  return {id:user.id,list:request,save:async (schema,p_action,values)=>(await request(schema,'rpc/hms_command',
    {p_action,p_payload:{...values,request_id:crypto.randomUUID()}})).id};
};
const pick=async pattern=>{
  await page.getByRole('button',{name:pattern}).first().click();
  await settle();
};
const search=async text=>{await enter('Search all records',text);await settle(500)};
const desk=await loginApi('receptionist'),doc=await loginApi('doctor');
const [unit]=await desk.list('hospital','departments?code=eq.MED');
const active={patient_id:'',doctor_id:doc.id,department_id:unit.id,type:'opd'};
const namesake=await desk.save('patient','register_patient',{full_name:'Fixture Review'});
await login("Receptionist",320,640);
await click('Register patient');
await enter('Full name','Fixture Review');
await click('Save');await settle(450);
const registration=await body(),registeredMR=registration.match(/MR-\d+-\d+/)[0];
await screenshot('registered');
await click('Start visit');
await check(new RegExp(registeredMR));
assert.doesNotMatch(await body(),/Choose Patient/);
await screenshot('newvisit');
await click('Cancel');
const registered=await desk.list('patient','patients?mr_number=eq.'+registeredMR);
assert.equal(registered.length,1);
assert.notEqual(registered[0].id,namesake);
active.patient_id=registered[0].id;
assert.equal((await desk.list('patient','encounters?patient_id=eq.'+active.patient_id)).length,0);
await search(registeredMR);await click('Record actions');await menu('Book appointment');
await check(new RegExp(registeredMR));await click('Cancel');
console.log('PASS U07 / 320px · new MR, pinned visit, cancel and book shortcut');
await navigate('Visits and Queue');
await filter('Unassigned emergencies');
await check(/Assign doctor/);
await check(/Unassigned emergency/);
assert.doesNotMatch(await body(),/Full Name|Department General|none_known|queue_status/);
await screenshot('queue');
await click('Assign doctor');await click('Choose Doctor');await pick(/Dr Amina Shah/);
await enter('Reason','Fictional emergency assignment');
await click('Save');await settle();
const assigned=writes.at(-1).p_payload;
assert.equal(assigned.assignment_only,true);
const [emergency]=await desk.list('patient','encounter_board?id=eq.'+assigned.id);
assert.ok(emergency.token_number && emergency.doctor_id===doc.id);
console.log('PASS U13 / emergency assignment preserves visit and issues token');
await navigate('Appointments');await click('Record actions');
const choices=await body();
assert.doesNotMatch(choices,/menuitem "Check in"/);
assert.match(choices,/Reschedule or reassign/);
await menu('Reschedule or reassign');await check(/Choose Start time/);
await click('Cancel');
console.log('PASS F07/F28 / future booking offers a change of slot');
await navigate('Awaiting a bed');
await check(/Requested category/);await screenshot('awaiting');
await click('Choose a bed');await check(/Choose Available bed/);
assert.doesNotMatch(await body(),/Choose Admission awaiting a bed/);
await click('Cancel');
await navigate('Bed Board');await filter('Available');await screenshot('beds');
await check(/In service/);
assert.doesNotMatch(await body(),/Full Name Not recorded/);
// A second desk takes the selected bed between selection and confirmation.
const [pending]=await desk.list('patient','awaiting_bed');
const [occupied]=await desk.list('patient','bed_history?status=eq.occupied&department_id=eq.'+unit.id);
await search('102A');await click('Allocate this bed');await click('Choose Admission awaiting a bed');
await check(/Approved \d{4}-\d\d-\d\d \d\d:\d\d Karachi/);
assert.doesNotMatch(await body(),/\d\dT\d\d:\d\d|\+00:00/);
await screenshot('admission-picker');
await pick(new RegExp(pending.mr_number));await check(/Requested category General/);
const [claimed]=await desk.list('patient','bed_choices?bed_number=eq.102A');
await desk.save('patient','transfer_bed',{id:occupied.id,bed_id:claimed.id,reason:'Training transfer'});
expectTaken=true;
await click('Save');await settle(600);
expectTaken=false;
await check(/just taken/);
await check(new RegExp(pending.mr_number));
await click('Choose Available bed');await search('104A');await pick(/Bed 104A/);
await check(/Category differs/);
await enter('Reason for a different','Placement reviewed for this simulation');
await screenshot('exception');
await click('Save');await settle(550);
const [placed]=await desk.list('patient','bed_history?encounter_id=eq.'+pending.id);
assert.equal(placed.bed_number,'104A');
assert.equal(placed.placement_reason,'Placement reviewed for this simulation');
console.log('PASS F14/U11 / collision recovery retains admission and documents category change');
await login('Head Nurse',1366,950);await navigate('Nurse Assignment');await filter('Needs nurse');
await check(new RegExp(pending.mr_number));await screenshot('head');
await click('Record actions');await menu('Assign nurse');
await click('Choose Ward nurse');await pick(/Hina Masood/);
await enter('Reason','Assignment in local simulation');await click('Save');await settle(450);
assert.equal(writes.at(-1).p_payload.expected_nurse_id,null);
const [updated]=await desk.list('patient','encounter_board?id=eq.'+pending.id);
assert.ok(updated.nurse_id && !updated.needs_nurse);
console.log('PASS F14 / receiving head nurse assigns the reservation');
await login('Doctor');
await click('Record actions');
await menu('Create order');
const mr=(await body()).match(/MR-\d+-\d+/)[0];
assert.ok(mr);
await click('Order type Lab');await menu('Nursing Task');await click('Save');await settle(500);
await check(/Nursing Task draft/);
await click('Add item');await check(new RegExp(mr));await enter('Instructions','Synthetic handoff');await click('Save');await settle(450);
await screenshot("draft");await click('Review and sign');await settle();await screenshot('sign');
await click('Confirm');await settle(500);
assert.deepEqual(writes.slice(-3).map(x=>x.p_action),['create_order','add_order_item','sign_order']);
assert.equal(writes.at(-2).p_payload.order_id,writes.at(-1).p_payload.id);
console.log('PASS U08 create a pinned order, add its item and sign it');
await navigate('Orders');await search(mr);
await check(/No time set/);

await login('Doctor');
await navigate('Consult requests');await check(/Consultant Dr Tariq Aziz/);await screenshot('consult');
await navigate('Follow-up requests');await check(/Book return visit/);
await click('Book return visit');assert.doesNotMatch(await body(),/Choose Patient/);await check(/MR-/);
await click('Cancel');
console.log('PASS F17/F18 / linked return booking and consult request visible');
await navigate('Medication reviews');await click('Verify past outcome');
await check(/Do not give another dose/);await screenshot('verifydose');
await click('Verified outcome');await menu('Refused');await enter('Reason','Confirmed prior outcome');
await click('Verify record');await settle(500);await filter('Verified');
await check(/Confirmed prior outcome/);await screenshot('verified');
await login('Nurse');await navigate('Nursing Tasks');await screenshot('tasks');await check(/Urgent/);
await navigate('Medication history');await check(/Refused/);
await screenshot('history');
console.log('PASS F03/U10 / medication review resolved once and effective outcome visible to nurse');

// Compare two doses on the same prescription across the mobile and table layouts.
const round=await loginApi('nurse');
const [due]=await round.list('clinical','scheduled_doses?status=eq.overdue');
assert.ok(due?.mr_number);
await navigate('Medication Round');
await search(due.mr_number);
for(const [width,height] of [[360,800],[320,640],[1440,900]]){
  await page.setViewportSize({width,height});await settle(550);
  await check(/Overdue/);
  await check(/Scheduled(?!\s+\d{4}-)/);
  await check(/Training placebo/);
  assert.doesNotMatch(await body(),/\d\dT\d\d:\d\d|none_known|in_progress/);
  await screenshot('medication-'+width);
}
console.log('PASS U04/U05 / overdue and scheduled medication at 320, 360 and desktop widths');

// A signed OPD task must reach a nurse even when triage has not recorded a measurement.
const outpatient=await desk.save('patient','create_encounter',active);
const pendingOrder=await doc.save('clinical','create_order',{encounter_id:outpatient,order_type:'nursing_task',priority:'stat'});
const pendingTask=await doc.save('clinical','add_order_item',{order_id:pendingOrder,
  instructions:'Fictional outpatient handoff',scheduled_at:new Date(Date.now()+7200000).toISOString()});
await doc.save('clinical','sign_order',{id:pendingOrder});
await login('Nurse',320,640);
await navigate('Assigned Patients');
await filter('Needs outpatient nurse');
await search(registeredMR);
await check(/Accept outpatient work/);
await click('Accept outpatient work');await click('Confirm');await settle(450);
await check(new RegExp(registeredMR));await click('Nursing tasks');await settle(500);
await check(/Fictional outpatient handoff/);await check(/This visit/);
assert.doesNotMatch(await body(),/Mariam Khan/);
await screenshot('claimed');
await click('Complete task');await click('Confirm');
await check(/Reason for early completion is required/);
await enter('Reason for early completion','Local workflow check');
await click('Confirm');await settle(500);
const [task]=await doc.list('clinical','item_board?id=eq.'+pendingTask);
assert.equal(task.status,'completed');
assert.ok(task.performed_at && new Date(task.performed_at)<new Date(task.scheduled_at));
assert.equal((await doc.list('clinical','vital_signs?encounter_id=eq.'+outpatient)).length,0);
console.log('PASS F02/F13/U10 / 320px · nurse accepts only the selected OPD task and completes early with a reason');

// Review a pending draft on the original visit, then hand a dated return to reception.
const [current]=await doc.list('patient','encounter_board?queue_status=eq.in_consultation&doctor_id=eq.'+doc.id);
const note=await doc.save('clinical','save_note',{encounter_id:current.id,note_type:'progress',content:'Local review before completion'});
await login('Doctor');await search(current.mr_number);
await click('Record actions');await menu('Complete visit');
await check(/Resolve unfinished work/);
await check(/Local review before completion/);
await screenshot('closure');
await click('Review and sign');await check(/Local review before completion/);
await click('Confirm');await settle(650);
assert.equal(writes.at(-1).p_action,'sign_note');
assert.equal(writes.at(-1).p_payload.id,note);
await click('Record actions');await menu('Complete visit');
assert.doesNotMatch(await body(),/Documentation exception/);
await click('Outcome Completed');await menu('Follow Up');
const returnDate=new Date(Date.now()+7*86400000).toISOString().slice(0,10);
await enter('Requested return date',returnDate);
await click('Confirm');await settle(650);
await check(/Follow-up requested/);await check(/Book now/);
await click('Leave with reception');
const [request]=await desk.list('patient','follow_up_board?encounter_id=eq.'+current.id);
assert.ok(request.outstanding && request.requested_for===returnDate);
await login('Receptionist');await navigate('Follow-up requests');await search(current.mr_number);
await check(new RegExp(returnDate));await click('Book return visit');
await check(new RegExp(current.mr_number));await click('Cancel');
console.log('PASS F10/F17 / resolve a draft on the exact visit and send a dated return to reception');
assert.deepEqual(errors,[]);
console.log('PASS local browser workflows');

} catch(e){console.error(e.message);if(page){console.log((await body()).slice(-1800));await screenshot('failure')};console.log(errors);process.exitCode=1}
finally{await browser.close()}
