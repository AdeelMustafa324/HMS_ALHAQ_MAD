import {PGlite} from '@electric-sql/pglite';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

async function snapshot(db) {
 await db.exec('reset role');
 const tables=await db.query(`select format('%I.%I',schemaname,tablename) as name from pg_tables
  where schemaname in ('security','hospital','patient','clinical','laboratory','finance','common','auth','storage') order by 1`);
 const counts={};
 for(const {name} of tables.rows)counts[name]=(await db.query('select count(*) as n from '+name)).rows[0].n;
 const policies=await db.query(`select schemaname,tablename,policyname,permissive,cmd,roles,qual,with_check from pg_policies order by 1,2,3`);
 return {counts,policies:policies.rows};
}

export async function verifyRestore(db,ids) {
 const before=await snapshot(db);
 assert(before.counts['patient.patients']>0);
 const archive=await db.dumpDataDir();
 const copy=await PGlite.create({loadDataDir:archive});
 try {
   const after=await snapshot(copy);
   assert.deepEqual(after,before);
   const checks=await copy.exec(await readFile('docs/POST_MIGRATION_CHECK.sql','utf8'));
   const results=checks.flatMap(r=>r.rows);
   assert.equal(results.length,19);
   assert.deepEqual(results.filter(r=>!r.passed),[]);
   await copy.exec('set role authenticated');
   const rows=async role=>{
     await copy.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[role]]);
     return (await copy.query('select count(*) as n from clinical.clinical_notes')).rows[0].n;
   };
   assert.equal(Number(await rows('admin')),0);
   assert(Number(await rows('doctor'))>0);
   console.log('PASS isolated local database restore',Object.keys(before.counts).length,'table counts,',before.policies.length,'policies,',results.length,'catalog checks, admin denial and doctor read');
 }finally{await copy.close();}
}
