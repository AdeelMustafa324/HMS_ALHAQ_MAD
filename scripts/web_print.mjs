// Verify the web print path with a synthetic record. Stop at the PDF blob in headless Chrome.
import {openBrowser,button,enter,signInPage} from './web_roles.mjs';
import {accounts} from './staging.mjs';
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs';
import assert from 'node:assert/strict';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
const state=JSON.parse(readFileSync('build/webqa-journey-1.json'));
const cases=[
 ['billing','Collect Payment','receipt',[state.cashbilling,state.cashreceptionist]],
 ['billing','Invoices','invoice',[state.ininvoice,state.outinvoice]],
 ['lab','Released Reports','report',[state.result]],
 ['receptionist','Visits and Queue','token slip',[state.visit]],
 ['doctor','My Patients','consultation slip',[state.visit]]
];
const browser=await openBrowser();
mkdirSync('build/print_samples',{recursive:true});
try{
 for(const [role,title,kind,ids] of cases){
   assert.equal(accounts[role].username,'hms.'+role);
   const page=await browser.newPage({viewport:{width:1640,height:1300}});
   page.setDefaultTimeout(18000);
   let phase='login';
   try{
     await page.addInitScript(()=>{
       const create=URL.createObjectURL.bind(URL);
       URL.createObjectURL=blob=>{
         if(blob.type==='application/pdf'){
           window.qaDocument=blob;
         }
         return create(blob);
       };
     });
     await signInPage(page,role);
     phase='navigation';
     await button(page,title).click();
     await page.waitForTimeout(700);
     phase='filter';
     const term=kind.endsWith('slip')?state.visit:'DEMO Web Journey';
     const search=page.waitForResponse(r=>r.url().endsWith('/rpc/search_records')&&r.request().method()==='POST'&&r.request().postDataJSON().p_search===term);
     await enter(page,'Search all records',term);
     const rows=await (await search).json();
     assert(rows.length>0&&rows.every(row=>row.full_name==='DEMO Web Journey'));
     const index=rows.findIndex(r=>ids.includes(r.id));
     assert(index>=0);
     await page.waitForTimeout(700);
     phase='actions';
     await page.getByRole('button',{name:'Record actions',exact:true}).nth(index).click();
     const auth=page.waitForResponse(r=>r.url().endsWith('/rpc/hms_command')&&r.request().method()==='POST'&&r.request().postDataJSON().p_action==='print');
     phase='generate';
     const [,response]=await Promise.all([page.getByRole('menuitem',{name:'Print '+kind}).click(),auth]);
     assert(response.ok());
     phase='PDF';
     const [viewer]=await Promise.all([page.waitForEvent('popup'),button(page,'Open PDF').click()]);
     await viewer.waitForLoadState('domcontentloaded');
     assert(viewer.url().startsWith('blob:'));
     await viewer.close();
     await page.waitForFunction(()=>window.qaDocument?.size>1000);
     const bytes=Buffer.from(await page.evaluate(async()=>Array.from(new Uint8Array(await window.qaDocument.arrayBuffer()))));
     assert.equal(bytes.subarray(0,5).toString(),'%PDF-');
     writeFileSync('build/print_samples/browser-'+kind+'.pdf',bytes);
     console.log('PASS',role,kind,'authorization and PDF generated',bytes.length,'bytes');
     phase='logout';
     await page.waitForTimeout(1200);
     await button(page,'Log out').click();
     await page.getByRole('textbox',{name:'Username'}).first().waitFor();
   }catch(e){
    console.error('FAIL',role,kind,phase,e.name,phase==='logout'?e.message.split('\n')[0].slice(0,110):'');
    process.exitCode=1;
   }finally{await page.close();}
 }
}finally{await browser.close();}
