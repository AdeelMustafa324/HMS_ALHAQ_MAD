import assert from 'node:assert/strict';
import {ensureAdmin} from './initial_admin.mjs';
import {fixtureUsername,accounts,persist,generate,signIn,service,read,staff,command,logout} from './staging.mjs';
if(!process.argv.includes('--provision-synthetic'))throw Error('Use --provision-synthetic only on the empty HMS test project.');
const server=service();
async function onboard(role,body,admin){
 const name=accounts[role]&&!accounts[role].pending?fixtureUsername(role):'hms.'+role;
 if(!accounts[role]){
   const issued=admin ? await staff(admin,'create-staff',{username:'setup.'+role,...body}) : await ensureAdmin(server);
   if(!issued)throw Error('Existing administrator detected. No password or account was changed.');
   accounts[role]={username:name,password:generate(),pending:{username:issued.username,password:issued.one_time_password??issued.password}};
   persist();
 }
 const row=accounts[role];
 if(row.pending){
   const exists=await read(server,'security','profiles','id',{username:name});
   if(!exists.length){
     const pending=await signIn(row.pending);
     try{
       const limited=await read(pending,'security','profiles','id');
       assert.equal(limited.length,0,'pending session must not read profiles');
       await staff(pending,'complete-first-login',{username:name,password:row.password});
     }finally{await logout(pending)}
   }
   delete row.pending;
   persist();
 }
 const db=await signIn(row);
 const profiles=await read(db,'security','profiles','id,roles,status,username',{username:name});
 assert.equal(profiles.length,1);
 assert.equal(profiles[0].status,'active');
 assert.deepEqual(profiles[0].roles,body.roles);
 row.id=profiles[0].id;
 persist();
 console.log('PASS staff setup, sign-in and own profile',role);
 return db;
}
let admin;
try{
 admin=await onboard('admin',{roles:['admin']});
 assert.equal(await ensureAdmin(server),false);
 if(process.argv.includes('--admin-only'))console.log('PASS second bootstrap left the admin unchanged');
 else{
 const dept=await command(admin,'hospital','save_department',{name:'DEMO Medicine',code:'HMS-QA-MED',status:'active'},'webqa-medicine-1');
 const lab=await command(admin,'hospital','save_department',{name:'DEMO Laboratory',code:'HMS-QA-LAB',status:'active'},'webqa-laboratory-1');
 for(const role of ['receptionist','doctor','nurse','head_nurse','lab','billing','verifier','relief']){
   const primary=role==='verifier'?'lab':role==='relief'?'nurse':role;
   const member=await onboard(role,{full_name:'DEMO '+role.replaceAll('_',' '),roles:[primary],
     employee_code:'WEBQA-'+role,department_id:primary==='lab'?lab:dept,
     ...(role==='doctor'?{registration_number:'QA-MED-01',specialization:'DEMO Medicine'}:{})},admin);
   await logout(member);
 }
 }
}finally{if(admin)await logout(admin)}
