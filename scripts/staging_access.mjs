// Exercises staff lifecycle using only accounts created by this test invocation.
import assert from 'node:assert/strict';
import {accounts,staff,signIn,generate,read,logout,sessions,service} from './staging.mjs';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
const tag='qa'+crypto.randomUUID().slice(0,7);
const profile={full_name:'DEMO access lifecycle',roles:['billing']};
const server=service();
const connect=async pair=>signIn({username:pair.username,password:pair.one_time_password});
const denied=async(db,id)=>{
 const {data,error}=await db.schema('security').from('profiles').select('id').eq('id',id);
 assert.ok((!error&&data.length===0)||['PGRST301','PGRST303','42501'].includes(error?.code),'a revoked session still has access');
};
await sessions(['admin','billing'],async({admin,billing})=>{
 const accountsBefore=(await server.auth.admin.listUsers({perPage:100})).data.users.length;
 await assert.rejects(()=>staff(billing,'create-staff',{...profile,username:tag+'.deny'}),/403/);
 await assert.rejects(()=>staff(admin,'create-staff',{...profile,username:tag+'.dup',roles:['doctor'],specialization:'Test',registration_number:'QA-MED-01'}),/409/);
 assert.equal((await server.auth.admin.listUsers({perPage:100})).data.users.length,accountsBefore);
 const unused=await staff(admin,'create-staff',{...profile,username:tag+'.unused'});
 assert.ok(unused.id&&unused.id!==accounts.admin.id);
 await staff(admin,'delete-staff',{staff_id:unused.id});
 assert.equal((await read(server,'security','profiles','id',{id:unused.id})).length,0);
 assert.equal((await server.auth.admin.listUsers({perPage:100})).data.users.length,accountsBefore);
 console.log('PASS role restriction, duplicate doctor rollback, unused profile and Auth removal');
 const item=await staff(admin,'create-staff',{...profile,username:tag+'.pending'});
 const staff_id=item.id;
 const clients=[];
 const open=async pair=>{const db=await connect(pair);clients.push(db);return db;};
 const set=status=>staff(admin,'set-staff-status',{staff_id,status});
 let deactivated=false;
 try{
  const first=await open(item);
  await denied(first,staff_id);
  const password=generate();
  await staff(first,'complete-first-login',{username:tag+'.staff',password});
  await denied(first,staff_id);
  const fresh=await open({username:tag+'.staff',one_time_password:password});
  const replacement=generate();
  await staff(fresh,'change-own-password',{password:replacement});
  await denied(fresh,staff_id);
  console.log('PASS onboarding, session retirement, own password change');
  const member=await open({username:tag+'.staff',one_time_password:replacement});
  await staff(admin,'rename-staff',{staff_id,username:tag+'.updated'});
  await denied(member,staff_id);
  const renamed=await open({username:tag+'.updated',one_time_password:replacement});
  await set('inactive');
  deactivated=true;
  await denied(renamed,staff_id);
  await set('active');deactivated=false;
  await denied(renamed,staff_id);
  const restored=await open({username:tag+'.updated',one_time_password:replacement});
  const reset=await staff(admin,'reset-password',{staff_id});
  await denied(restored,staff_id);
  const pending=await open(reset);
  const newer=await staff(admin,'reset-password',{staff_id});
  assert.ok(newer.one_time_password!==reset.one_time_password);
  await denied(pending,staff_id);
  const next=await open(newer);
  const final=generate();
  await staff(next,'complete-first-login',{username:tag+'.done',password:final});
  const finished=await open({username:tag+'.done',one_time_password:final});
  assert.equal((await read(finished,'security','profiles','id',{id:staff_id})).length,1);
  console.log('PASS rename, deactivation, reactivation, repeated reset, mandatory setup and recovery');
 }finally{
  if(!deactivated)await set('inactive');
  await Promise.allSettled(clients.map(logout));
  console.log('PASS lifecycle fixture deactivated; retained audit history');
 }
});
