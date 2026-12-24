import {readdir,readFile} from 'node:fs/promises';

// Practice first shipped at 116. Upgrade persisted copies without reseeding.
export async function upgradePractice(db){
 const {rows:[state]}=await db.query(`select
   to_regprocedure('clinical.check_handover_recipient()') is not null as has_116,
   to_regprocedure('patient.check_booking_time()') is not null as has_117`);
 if(!state.has_116)throw Error('Practice requires the workspace validation migration (116).');
 if(!state.has_117)await db.exec(await readFile('supabase/migrations/117_workflow_consistency.sql','utf8'));
 const {rows:[care]}=await db.query(`select to_regprocedure('patient.queue_guard(text,jsonb)') is not null as has_118,
   to_regclass('clinical.consult_board') is not null as has_119`);
 if(!care.has_118)await db.exec(await readFile('supabase/migrations/118_care_transitions.sql','utf8'));
 if(!care.has_119)await db.exec(await readFile('supabase/migrations/119_care_worklists.sql','utf8'));
 const {rows:[ward]}=await db.query("select to_regprocedure('patient.check_ward_assignment(jsonb)') is not null as has_120");
 if(!ward.has_120)await db.exec(await readFile('supabase/migrations/120_ward_assignment.sql','utf8'));
 const {rows:[lab]}=await db.query("select to_regclass('laboratory.review_snapshot') is not null as has_121");
 if(!lab.has_121)await db.exec(await readFile('supabase/migrations/121_result_verification.sql','utf8'));
 const {rows:[work]}=await db.query("select to_regclass('common.result_worklist') is not null as has_122");
 if(!work.has_122)await db.exec(await readFile('supabase/migrations/122_result_followup.sql','utf8'));
 const {rows:[notices]}=await db.query("select to_regprocedure('common.notice_targets()') is not null as has_123");
 if(!notices.has_123)await db.exec(await readFile('supabase/migrations/123_notification_work.sql','utf8'));
 const {rows:[identity]}=await db.query("select to_regclass('clinical.note_board') is not null as has_124");
 if(!identity.has_124)await db.exec(await readFile('supabase/migrations/124_patient_identity.sql','utf8'));
 const {rows:[procedures]}=await db.query("select to_regclass('clinical.procedure_board') is not null as has_125");
 if(!procedures.has_125)await db.exec(await readFile('supabase/migrations/125_doctor_procedures.sql','utf8'));
 const {rows:[billing]}=await db.query("select to_regclass('finance.invoice_review') is not null as has_126");
 if(!billing.has_126)await db.exec(await readFile('supabase/migrations/126_billing_workflows.sql','utf8'));
 const {rows:[rooms]}=await db.query("select atttypid='integer'::regtype as has_127 from pg_attribute where attrelid='hospital.rooms'::regclass and attname='room_number'");
 if(!rooms.has_127)await db.exec(await readFile('supabase/migrations/127_room_numbers_and_quantities.sql','utf8'));
}

// Local fixtures explicitly read the complete invoice before testing issuance.
export async function reviewedInvoice(db,id){
 const {rows:[bill]}=await db.query('select * from finance.invoice_review where id=$1',[id]);
 if(!bill?.lines.length || bill.status!=='draft')throw Error('A draft with charges is required for review');
 return {id,draft_revision:Number(bill.draft_revision),reviewed_total:bill.total};
}

// Used only by local fictional fixtures. Read the actual review snapshot in
// the verifier's session, including all components, before calling verify_result.
export async function reviewedResult(db,id){
 const {rows:[report]}=await db.query('select * from laboratory.review_snapshot where id=$1',[id]);
 if(!report?.complete || report.status!=='draft' || !report.components.length)throw Error('Incomplete lab fixture');
 return {id,review_revision:Number(report.review_revision)};
}

// Only for a new, isolated PGlite instance.
export async function installLocalSchema(db,{before118,through=Infinity}={}){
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
  if(Number.parseInt(name,10)>through)break;
  if(name.startsWith("118_") && before118)await before118(db);
  try{await db.exec(await readFile(`supabase/migrations/${name}`,'utf8'));console.log('PASS migration',name);}catch(e){throw Error(`${name}: ${e.message}\n${e.where??''}`);}
 }
}
