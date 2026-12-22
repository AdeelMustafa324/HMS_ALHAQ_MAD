import {readdir,readFile} from 'node:fs/promises';

// Practice first shipped at 116. Upgrade persisted copies without reseeding.
export async function upgradePractice(db){
 const {rows:[state]}=await db.query(`select
   to_regprocedure('clinical.check_handover_recipient()') is not null as has_116,
   to_regprocedure('patient.check_booking_time()') is not null as has_117`);
 if(state.has_117)return;
 if(!state.has_116)throw Error('Practice requires the workspace validation migration (116).');
 await db.exec(await readFile('supabase/migrations/117_workflow_consistency.sql','utf8'));
}

// Only for a new, isolated PGlite instance.
export async function installLocalSchema(db){
 await db.exec(`create role anon;create role authenticated;create role service_role bypassrls;create schema auth;
 create table auth.sessions(id uuid primary key,user_id uuid);create table auth.users(id uuid primary key,email text,encrypted_password text,raw_app_meta_data jsonb default '{}');
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
 grant usage on schema auth to authenticated;
 create schema storage;
 create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
 create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text references storage.buckets(id),name text);
 alter table storage.objects enable row level security;
 grant usage on schema storage to authenticated;
 grant select,insert,update,delete on storage.objects to authenticated;`);
 for(const name of (await readdir('supabase/migrations')).filter(n=>n.endsWith('.sql')).sort()){
  try{await db.exec(await readFile(`supabase/migrations/${name}`,'utf8'));console.log('PASS migration',name);}catch(e){throw Error(`${name}: ${e.message}\n${e.where??''}`);}
 }
}
