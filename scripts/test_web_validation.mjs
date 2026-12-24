// Exercise the compiled Flutter form without connecting to a hosted account.
import assert from 'node:assert/strict';
import {chromium} from 'playwright-core';
import {join} from 'node:path';
import {tmpdir} from 'node:os';

const browser = await chromium.launch({channel:'chrome',headless:true});
const page = await browser.newPage({viewport:{width:1360,height:980},serviceWorkers:'block'});
const errors = [];
const writes = [];
page.setDefaultTimeout(10000);
page.on('pageerror',e=>errors.push(e.message));
const user = {id:crypto.randomUUID(),aud:'authenticated',email:'fixture@hms.local',
  created_at:new Date().toISOString(),app_metadata:{},user_metadata:{}};
const profile = {id:user.id,full_name:'Test Administrator',username:'fixture',status:'active',roles:['admin']};
const base = 'http://127.0.0.1:5237';
const setup = {
  departments:[{id:'med',name:'DEMO Medicine',code:'MED',status:'active'},
    {id:'lab',name:'DEMO Laboratory',code:'LAB',status:'active'},
    {id:'old',name:'Old Clinic',code:'OLD',status:'inactive'}],
  wards:[{id:'w',department_id:'med',name:'DEMO Ward A',status:'active'}],
  rooms:[{id:'full',room_number:801,ward_id:'w',category:'general',status:'active',daily_rate:1000},
    {id:'open',room_number:802,ward_id:'w',category:'general',status:'active',daily_rate:1500}],
  beds:Array.from({length:4},(_,i)=>({id:'b'+i,room_id:'full',bed_number:String(i+1),operational_status:i===3?'maintenance':'available'})),
  audit_logs:[{id:'private-audit-id',user_id:user.id,action:'command',table_name:'patient',record_key:'internal-key:core',
    changes:{action:'print',result:{id:'internal-patient-id'},fingerprint:'private-hash'},created_at:'2026-12-21T13:26:00Z'}],
  staff_directory:[profile],
};
await page.route('**/*',async route=>{
  const req=route.request();
  const url=new URL(req.url());
  if(url.origin===base) return route.continue();
  if (!url.hostname.endsWith('.supabase.co')) return route.abort();
  let json = [];
  if (url.pathname==='/auth/v1/token') {
    json={access_token:'fixture',refresh_token:'fixture',expires_in:3600,token_type:'bearer',user};
  } else if (url.pathname==='/auth/v1/user') json=user;
  else if(url.pathname==='/rest/v1/profiles') json=url.searchParams.has('id')?profile:[profile];
  else if(req.method()==='GET' && setup[url.pathname.split('/').at(-1)]){
    json=setup[url.pathname.split('/').at(-1)].filter(row=>[...url.searchParams].every(([k,v])=>!v.startsWith('eq.')||row[k]===v.slice(3)));
  }else if(req.method()==='POST') {
    writes.push(url.pathname);
    if(url.pathname.endsWith('hms_command')){
      const {p_action,p_payload}=req.postDataJSON();
      assert.equal(p_action,'save_room');
      assert.equal(p_payload.room_number,802);
      assert.equal(p_payload.bed_capacity,2);
      json={id:'open'};
    }
  }
  return route.fulfill({json,headers:{'access-control-allow-origin':'*'}});
});

const button=name=>page.getByRole('button',{name,exact:true}).first();
const field=name=>page.getByRole('textbox',{name}).first();
async function enter(name,value){
  await field(name).click();
  await page.waitForTimeout(150);
  await page.keyboard.press('Control+A');
  await page.keyboard.insertText(value);
  await page.waitForTimeout(250);
}
try {
  await page.goto(base);
  await page.locator('flt-semantics-placeholder').evaluate(e=>e.click());
  await enter('Username','fixture');
  await enter('Password','fixture-pass');
  await button('Sign in').click();
  await button('Staff and Roles').click();
  await button('Add staff').click();
  await enter('Full name','Test Employee');
  await enter('Username','test.employee');
  await page.getByRole('checkbox',{name:'Receptionist',exact:true}).click();
  await page.getByRole('checkbox',{name:'Billing',exact:true}).click();
  for (const name of ['Administrator','Doctor','Nurse','Head Nurse','Laboratory']) {
    assert.equal(await page.getByRole('checkbox',{name,exact:true}).isDisabled(),true,name);
  }
  await enter('Employee code','EMP-'+ '1'.repeat(40));
  await enter('Mobile number','rrrr2dw');
  await button('Save').click();
  await page.waitForTimeout(450);
  const snapshot=await page.locator('body').ariaSnapshot();
  assert.match(snapshot,/Edit rejected.*32 characters/);
  assert.match(snapshot,/Edit rejected.*03XXXXXXXXX/);
  assert.doesNotMatch(snapshot,/rrrr2dw|EMP-111111/);
  assert.deepEqual(writes,[]);
  assert.deepEqual(errors,[]);
  const path=join(tmpdir(),'HMS-staff-validation.png');
  await page.screenshot({path});
  console.log('PASS compiled Add staff form rejected both pastes before any write',path);
  await enter('Employee code','EMP-01');
  await enter('Mobile number','0300-1234567');
  assert.doesNotMatch(await page.locator('body').ariaSnapshot(),/Edit rejected/);
  await button('Save').click();
  await button('Add staff').waitFor();
  assert.deepEqual(writes,['/functions/v1/create-staff']);
  assert.deepEqual(errors,[]);
  console.log('PASS corrected form submitted once to the local stub');
  const click=async name=>{await button(name).click();await page.waitForTimeout(350)};
  const snapshotOf=()=>page.locator('body').ariaSnapshot();
  const picture=async name=>page.screenshot({path:join(tmpdir(),'HMS-'+name+'.png')});
  await click('Wards');
  await click('Add ward');
  await click('Choose Department');
  await page.getByText('DEMO Medicine',{exact:false}).first().waitFor({state:'attached'});
  assert.doesNotMatch(await snapshotOf(),/DEMO Laboratory|Old Clinic/);
  await picture('ward-picker');
  await click('Cancel'); await click('Cancel');
  await click('Services and Prices');
  await click('Add service');
  await enter('Name','sqqqqqqqqqqqq');
  await enter('Code','qqqqqqqqqq');
  await enter('Price (PKR)','111111111111');
  assert.match(await snapshotOf(),/Edit rejected.*7 digits/);
  assert.match(await snapshotOf(),/repeated letters/);
  await picture('service');
  await click('Cancel');
  await click('Rooms');
  await click('Add room');
  await picture('room-default');
  await field('Bed capacity').click();
  await page.waitForTimeout(200);
  assert.equal(await page.evaluate(()=>document.activeElement.value),'4');
  await enter('Room number','QA-2');
  assert.match(await snapshotOf(),/room number from 1 to 9999/);
  await enter('Daily rate','111111111111');
  assert.match(await snapshotOf(),/Edit rejected.*6 digits/);
  await picture('room');
  await click('Cancel');
  await button('Record actions').nth(0).waitFor();
  await page.getByRole('button',{name:'Record actions',exact:true}).nth(1).click();
  await page.getByRole('menuitem',{name:'Edit room'}).click();
  await enter('Bed capacity','2');
  await click('Save');
  await button('Add room').waitFor();
  await click('Beds');
  await click('Add bed');
  await click('Choose Room');
  await page.getByText('802',{exact:false}).first().waitFor({state:'attached'});
  assert.doesNotMatch(await snapshotOf(),/801/);
  assert.match(await snapshotOf(),/0 of 2 beds/);
  await picture('bed-picker');
  await page.getByText('802',{exact:false}).first().click();
  await enter('Bed number','1111111111111111');
  assert.match(await snapshotOf(),/short bed label/);
  await enter('Bed number','2');
  setup.beds.push(...['1','2'].map(n=>({id:'new'+n,room_id:'open',bed_number:n})));
  await click('Save');
  await page.getByText(/Room full/).first().waitFor({state:'attached'});
  await picture('bed-limit');
  await click('Cancel');
  await click('Audit Log');
  await click('Record actions');
  await page.getByRole('menuitem',{name:'View details'}).click();
  await page.waitForTimeout(400);
  const audit=await snapshotOf();
  assert.match(audit,/Print requested/);
  assert.match(audit,/Test Administrator/);
  assert.doesNotMatch(audit,/private-hash|internal-key|private-audit-id|internal-patient-id/);
  await picture('audit');
  assert.deepEqual(writes,['/functions/v1/create-staff','/rest/v1/rpc/hms_command']);
  assert.deepEqual(errors,[]);
  console.log('PASS admin department scoping, prices, room categories, local capacity, full rooms and audit summary');
} catch(e) {
  console.error(e.message.slice(0,350),errors.slice(0,2));
  console.error((await page.locator('body').ariaSnapshot()).slice(-1300));
  process.exitCode=1;
} finally {
  await browser.close();
}
