import assert from 'node:assert/strict';
export async function testOnboarding(db,ids,as){
 await db.exec('reset role');
 const id=crypto.randomUUID(),session=crypto.randomUUID();
 const meta={hms_managed:true,must_change_password:true,one_time_password_expires_at:new Date(Date.now()+259200000).toISOString()};
 const event={action:'create',actor:ids.admin,username:'fixture',profile:{username:'fixture',full_name:'Fixture',roles:['doctor']},doctor:{registration_number:'TEST-1',specialization:'Test'}};
 const create=()=>db.query("insert into auth.users(id,email,raw_app_meta_data)values($1,'fixture@hms.local',$2)",[id,{...meta,hms_event:event}]);
 await assert.rejects(create,/duplicate/i);
 assert.equal((await db.query('select id from auth.users where id=$1',[id])).rows.length,0);
 event.doctor.registration_number='TEST-NEW';
 await create();
 await db.query('insert into auth.sessions values($1,$2)',[session,id]);
 const tables=(await db.query("select schemaname,tablename from pg_tables where schemaname in ('security','hospital','patient','clinical','laboratory','finance','common')")).rows;
 assert.equal(tables.length,39);
 for(const state of [meta,{must_change_password:false,one_time_password_expires_at:'2000-01-01T00:00:00Z'}]){
  await db.query('update auth.users set raw_app_meta_data=$1 where id=$2',[state,ids.admin]);
  await as('admin');
  await db.exec('set role authenticated');
  assert.equal((await db.query('select security.is_active() or security.is_ready() as allowed')).rows[0].allowed,false);
  for(const t of tables){
   const name=t.schemaname+'.'+t.tablename;
   try{assert.equal((await db.query('select 1 from '+name+' limit 1')).rows.length,0,name);}
   catch(e){if(e.code!=='42501')throw e;}
  }
  await db.exec('reset role');
 }
 await db.query("update auth.users set raw_app_meta_data='{}' where id=$1",[ids.admin]);
 const complete=name=>db.query("update auth.users set email=$1,encrypted_password='changed',raw_app_meta_data=$2 where id=$3",[name+'@hms.local',{hms_managed:true,must_change_password:false,hms_event:{action:'complete',username:name,previous:'fixture',actor:id,issued_until:meta.one_time_password_expires_at}},id]);
 await assert.rejects(complete('doctor'),/duplicate/i);
 const old=(await db.query('select * from auth.users where id=$1',[id])).rows[0];
 assert.ok(old.email==='fixture@hms.local' && old.encrypted_password===null && old.raw_app_meta_data.must_change_password);
 await assert.rejects(db.query("update auth.users set email='unapproved@hms.local' where id=$1",[id]),/administrator rename/);
 await complete('fixture2');
 const row=(await db.query('select u.raw_app_meta_data m,p.username from auth.users u join security.profiles p using(id) where id=$1',[id])).rows[0];
 assert.equal(row.username,'fixture2');
 assert.deepEqual(row.m,{hms_managed:true,must_change_password:false});
 assert.equal((await db.query('select count(*)::int n from auth.sessions where user_id=$1',[id])).rows[0].n,0);
 await db.query('insert into auth.sessions values($1,$2)',[session,id]);
 await db.query('update auth.users set raw_app_meta_data=$1 where id=$2',[{...meta,hms_event:{actor:ids.admin,action:'reset',previous:'fixture2',username:'fixture2'}},id]);
 assert.equal((await db.query('select count(*)::int n from auth.sessions where user_id=$1',[id])).rows[0].n,0);
 assert.equal((await db.query("select count(*)::int n from security.audit_logs where record_key=$1 and action in ('one_time_password_reset','staff_created','one_time_password_issued','first_login_completed')",[id])).rows[0].n,4);
 await db.query('insert into auth.sessions values($1,$2)',[session,id]);
 await db.query("update security.profiles set status='inactive' where id=$1",[id]);
 await db.query("update security.profiles set status='active' where id=$1",[id]);
 assert.equal((await db.query('select count(*)::int n from auth.sessions where user_id=$1',[id])).rows[0].n,0);
 await db.query('insert into auth.sessions values($1,$2)',[session,id]);
 await db.query("update auth.users set encrypted_password='rotated' where id=$1",[id]);
 assert.equal((await db.query('select count(*)::int n from auth.sessions where user_id=$1',[id])).rows[0].n,0);
 await assert.rejects(db.query("update security.profiles set status='inactive' where id=$1",[ids.admin]),/one active administrator/);
 console.log('PASS inactive session cannot revive, password change invalidates sessions and final admin protected');
 console.log('PASS atomic Auth/profile rollback, session revocation, audit and all 39 table gates');
}
