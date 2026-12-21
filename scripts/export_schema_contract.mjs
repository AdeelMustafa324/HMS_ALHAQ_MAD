import {writeFile} from 'node:fs/promises';
export async function exportSchemaContract(db){
 const schemas=['security','hospital','patient','clinical','laboratory','finance','common'];
 const rows=(await db.query("select n.nspname as schema,t.relname as table,a.attname as column,format_type(a.atttypid,a.atttypmod) as type,a.attnotnull as required,a.attnum,pg_get_expr(d.adbin,d.adrelid) as default_value,t.oid from pg_class t join pg_namespace n on n.oid=t.relnamespace join pg_attribute a on a.attrelid=t.oid left join pg_attrdef d on d.adrelid=t.oid and d.adnum=a.attnum where n.nspname=any($1) and t.relkind='r' and a.attnum>0 and not a.attisdropped order by n.nspname,t.relname,a.attnum",[schemas])).rows;
 const constraints=(await db.query("select c.conrelid as oid,c.conname,c.contype,c.conkey,c.confkey,c.confrelid::regclass::text as target,pg_get_constraintdef(c.oid) as definition from pg_constraint c join pg_namespace n on n.oid=c.connamespace where n.nspname=any($1) order by c.conrelid::regclass::text,c.conname",[schemas])).rows;
 const contract={};for(const row of rows){
  const key=row.schema+'.'+row.table,parts=[];const cs=constraints.filter(c=>c.oid===row.oid&&(c.conkey??[]).includes(row.attnum));
  if(cs.some(c=>c.contype==='p'))parts.push('PK'+(cs.find(c=>c.contype==='p').conkey.length>1?' (composite)':''));
  if(cs.some(c=>c.contype==='u'))parts.push('UQ');
  for(const fk of cs.filter(c=>c.contype==='f')){const i=fk.conkey.indexOf(row.attnum);const col=(await db.query('select attname from pg_attribute where attrelid=$1::regclass and attnum=$2',[fk.target,fk.confkey[i]])).rows[0].attname;parts.push('FK → '+fk.target+'.'+col+'; ON DELETE RESTRICT');}
  parts.push(row.required?'NOT NULL':'NULL');if(row.default_value)parts.push('DEFAULT '+row.default_value);
  (contract[key]??=[]).push([row.column,row.type,parts.join('; ')]);
 }
 await writeFile('docs/schema_contract.json',JSON.stringify(contract,null,2)+'\n');
 await writeFile('docs/SCHEMA_CONSTRAINTS.json',JSON.stringify(constraints.map(c=>({table:rows.find(r=>r.oid===c.oid)?.schema+'.'+rows.find(r=>r.oid===c.oid)?.table,name:c.conname,type:c.contype,definition:c.definition})),null,2)+'\n');
 console.log('PASS exported schema contract:',Object.keys(contract).length,'tables;',constraints.filter(c=>c.contype==='f').length,'foreign keys');
}
