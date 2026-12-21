import {openBrowser,button,enter,field,signInPage} from './web_roles.mjs';
import {sessions,read,accounts} from './staging.mjs';
import assert from 'node:assert/strict';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
assert.equal(accounts.receptionist.username,'hms.receptionist');
const name='DEMO Browser Registration';
const lookup=()=>sessions(['receptionist'],db=>read(db.receptionist,'patient','patients','id,mr_number',{full_name:name}));
const browser=await openBrowser();
const page=await browser.newPage({viewport:{width:1450,height:1370}});
page.setDefaultTimeout(16000);
try{
 const existing=await lookup();
 await signInPage(page,'receptionist');
 await button(page,'Register patient').waitFor();
 await page.waitForTimeout(1100);
 if(!existing.length){
   await button(page,'Register patient').click();
   await field(page,'Full name *').waitFor({timeout:6000});
   await enter(page,'Full name *',name);
   const save=page.waitForResponse(r=>r.url().endsWith('/rpc/hms_command')&&r.request().method()==='POST');
   const [,response]=await Promise.all([button(page,'Save').click(),save]);
   assert(response.ok(),'registration failed '+response.status());
   console.log('PASS patient creation in Flutter web form');
 }
 const rows=await lookup();
 assert.equal(rows.length,1);
 assert(rows[0].mr_number);
 await page.setViewportSize({width:390,height:844});
 await page.waitForTimeout(700);
 await enter(page,'Search all records',rows[0].mr_number);
 await page.getByRole('group',{name:new RegExp(name)}).first().waitFor({state:'attached'});
 await button(page,'Record actions').click();
 await page.getByRole('menuitem',{name:'View details'}).click();
 await button(page,'Close').click();
 await button(page,'Open navigation').click();
 await button(page,'Log out').click();
 await field(page,'Username').waitFor();
 console.log('PASS unique MR, mobile search, details, drawer and logout');
}catch(e){
 console.log(e.name,e.message.split('\n')[0].replaceAll(accounts.receptionist.password,'[hidden]'));
 console.log((await page.locator('body').ariaSnapshot()).replaceAll(accounts.receptionist.password,'[hidden]').replace(/textbox[^\n]*/g,txt=>txt.split(':')[0]).slice(-1000));
 process.exitCode=1;
}finally{await browser.close();}
