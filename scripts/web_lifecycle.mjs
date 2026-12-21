// Only the temporary test account created here may be changed. Never log browser inputs.
import {openBrowser,button,enter,field,semantics,url} from './web_roles.mjs';
import {generate,sessions,staff,accounts} from './staging.mjs';
import assert from 'node:assert/strict';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
assert.equal(accounts.admin.username,'hms.admin');
await sessions(['admin'],async({admin})=>{
 const browser=await openBrowser();
 const page=await browser.newPage({viewport:{width:1450,height:1090}});
 page.setDefaultTimeout(25000);
 const tag='wb'+crypto.randomUUID().slice(0,7);
 const pass=generate(),next=generate(),name=tag+'.ready';
 let staff_id,disabled=false,step='create';
 const signIn=async(username,password)=>{
   await field(page,'Username').waitFor();
   await enter(page,'Username',username);
   await enter(page,'Password',password);
   await page.keyboard.press('Enter');
 };
 const waitText=async text=>page.getByText(text,{exact:false}).first().waitFor({state:'attached'});
 const scope=async name=>page.getByRole('button',{name,exact:true}).first().waitFor();
 try{
  const issued=await staff(admin,'create-staff',{username:tag+'.setup',roles:['receptionist','billing'],full_name:'DEMO Web login lifecycle'});
  assert(issued.id&&!Object.values(accounts).some(a=>a.id===issued.id));
  staff_id=issued.id;
  await page.goto(url);
  await semantics(page);
  step='initial';
  await signIn(issued.username,issued.one_time_password);
  await scope('Complete setup');
  step='mismatch';
  await enter(page,'New username',name);
  await enter(page,'New password',pass);
  await enter(page,'Confirm new password',next);
  await button(page,'Complete setup').click();
  await waitText('Passwords do not match');
  step='setup';
  await enter(page,'Confirm new password',pass);
  await button(page,'Complete setup').click();
  await field(page,'Username').waitFor();
  await waitText('Account ready');
  console.log('PASS first login, mismatched confirmation rejected, setup and sign-out');
  step='workspace';
  await signIn(name,pass);
  await scope('Change password');
  step='change';
  await button(page,'Change password').click();
  await enter(page,'New password',next);
  await enter(page,'Confirm new password',next);
  await button(page,'Save').click();
  await field(page,'Username').waitFor();
  step='retired';
  await signIn(name,pass);
  await waitText('Unable to sign in');
  await signIn(name,next);
  await scope('Change password');
  console.log('PASS changed password, automatic logout, old password denied, new password accepted');
  step='deactivate';
  await button(page,'Change password').click();
  await field(page,'New password').waitFor();
  await staff(admin,'set-staff-status',{staff_id,status:'inactive'});
  disabled=true;
  await field(page,'Username').waitFor({timeout:55000});
  assert.equal(await field(page,'New password').count(),0);
  await page.reload();
  await semantics(page);
  await field(page,'Username').waitFor();
  console.log('PASS administrator deactivation locked active browser including open dialog and reload');
 }catch(e){
   console.error('FAIL browser stage',step,e.name);
   const labels=await page.getByRole('button').evaluateAll(nodes=>nodes.map(n=>n.getAttribute('aria-label')).filter(x=>x&&x.length<26));
   console.log('controls',labels.filter(x=>['Save','Log out','Change password','Sign in','Complete setup','Sign out','Cancel'].includes(x)));
   process.exitCode=1;
 }finally{
   await browser.close();
   if(staff_id&&!disabled)await staff(admin,'set-staff-status',{staff_id,status:'inactive'});
 }
});
