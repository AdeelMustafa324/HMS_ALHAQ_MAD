import {readFileSync} from 'node:fs';
import {chromium} from 'playwright-core';
import {accounts,project} from './staging.mjs';
import {pathToFileURL} from 'node:url';
export const workspaces={admin:'Administrator',receptionist:'Receptionist',doctor:'Doctor',nurse:'Nurse',head_nurse:'Head Nurse',lab:'Laboratory',billing:'Billing'};
export const url='http://127.0.0.1:5237/';
export async function semantics(page){
 await page.locator('flt-semantics-placeholder').evaluate(e=>e.click());
}
export const button=(page,name)=>page.getByRole('button',{name,exact:true}).first();
export const field=(page,name)=>page.getByRole('textbox',{name,exact:true}).first();
export async function enter(page,name,value){
 const input=field(page,name);
 await input.click();
 await page.waitForTimeout(180);
 await page.keyboard.press('Control+A');
 await page.keyboard.type(value,{delay:22});
 await page.waitForTimeout(160);
}
export async function signInPage(page,role){
 await page.goto(url);
 await semantics(page);
 await enter(page,'Username',accounts[role].username);
 await enter(page,'Password',accounts[role].password);
 await page.keyboard.press('Enter');
}
export async function openBrowser(){
 return chromium.launch({channel:'chrome',headless:true});
}
async function testRole(browser,role){
 const page=await browser.newPage({viewport:{width:1500,height:1440}});
 page.setDefaultTimeout(25000);
 if(process.argv.includes('--inspect')){
   page.on('requestfailed',req=>console.log('request failed',new URL(req.url()).pathname,req.failure()?.errorText));
   page.on('response',r=>{if(r.url().includes('/rest/'))console.log(r.status(),new URL(r.url()).pathname)});
 }
 const errors=[];
 page.on('pageerror',e=>errors.push(e.name));
 page.on('response',r=>{if(r.url().startsWith(project)&&r.status()>=400)errors.push(r.status()+' '+new URL(r.url()).pathname);});
 try{
   await signInPage(page,role);
   const title=workspaces[role]+' workspace';
   await page.getByText(title,{exact:false}).first().waitFor({state:'attached'});
   await page.waitForLoadState('networkidle');
   if(process.argv.includes('--inspect'))console.log((await page.locator('body').ariaSnapshot()).slice(0,750));
   if(process.argv.includes('--pages')){
     const catalog=JSON.parse(readFileSync('build/workspaces.json','utf8'));
     for(const item of catalog[role]){
       const request=page.waitForResponse(r=>r.request().method()==='GET' && new URL(r.url()).pathname==='/rest/v1/'+item.table,{timeout:35000});
       const [,response]=await Promise.all([button(page,item.title).click(),request]);
       if(!response.ok())throw Error('page read failed');
       await page.waitForLoadState('networkidle');
       if(errors.length) throw Error('page response failure');
       console.log('PASS',role,item.title);
     }
   }
   await page.reload();
   await semantics(page);
   await page.getByText(title,{exact:false}).first().waitFor({state:'attached'});
   await page.waitForTimeout(350);
   await page.waitForLoadState('networkidle');
   await button(page,'Log out').click();
   await field(page,'Username').waitFor();
   await page.reload();
   await semantics(page);
   await field(page,'Username').waitFor();
   if(errors.length)throw Error('response failure');
   console.log('PASS',role,'web login, workspace, reload, logout, reload');
 }catch(e){
   console.error('FAIL',role,e.name,errors.slice(0,4),e.name==='TimeoutError'?e.message.split('\n').slice(0,3).join(' '):'');
   const snapshot=(await page.locator('body').ariaSnapshot()).replaceAll(accounts[role].password,'[redacted]').replace(/textbox[^\n]*/g,'input');
   console.log(snapshot.slice(0,360));
   process.exitCode=1;
 }finally{await page.close()}
}
if(import.meta.url===pathToFileURL(process.argv[1]??'').href){
 const browser=await openBrowser();
 const roles=process.argv.slice(2).filter(x=>x in workspaces);
 try{for(const role of roles.length?roles:Object.keys(workspaces))await testRole(browser,role)}
 finally{await browser.close()}
}
