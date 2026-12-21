import {openBrowser,signInPage,button,semantics,field} from './web_roles.mjs';
import {accounts,sessions,read} from './staging.mjs';
import {readFileSync,writeFileSync} from 'node:fs';
import assert from 'node:assert/strict';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
const file='build/webqa-journey-1.json';
const state=JSON.parse(readFileSync(file));
assert.equal(accounts.lab.username,'hms.lab');
assert(state.result&&state.document);
const docs=()=>sessions(['lab'],({lab})=>read(lab,'common','document_board','id,lab_result_id',{lab_result_id:state.result}));
const existing=await docs();
if(existing.length>1){
 assert.equal(existing.length,2);
 console.log('PASS second synthetic document already confirmed. Skipping duplicate upload.');
}else{
 const browser=await openBrowser();
 const page=await browser.newPage({viewport:{width:1550,height:1290}});
 page.setDefaultTimeout(20000);
 let phase='sign-in',uploads=0;
 let pending;
 page.on('request',r=>{if(r.method()==='POST'&&r.url().includes('/storage/v1/object/patient-documents/'))uploads++;});
 async function showForm(){
  const report=page.waitForResponse(r=>r.request().method()==='GET'&&r.url().includes('/rest/v1/released_reports?'));
  await button(page,'Released Reports').click();
  const rows=await (await report).json();
  assert.equal(rows.length,1);
  assert(rows[0].full_name==='DEMO Web Journey'&&rows[0].id===state.result);
  await button(page,'Record actions').click();
  await page.getByRole('menuitem',{name:'Attach report'}).click();
  await button(page,'Choose PDF or image (up to 10 MB)').waitFor();
  await page.waitForTimeout(650);
 }
 try{
  await signInPage(page,'lab');
  phase='open';
  await showForm();
  if(!await button(page,'Retry confirmation').count()){
   phase='file';
   const [chooser]=await Promise.all([page.waitForEvent('filechooser'),button(page,'Choose PDF or image (up to 10 MB)').click()]);
   await chooser.setFiles('build/webqa-report.pdf');
   await button(page,'webqa-report.pdf').waitFor();
   phase='interruption';
   await page.route('**/rest/v1/rpc/hms_command',async route=>{
     if(route.request().method()==='POST'){
       pending=route.request().postDataJSON().p_payload;
       await route.fulfill({status:503,headers:{'Access-Control-Allow-Origin':'*'},contentType:'application/json',body:JSON.stringify({message:'Simulated outage'})});
     }else await route.continue();
   });
   await button(page,'Upload').click();
   await button(page,'Retry confirmation').waitFor();
   assert(pending?.lab_result_id===state.result&&pending?.order_item_id===state.labItem);
   assert.equal(uploads,1);
   console.log('PASS synthetic upload and interrupted metadata request');
   await page.unroute('**/rest/v1/rpc/hms_command');
   phase='reload';
   await page.reload();
   await semantics(page);
   await showForm();
  }
  phase='restore';
  const count=uploads;
  await button(page,'Retry confirmation').waitFor();
  const confirmation=page.waitForResponse(r=>r.request().method()==='POST'&&r.url().endsWith('/rpc/hms_command'));
  await button(page,'Retry confirmation').click();
  const response=await confirmation;
  assert(response.ok());
  if(pending)assert.deepEqual(response.request().postDataJSON().p_payload,pending);
  assert.equal(uploads,count);
  phase='verify';
  const saved=await docs();
  assert.equal(saved.length,2);
  state.browserDoc=saved.find(d=>d.id!==state.document).id;
  writeFileSync(file,JSON.stringify(state,null,2));
  await button(page,'Log out').click();
  await field(page,'Username').waitFor();
  console.log('PASS retry after reload without duplicate upload, hosted document confirmed');
 }catch(e){
  console.error('FAIL',phase,e.name,uploads,'file submissions');
  const snapshot=await page.locator('body').ariaSnapshot();
  console.log(snapshot.split('\n').filter(s=>s.includes('button')&&!s.includes('textbox')).slice(-9).join('\n'));
  process.exitCode=1;
 }finally{await browser.close();}
}
