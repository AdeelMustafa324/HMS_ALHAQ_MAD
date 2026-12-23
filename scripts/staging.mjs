// Explicitly scoped to synthetic accounts in the HMS staging project.
import {readFileSync} from 'node:fs';
import {parseEnv} from 'node:util';
import {randomBytes} from 'node:crypto';
import {client,project,logout} from './demo_check.mjs';
export {project,logout};
const file = name=>parseEnv(readFileSync(new URL('../'+name,import.meta.url),'utf8'));
const pub=file('.env.flutter');
if(pub.SUPABASE_URL!==project||pub.HMS_SCHEMA_VERSION!=='staff_v2'||!pub.SUPABASE_PUBLISHABLE_KEY.startsWith('sb_publishable_')) throw Error('Check public project settings.');
export const key=pub.SUPABASE_PUBLISHABLE_KEY;
export function service(){
 const env=file('.env');
 if(env.SUPABASE_URL!==project||env.SUPABASE_PUBLISHABLE_KEY!==key||!env.SUPABASE_SECRET_KEY?.startsWith('sb_secret_'))throw Error('Server target mismatch.');
 return client(env.SUPABASE_SECRET_KEY);
}
import {accounts} from './staging_vault.mjs';
export {accounts,persist,fixtureUsername} from './staging_vault.mjs';
export const generate=()=>randomBytes(21).toString('base64url')+'!a5';
export async function signIn(account){
 const db=client(key);
 const {data,error}=await db.auth.signInWithPassword({email:account.username+'@hms.local',password:account.password});
 if(error||!data.user)throw Error('Sign-in failed for '+account.username+' '+(error?.code??error?.status));
 return db;
}
export async function staff(db,name,body){
 const {data,error}=await db.functions.invoke(name,{body});
 if(error){
   const detail=await error.context?.json?.().catch(()=>null);
   throw Error(name+' '+(error.context?.status??error.name)+' '+(detail?.error??'request failed'));
 }
 return data;
}
export async function command(db,schema,action,payload,request_id=crypto.randomUUID()){
 const {data,error}=await db.schema(schema).rpc('hms_command',{p_action:action,p_payload:{...payload,request_id}});
 if(error) throw Error(action+' '+error.code+' '+error.message);
 if(!data?.id)throw Error(action+' did not return its record identifier');
 return data.id;
}
export async function read(db,schema,table,fields='*',filters={}){
 const {data,error}=await db.schema(schema).from(table).select(fields).match(filters);
 if(error)throw Error(schema+'.'+table+' '+error.code+' '+error.message);
 return data;
}
export async function sessions(roles,fn){
 const dbs={};
 try{
  for(const role of roles)dbs[role]=await signIn(accounts[role]);
  return await fn(dbs);
 }finally{await Promise.allSettled(Object.values(dbs).map(logout))}
}
