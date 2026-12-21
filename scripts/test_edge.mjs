import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
import {ensureAdmin} from './initial_admin.mjs';
registerHooks({resolve(s,c,next){return next(s==='npm:@supabase/supabase-js@2'?'@supabase/supabase-js':s,c);}});
const actor=crypto.randomUUID(),target=crypto.randomUUID(),session=crypto.randomUUID();
let handler,role='admin',expired=false,setup=false,taken=false,fail=false,last,attempts=0;
const token='test.'+Buffer.from(JSON.stringify({session_id:session})).toString('base64url')+'.test';
globalThis.Deno={serve(callback){handler=callback;},env:{get(name){return name==='SUPABASE_URL'?'http://synthetic.invalid':name==='SUPABASE_SERVICE_ROLE_KEY'?'synthetic-key':undefined;}}};
globalThis.fetch=async(input,options)=>{
 const req=new Request(input,options),url=new URL(req.url);
 assert.ok(url.hostname==='synthetic.invalid');
 const path=url.pathname;
 if(path==='/auth/v1/user')return Response.json({id:actor,aud:'authenticated',app_metadata:{must_change_password:setup,one_time_password_expires_at:new Date(Date.now()+(expired?-1:1)*100000).toISOString()}});
 if(path==='/rest/v1/profiles'){
  const byName=url.searchParams.has('username');
  return Response.json(byName?(taken?[{id:target}]:[]):[{id:actor,roles:[role],username:'fixture',status:'active'}]);
 }
 if(path.startsWith('/rest/v1/rpc/')){
  if(path.endsWith('failed_setup'))attempts++;
  return Response.json(true);
 }
 if(path.startsWith('/auth/v1/admin/users')){
  if(['PUT','POST'].includes(req.method))last=await req.json();
  if(fail)return Response.json({message:'transaction rejected'},{status:400});
  return Response.json({id:target,aud:'authenticated'});
 }
 throw Error('Unexpected mocked route');
};
const call=async(body,method='POST',signed=true)=>handler(new Request('http://localhost/',{method,headers:signed?{Authorization:'Bearer '+token}:{},body:method==='POST'?JSON.stringify(body):undefined}));
const fixtures={
 'create-staff':{username:'AbC',full_name:'Fixture',roles:['receptionist']},
 'reset-password':{staff_id:target},'rename-staff':{staff_id:target,username:'renamed'},
 'delete-staff':{staff_id:target},'set-staff-status':{staff_id:target,status:'inactive'},
 'change-own-password':{password:' synthetic phrase '},
 'complete-first-login':{username:'new.name',password:' synthetic phrase '},
};
for(const [name,body] of Object.entries(fixtures))test(name,async()=>{
 await import(new URL('../supabase/functions/'+name+'/index.ts',import.meta.url));
 role='admin';setup=false;last=null;
 assert.equal((await call(body,'OPTIONS')).status,200);
 assert.equal((await call(body,'GET')).status,405);
 assert.equal((await call(body,'POST',false)).status,401);
 role='nurse';
 if(!['change-own-password','complete-first-login'].includes(name)){
  assert.equal((await call(body)).status,403);role='admin';
  setup=true;assert.equal((await call(body)).status,403);setup=false;
 }
 if(['reset-password','rename-staff','delete-staff'].includes(name))assert.equal((await call({...body,staff_id:actor})).status,400);
 if(name==='create-staff'){
  for(const roles of [['doctor','lab'],['admin','billing'],['nurse','nurse'],['consultant']])assert.equal((await call({...body,roles})).status,400);
  for(const patch of [
   {username:'---'}, {username:'two..dots'}, {username:'.invalid'},
   {employee_code:'X'.repeat(33)}, {employee_code:'ab cd'}, {employee_code:123},
   {employee_code:'///'}, {designation:'123'}, {phone:false}, {phone:'bad'},
   {phone:'03001234567'}, {full_name:'1234'}, {full_name:'A\nB'}, {department_id:'broken'},
   {qualification:'MD'}, {roles:['doctor'],specialization:'Test',registration_number:'-'},
   {roles:['doctor'],specialization:'Test',registration_number:'A',qualification:'X'.repeat(201)},
  ]) assert.equal((await call({...body,...patch})).status,400,JSON.stringify(patch));
  assert.equal(last,null);
  for(const roles of [['receptionist','billing'],['head_nurse','nurse']]) {
   assert.equal((await call({...body,roles,employee_code:'EMP-001',phone:'+923001234567'})).status,201);
   assert.equal(last.app_metadata.hms_event.profile.employee_code,'EMP-001');
  }
  taken=true;assert.equal((await call({...body,username:'aBc'})).status,409);taken=false;
 }
 if(name==='complete-first-login'){
  assert.equal((await call(body)).status,403);
  setup=true;expired=true;assert.equal((await call(body)).status,403);expired=false;
  taken=true;assert.equal((await call(body)).status,409);taken=false;
  for(const password of ['short','Hms1!temporary','fixture123','new.name','new.name123','x'.repeat(129)])assert.equal((await call({...body,password})).status,400);
  assert.equal((await call({...body,username:'ROOT'})).status,400);
  assert.ok(attempts>=9);
 }
 if(name==='change-own-password'){
  for(const password of ['short','x'.repeat(129),'        ','fixture123','Hms1!temporary'])assert.equal((await call({password})).status,400);
 }
 if(['create-staff','complete-first-login'].includes(name)){
  fail=true;const rejected=await call(body);assert.equal(rejected.status,409);
  assert.ok(!('one_time_password' in await rejected.json()));fail=false;
 }
 const res=await call(body);assert.ok(res.ok,name+' '+res.status);
 const result=await res.json();
 if(['create-staff','reset-password'].includes(name)){
  assert.match(result.one_time_password,/^Hms1![0-9a-f]{36}$/);
  assert.equal(last.password,result.one_time_password);
  if(name==='reset-password'){
    const second=await (await call(body)).json();
    assert.notEqual(second.one_time_password,result.one_time_password);
    assert.equal(last.password,second.one_time_password);
  }
  assert.equal(res.headers.get('cache-control'),'no-store');
  assert.ok(last.app_metadata.must_change_password);
  assert.ok(Math.abs(Date.parse(last.app_metadata.one_time_password_expires_at)-Date.now()-259200000)<5000);
  assert.ok(!JSON.stringify(last.app_metadata).includes(last.password));
  if(name==='create-staff')assert.equal(result.username,'abc');
 }else assert.ok(!('one_time_password' in result));
 if('password' in body)assert.ok(last.password===body.password && last.app_metadata.must_change_password===false);
 if(name==='complete-first-login')assert.ok(last.email==='new.name@hms.local' && last.app_metadata.one_time_password_expires_at===null);
});
test('bootstrap issues a single expiring password and is idempotent after rename',async()=>{
 let created=0,issued;
 const query={rpc:async()=>({data:false}),schema:()=>query,from:()=>query,select:()=>query,contains:()=>query,limit:()=>({data:created?[{username:'changed'}]:[]}),
  auth:{admin:{createUser:async payload=>{created++;issued=payload;return {};}}}};
 const account=await ensureAdmin(query);
 assert.equal(account.password,issued.password);
 assert.match(account.password,/^Hms1![0-9a-f]{36}$/);
 assert.equal(issued.app_metadata.must_change_password,true);
 assert.ok(Date.parse(issued.app_metadata.one_time_password_expires_at)>Date.now());
 assert.equal(await ensureAdmin(query),false);
 assert.equal(created,1);
});
