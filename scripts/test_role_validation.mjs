// Run after flutter test tool/export_workspace_test.dart against the local web build.
// Each role gets its own browser context. Intercept the API before loading Flutter.
import {chromium} from 'playwright-core';
import {readFileSync,realpathSync} from 'node:fs';
import {createServer} from 'node:http';
import {sendWebAsset} from './web_assets.mjs';

const pages = JSON.parse(readFileSync('build/workspaces.json'));
const isolated=process.argv.includes('--isolated');
const selected=process.argv.slice(2).filter(x=>x!=='--isolated');
const roles = selected.length ? selected :
  Object.keys(pages).filter(role => role !== 'admin');
let base = 'http://127.0.0.1:5237',server;
const browser = await chromium.launch({channel:'chrome', headless:true});
let checks = 0, failures = 0, opened = 0;
async function exercise(role) {
  const page = await browser.newPage({viewport:{width:1540,height:1450},serviceWorkers:'block'});
  const errors = [], writes = [], reads = [];
  page.setDefaultTimeout(6000);
  page.on('pageerror',e=>errors.push(e.message));
  const user = {id:crypto.randomUUID(),aud:'authenticated',email:'fixture@hms.local',
    created_at:new Date().toISOString(),app_metadata:{},user_metadata:{}};
  const profile = {id:user.id,full_name:'Test Employee',username:'fixture',status:'active',
    roles:[role],department_id:role==='lab'?'lab':'med'};
  const active = {status:'active',department_id:'med'};
  const setup = {
    departments:[{...active,id:'med',name:'Medicine',code:'MED'},
      {...active,id:'lab',name:'Laboratory',code:'LAB'},
      {...active,id:'surg',name:'Surgery',code:'SUR'}],
    doctor_directory:[{...active,id:'dr',full_name:'Available Doctor',availability_status:'available'},
      {...active,id:'away',full_name:'Away Doctor',availability_status:'unavailable'},
      {...active,id:'surgeon',full_name:'Other Doctor',department_id:'surg',availability_status:'available'}],
    services:[{...active,id:'fee',name:'Medical fee',type:'consultation'},
      {...active,id:'other',name:'Surgery fee',type:'consultation',department_id:'surg'},
      {...active,id:'labtest',name:'Laboratory test',type:'lab',department_id:'lab'}],
    wards:[{...active,id:'ward',name:'Assigned Ward',head_nurse_id:user.id},
      {...active,id:'third',name:'Surgery Ward',department_id:'surg',head_nurse_id:user.id},
      {...active,id:'second',name:'Outside Ward',head_nurse_id:'another'}],
    nurse_directory:[{...active,id:'n',full_name:'Ward Nurse'},
      {...active,id:'s',full_name:'Outside Nurse',department_id:'surg'}],
    encounter_board:[{id:'open',full_name:'Current Patient',mr_number:'MR01',status:'open',queue_rank:0,department_id:'med'},
      {id:'admit',full_name:'Admitted Patient',mr_number:'MR03',status:'admitted',queue_rank:0,department_id:'med',nurse_id:user.id},
      {id:'closed',full_name:'Past Patient',mr_number:'MR02',status:'completed',queue_rank:1,department_id:'med'}],
    pending_orders:[{id:'test-item',full_name:'Current Patient',mr_number:'MR01',test_name:'Laboratory test'}],
    handover_choices:[{id:'n',encounter_id:'admit',full_name:'Ward Nurse'},
      {id:'s',encounter_id:'elsewhere',full_name:'Outside Nurse'}],
    fee_choices:[{...active,id:'fee',name:'Medical fee',type:'consultation',price:100,tariff_version:1,encounter_id:'closed'},
      {...active,id:'other',name:'Surgery fee',type:'consultation',department_id:'surg',encounter_id:'other'}],
    invoice_dues:[{id:'bill',encounter_id:'closed',invoice_number:'INV-000001',mr_number:'MR02',full_name:'Past Patient',status:'draft',total:100,paid:0,due:100}],
    line_board:[{id:'line',invoice_id:'bill',invoice_number:'INV-000001',mr_number:'MR02',full_name:'Past Patient',invoice_status:'draft',description:'Fee',line_total:100,quantity:1,unit_price:100,discount:0,tax:0}],
  };
  await page.route('**/*',async route=>{
    const req=route.request(), url=new URL(req.url()), key=url.pathname.split('/').at(-1);
    if (url.origin===base) return route.continue();
    if (isolated ? url.hostname!=='hms-test.invalid' : !url.hostname.endsWith('.supabase.co')) return route.abort();
    let json=[];
    if(url.pathname==='/auth/v1/token') json={access_token:'fixture',refresh_token:'fixture',expires_in:3600,token_type:'bearer',user};
    else if(url.pathname==='/auth/v1/user') json=user;
    else if(key==='profiles') json=url.searchParams.has('id')?profile:[profile];
    else if(req.method()==='GET'){
      reads.push(key);
      json=(setup[key]??[]).filter(row=>[...url.searchParams].every(([k,v])=>!v.startsWith('eq.')||String(row[k])===v.slice(3)));
    } else if(key==='search_records'){
      const {p_table,p_search,p_filters}=req.postDataJSON();
      json=setup[p_table].filter(row=>JSON.stringify(row).toLowerCase().includes(p_search.toLowerCase()) &&
        Object.entries(p_filters).every(([k,v])=>row[k]===v));
    } else if(req.method()==='POST') writes.push(key);
    return route.fulfill({json,headers:{'access-control-allow-origin':'*'}});
  });
  function check(ok,name){
    checks++;
    if(!ok){ failures++; console.error('FAIL',role,name); }
  }
  const button=name=>page.getByRole('button',{name,exact:true}).first();
  const snapshot=()=>page.locator('body').ariaSnapshot();
  const settle=()=>page.waitForTimeout(350);
  const click=async name=>{await button(name).click();await settle()};
  async function pick(text){
    await page.getByText(text,{exact:false}).first().click();
    await settle();
  }
  async function action(name){
    await click('Record actions');
    await page.getByRole('menuitem',{name,exact:true}).click();
    await settle();
  }
  async function enter(name,value){
    await page.getByRole('textbox',{name}).first().click();
    await page.waitForTimeout(150);
    await page.keyboard.press('Control+A');
    await page.keyboard.insertText(value);
    await page.waitForTimeout(250);
  }
  async function rejected(name,value){
    const count=async()=>((await snapshot()).match(/Edit rejected/g)??[]).length;
    const initial=await count();
    await enter(name,value);
    check(await count()>initial,name+' rejects '+value);
  }
  async function options(keep,exclude){
    await page.getByText(keep,{exact:false}).first().waitFor({state:'attached'});
    check(!exclude.test(await snapshot()),keep+' excludes '+exclude);
  }
  try {
    await page.goto(base);
    await page.locator('flt-semantics-placeholder').evaluate(e=>e.click());
    await enter('Username','fixture');
    await enter('Password','fixture-pass');
    await click('Sign in');
    for(const {title,table} of pages[role]){
      const start=reads.length;
      await click(title);
      check(reads.slice(start).includes(table),title+' loaded '+table);
      opened++;
    }
    if(role==='receptionist'){
      await click('Patients'); await click('Register patient');
      await rejected('Full name','Qqqqqqqqq');
      await rejected('Emergency contact name','Qqqqqqqqq');
      await rejected('Mobile number','rrrr2dw');
      await rejected('CNIC','12345678901234');
      await click('Cancel'); await click('Visits and Queue'); await click('Start visit');
      check(await button('Choose Doctor').isDisabled(),'department required before doctor');
      await click('Choose Department'); await options('Medicine',/Laboratory/); await pick('Medicine');
      await click('Choose Doctor'); await options('Available Doctor',/Other Doctor|Away Doctor/);
      await click('Cancel'); await click('Cancel'); await click('Appointments'); await click('Book appointment');
      check(await button('Choose Service').isDisabled(),'doctor required before consultation');
      await click('Choose Doctor'); await pick('Available Doctor'); await click('Choose Service');
      await options('Medical fee',/Surgery fee|Laboratory test/);
      await pick('Medical fee'); await click('Choose Doctor'); await pick('Other Doctor');
      check(!(await snapshot()).includes('Medical fee'),'doctor change clears service');
      await click('Choose Service'); await options('Surgery fee',/Medical fee|Laboratory test/);
    }
    if(role==='doctor'){
      await click('My Patients'); await action('View details');
      check(!(await snapshot()).includes('Technical references'),'staff details omit database keys');
      await click('Close');
      await click('Follow-up appointments'); await click('Book follow-up'); await click('Choose Service');
      await options('Medical fee',/Surgery fee|Laboratory test/); await click('Cancel'); await click('Cancel');
    }
    if(role==='nurse'||role==='doctor'){
      await click(role==='doctor'?'Orders':'Vitals and Triage');
      await click(role==='doctor'?'Create order':'Record observations');
      await click('Choose Visit'); await options('Current Patient',/Past Patient/);
      await options('Admitted Patient',/Past Patient/);
      if(role==='doctor'){
        await enter('Search all records','Patient');
        await options('Current Patient',/Past Patient/);
      }
      if(role==='nurse'){
        await pick('Current Patient');
        await rejected('Pulse','1234567890123');
        await enter('SpO2','101');
        check((await snapshot()).includes('cannot exceed 100'),'SpO2 over 100 rejected');
        await click('Cancel'); await click('Notes and Handover'); await click('Write note');
        await click('Choose Visit'); await pick('Admitted Patient');
        check(await button('Choose Recipient').count()===0,'ordinary note has no recipient');
        await pick('Nursing');
        await page.getByRole('menuitem',{name:'Handover',exact:true}).click();
        await settle(); await click('Choose Recipient');
        await options('Ward Nurse',/Outside Nurse/);
      }
    }
    if(role==='head_nurse'){
      await click('Ward Nurses'); await click('Set ward membership');
      check(await button('Choose Nurse').isDisabled(),'ward required before nurse');
      await click('Choose Ward'); await options('Assigned Ward',/Outside Ward/);
      await pick('Assigned Ward'); await click('Choose Nurse');
      await options('Ward Nurse',/Outside Nurse/);
      await pick('Ward Nurse'); await click('Choose Ward'); await pick('Surgery Ward');
      check(!(await snapshot()).includes('Ward Nurse'),'ward change clears nurse');
      await click('Choose Nurse'); await options('Outside Nurse',/Ward Nurse/);
    }
    if(role==='lab'){
      await click('Test Configuration'); await options('Laboratory test',/Medical fee|Surgery fee/);
      await action('Add / update component');
      await rejected('Component code','qqqqqqqqqqqq');
      await rejected('Component name','qqqqqqqqqqqq');
      await click('Save');
      await click('Cancel'); await click('Pending Orders'); await action('Collect specimen');
      await rejected('Specimen type','qqqqqqqqq');
      await rejected('Barcode','A'.repeat(129));
    }
    if(role==='billing'){
      await click('Collect Payment'); await click('Record cash payment');
      await rejected('Amount (PKR)','1111111111111');
      await click('Cancel'); await click('Invoice Lines'); await action('Set discount');
      await enter('Line discount (PKR)','101'); await click('Save');
      check(/discount cannot|discount must|discount exceeds/i.test(await snapshot()),'discount above total rejected');
      await click('Cancel'); await click('Invoices'); await action('Add consultation charge');
      await click('Choose Consultation or follow-up'); await options('Medical fee',/Surgery fee|Laboratory test/);
      await click('Cancel'); await click('Cancel');
      setup.encounter_board.find(r=>r.id==='closed').status='open';
      await action('Add consultation charge');
      check(await button('Choose Consultation or follow-up').isDisabled(),'open consultation cannot be billed');
    }
    console.log('Completed',role,pages[role].length,'pages');
  }catch(e){
    check(false,e.message.slice(0,400)+'\n'+(await snapshot()).slice(-1000));
  }finally{
    check(!writes.length,'unexpected submissions '+writes);
    check(!errors.length,'browser errors '+errors);
    await page.close();
  }
}
try{
  if(isolated){
    const root=realpathSync('build/care-mock');
    server=createServer((req,res)=>sendWebAsset(root,req,res));
    await new Promise((resolve,reject)=>server.once('error',reject).listen(0,'127.0.0.1',resolve));
    base='http://127.0.0.1:'+server.address().port;
  }
  for(let i=0;i<roles.length;i+=2) await Promise.all(roles.slice(i,i+2).map(exercise));
}finally{
  await browser.close();
  server?.close();
}
console.log({opened,checks,failures});
if(failures)process.exitCode=1;
