// Browser-only draft, never saved as a clinical note.
import {openBrowser,signInPage,semantics,enter,button,field} from './web_roles.mjs';
import {accounts} from './staging.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const visit=JSON.parse(readFileSync('build/webqa-journey-1.json')).visit;
assert(visit&&accounts.doctor.username==='hms.doctor');
const browser=await openBrowser();
const page=await browser.newPage({viewport:{width:1550,height:1270}});
page.setDefaultTimeout(15000);
const note='DEMO browser draft only';
let phase='login',commands=0;
page.on('request',r=>{if(r.method()==='POST'&&r.url().endsWith('/rpc/hms_command'))commands++;});
async function openDraft(){
 phase='workspace';
 await button(page,'Notes and Handover').click();
 await button(page,'Write note').click();
 await button(page,'Choose Visit').click();
 phase='visit selection';
 const match=page.waitForResponse(r=>r.url().endsWith('/rpc/search_records')&&r.request().method()==='POST'&&r.request().postDataJSON().p_search===visit);
 await enter(page,'Search all records',visit);
 const rows=await (await match).json();
 const index=rows.findIndex(r=>r.id===visit);
 assert(index>=0&&rows[index].full_name==='DEMO Web Journey');
 await page.waitForTimeout(550);
 await page.getByRole('button',{name:/DEMO Web Journey/}).nth(index).click();
 await field(page,'Clinical note *').waitFor();
}
try{
 await signInPage(page,'doctor');
 await openDraft();
 phase='autosave';
 await enter(page,'Clinical note *',note);
 await page.getByText('Draft saved on this device',{exact:false}).first().waitFor({state:'attached'});
 const plain=await page.evaluate(text=>Object.values(localStorage).some(value=>value.includes(text)),note);
 assert.equal(plain,false);
 await button(page,'Close and keep draft').click();
 await page.reload();
 await semantics(page);
 await openDraft();
 phase='recovery';
 await page.getByText('Recovered your saved draft',{exact:false}).first().waitFor({state:'attached'});
 await field(page,'Clinical note *').click();
 await page.waitForTimeout(400);
 const recovered=await page.evaluate(text=>{
   let focused=document.activeElement;
   while(focused?.shadowRoot?.activeElement)focused=focused.shadowRoot.activeElement;
   return focused?.value===text;
 },note);
 assert(recovered,'focused value does not match');
 phase='discard';
 await button(page,'Discard draft').click();
 await button(page,'Discard').click();
 await button(page,'Log out').click();
 await field(page,'Username').waitFor();
 assert.equal(commands,0);
 console.log('PASS synthetic browser draft, no plaintext note in localStorage, reload recovery, discard, no clinical writes');
}catch(e){
 console.log('FAIL',phase,e.name);
 const snapshot=await page.locator('body').ariaSnapshot();
 console.log(snapshot.split('\n').filter(s=>s.includes('button')||s.includes('draft')||s.includes('Clinical note')).slice(-14).join('\n'));
 process.exitCode=1;
}finally{await browser.close();}
