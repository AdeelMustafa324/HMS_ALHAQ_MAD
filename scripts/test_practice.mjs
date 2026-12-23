// Read-only test of the running practice instance. No staging credentials or API calls.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {chromium} from 'playwright-core';
import {logins} from './practice_data.mjs';

const ephemeral=process.argv.includes('--ephemeral');
const base=ephemeral?'http://127.0.0.1:5244':'http://127.0.0.1:5238';
const pages=JSON.parse(await readFile('build/workspaces.json','utf8'));
const roles={admin:'Administrator',receptionist:'Receptionist',doctor:'Doctor',nurse:'Nurse',
  head_nurse:'Head Nurse',lab:'Laboratory',billing:'Billing','hamza.rauf':'Second billing staff',relief:'Relief nurse',verifier:'Laboratory verifier'};
let checked=0,empty=0;
for(const role of Object.keys(pages)){
  const login=await fetch(base+'/auth/v1/token',{method:'POST',body:JSON.stringify({email:role+'@hms.local',password:'local-practice'})}).then(r=>r.json());
  const headers={Authorization:'Bearer '+login.access_token};
  for(const {schema,table,title} of pages[role]){
    const filters=role==='lab'&&table==='services'?'&type=eq.lab':
      role==='doctor'&&table==='doctor_directory'?'&id=eq.'+login.user.id:
      role==='doctor'&&table==='appointment_board'?'&doctor_id=eq.'+login.user.id:'';
    const r=await fetch(base+'/rest/v1/'+table+'?limit=50'+filters,{headers:{...headers,'Accept-Profile':schema}});
    assert.equal(r.status,200,title);
    const data=await r.json();
    // Earlier persisted copies have no seeded follow-ups or corrections. The disposable
    // test must exercise populated rows on every page, including the new worklists.
    if(!ephemeral && ['consult_board','dose_review_board','follow_up_board','awaiting_bed','result_worklist','procedure_board','approval_board','allocation_board','bed_reconciliation'].includes(table) && !data.length)empty++;
    else assert(data.length>0,role+' / '+title+' is empty');
    if(ephemeral){
      const search=await fetch(base+'/rest/v1/rpc/search_records',{method:'POST',
        headers:{...headers,'Content-Profile':'security','Content-Type':'application/json'},
        body:JSON.stringify({p_schema:schema,p_table:table,p_search:'Fictional',p_offset:0,p_filters:{}})});
      assert.equal(search.status,200,role+' / '+title+' search: '+(search.ok?'':await search.text()));
    }
    if(table==='document_board'){
      assert(!('file_path' in data[0]) && data[0].report_title && data[0].uploader_name);
      const [document]=await fetch(base+'/rest/v1/patient_documents?id=eq.'+data[0].id,
        {headers:{...headers,'Accept-Profile':'common'}}).then(r=>r.json());
      const sign=await fetch(base+'/storage/v1/object/sign/patient-documents/'+document.file_path,
        {method:'POST',headers,body:'{"expiresIn":60}'});
      assert(sign.ok);
      const file=await fetch(base+'/storage/v1'+(await sign.json()).signedURL);
      assert(file.ok);
      assert.equal(Buffer.from(await file.arrayBuffer()).subarray(0,5).toString(),'%PDF-');
    }
    checked++;
  }
  await fetch(base+'/auth/v1/logout',{method:'POST',headers});
}
console.log('PASS',checked-empty,'populated role pages, including signed report downloads');
if(empty)console.log('PASS',empty,'empty optional worklists on existing practice copy');
const browser=await chromium.launch({channel:'chrome',headless:true});
try{
  for(const role of logins){
    const page=await browser.newPage({viewport:{width:1540,height:1100},serviceWorkers:'block'});
    page.setDefaultTimeout(9000);
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    page.on('response',r=>{if(r.status()>=400)errors.push(r.status()+' '+r.url())});
    await page.route('**/*',route=>new URL(route.request().url()).origin===base?route.continue():route.abort());
    await page.goto(base);
    await page.locator('flt-semantics-placeholder').evaluate(e=>e.click());
    const button=name=>page.getByRole('button',{name,exact:true}).first();
    const loaded=()=>page.waitForResponse(r=>r.url().includes('/rest/v1/notification_summary')&&r.ok());
    await Promise.all([loaded(),button(roles[role]).click()]);
    await button('Log out').waitFor();
    await page.waitForTimeout(500);
    const body=()=>page.locator('body').ariaSnapshot();
    assert.doesNotMatch(await body(),/DEMO |QA-|No records yet|Check your connection/);
    if(role==='receptionist'){
      await page.screenshot({path:'build/practice-patients.png'});
      const search=page.getByRole('textbox',{name:'Search all records'});
      await search.click();
      await page.waitForTimeout(150);
      await Promise.all([loaded(),page.keyboard.insertText('Mariam Khan')]);
      await page.waitForTimeout(300);
      assert.match(await body(),/Mariam Khan/);
    }
    await button('Log out').click();
    await button('Administrator').waitFor();
    assert.deepEqual(errors,[],role);
    console.log('PASS',role,'login, workspace and logout');
    await page.close();
  }
}finally{await browser.close()}
