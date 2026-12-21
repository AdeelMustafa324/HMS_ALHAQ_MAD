// Only the Auth sign-in and local session logout affect session state.
import {readFileSync} from 'node:fs';
import {parseEnv} from 'node:util';
import {pathToFileURL} from 'node:url';
import {createClient} from '@supabase/supabase-js';

export const project='https://wcqupnyrowjovqabocrr.supabase.co';
const schemas={security:'profiles',hospital:'departments',patient:'patients',
 clinical:'clinical_notes',laboratory:'lab_results',finance:'invoices',common:'notifications'};
const functions=['create-staff','reset-password','rename-staff','complete-first-login','set-staff-status','delete-staff','change-own-password'];
function file(name){
 try{return parseEnv(readFileSync(new URL('../'+name,import.meta.url),'utf8'));}
 catch{return {};}
}
export function client(key){
 return createClient(project,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false},
 global:{fetch:(url,init)=>fetch(url,{...init,redirect:'error',signal:AbortSignal.timeout(15000)})}});
}
export async function login(key,name,password){
 const db=client(key);
 const {data,error}=await db.auth.signInWithPassword({email:name+'@hms.local',password});
 if(error||!data.user||data.user.app_metadata?.must_change_password===true){
  if(data.user)await logout(db);
  throw Error('Sign-in or setup required');
 }
 return {db,id:data.user.id};
}
export async function logout(db){
 try{await db.auth.signOut({scope:'local'});}catch{}
}

export async function check(){
 const pub=file('.env.flutter'), server=file('.env');
 const env={...pub,...server,...process.env};
 // Never mix another project's shell credentials with the pinned demo project.
 if(process.env.SUPABASE_URL && process.env.SUPABASE_URL.replace(/\/$/,'')!==project){
  console.log('INFO  Shell project mismatch - using project files only for Supabase settings');
  for(const name of ['SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY','SUPABASE_SECRET_KEY','HMS_SCHEMA_VERSION']){
   env[name]=server[name]??pub[name];
  }
  if(server.SUPABASE_URL?.replace(/\/$/,'')!==project)env.SUPABASE_URL=undefined;
 }
 let ok=true;
 function report(label,status,action){
  console.log((status===null?'UNKNOWN':status?'PASS':'FAIL')+'  '+label+' - '+(status?'ready':action));
  if(status!==true)ok=false;
 }
 for(const name of ['SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY','SUPABASE_SECRET_KEY','HMS_SCHEMA_VERSION'])
  report(name,!!env[name],'set '+name+' in the ignored environment file');
 const key=env.SUPABASE_PUBLISHABLE_KEY,secret=env.SUPABASE_SECRET_KEY;
 const allowed=['SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY','HMS_SCHEMA_VERSION'];
 const safe=env.SUPABASE_URL?.replace(/\/$/,'')===project&&pub.SUPABASE_URL?.replace(/\/$/,'')===project&&
  env.HMS_SCHEMA_VERSION==='staff_v2'&&pub.HMS_SCHEMA_VERSION==='staff_v2'&&key===pub.SUPABASE_PUBLISHABLE_KEY&&
  key?.startsWith('sb_publishable_')&&key!==secret&&Object.keys(pub).every(k=>allowed.includes(k));
 report('Public Flutter configuration',!!safe,'use only the three matching public settings in .env.flutter for the new project');
 if(!safe||!secret){
  console.log('UNKNOWN  Live checks skipped - resolve local configuration first');
  return null;
 }
 const service=client(secret);
 for(const [schema,table] of Object.entries(schemas)){
  let status=0;
  if(service)try{status=(await service.schema(schema).from(table).select('id',{head:true}).limit(0)).status;}catch{}
  report(schema,status>=200&&status<300,status===0?'no HTTP response - check connectivity':status===406?'add to Data API exposed schemas':'verify service key, grants and table access (HTTP '+status+')');
 }
 let probe=null;
 if(service)try{
  const {data,error}=await service.schema('security').rpc('live_staff_session',{p_id:crypto.randomUUID(),p_session:crypto.randomUUID()});
  if(!error)probe=data===false;
  else if(error.code==='PGRST202')probe=false;
 }catch{}
 report('109 live_staff_session RPC',probe,'verify security schema exposure and the final read-only SELECT of 109');
 console.log('INFO  Trigger and policy counts require the read-only SQL check in migration 109');
 for(const name of functions){
  let status=0;
  if(safe)try{
   const endpoint=project+'/functions/v1/'+name;
   const pre=await fetch(endpoint,{method:'OPTIONS',headers:{Origin:'http://localhost','Access-Control-Request-Method':'POST'},redirect:'error',signal:AbortSignal.timeout(12000)});
   report(name+' preflight HTTP '+pre.status,pre.ok && !!pre.headers.get('access-control-allow-origin'),'check deployment and CORS');
   await pre.body?.cancel();
   const r=await fetch(endpoint,{method:'POST',headers:{apikey:key,'Content-Type':'application/json'},body:'{}',redirect:'error',signal:AbortSignal.timeout(12000)});
   status=r.status;
   await r.body?.cancel();
  }catch{}
  report(name+(status?' HTTP '+status:' no response'),status===401,!status?'check connectivity':'deploy this function and check unauthenticated POST handling');
 }
 if(!env.HMS_DEMO_ADMIN_PASSWORD&&!env.HMS_DEMO_ADMIN_USERNAME&&process.platform==='win32'&&process.env.LOCALAPPDATA){
  const {accounts}=await import('./staging_vault.mjs');
  if(accounts.admin?.username==='hms.admin'&&!accounts.admin.pending){
   env.HMS_DEMO_ADMIN_USERNAME=accounts.admin.username;
   env.HMS_DEMO_ADMIN_PASSWORD=accounts.admin.password;
  }
 }
 const username=(env.HMS_DEMO_ADMIN_USERNAME||'admin').trim().toLowerCase();
 let admin,ready=false;
 if(!ok)return null;
 if(!env.HMS_DEMO_ADMIN_PASSWORD){
  report('Administrator credentials',false,'set HMS_DEMO_ADMIN_PASSWORD for a configured synthetic administrator');
  return null;
 }
 if(safe)try{
  admin=await login(key,username,env.HMS_DEMO_ADMIN_PASSWORD);
  const {data}=await admin.db.schema('security').from('profiles').select('roles,status,username').eq('id',admin.id).single();
  ready=data?.status==='active'&&data.username===username&&data.roles?.includes('admin');
 }catch{}
 report('Administrator sign-in and active profile',!!ready,'bootstrap or complete setup, then set HMS_DEMO_ADMIN_USERNAME and HMS_DEMO_ADMIN_PASSWORD');
 if(!ok){if(admin)await logout(admin.db);return null;}
 return {admin,service,key,staffPassword:env.HMS_DEMO_STAFF_PASSWORD};
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 try{
  const result=await check();
  if(result)await logout(result.admin.db);else process.exitCode=1;
 }catch{console.error('FAIL  Check configuration and connectivity.');process.exitCode=1;}
}
