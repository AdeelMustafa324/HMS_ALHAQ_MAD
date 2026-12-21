import {readFileSync} from 'node:fs';
import {sessions} from './staging.mjs';
const catalog=JSON.parse(readFileSync('build/workspaces.json','utf8'));
const errors=[];
await sessions(Object.keys(catalog),async dbs=>{
 for(const [role,pages] of Object.entries(catalog)){
  const db=dbs[role];
  const queries=new Map();
  for(const page of pages){
   queries.set(page.schema+'.'+page.table,page.order);
   for(const source of page.sources)if(!queries.has(source))queries.set(source,['id']);
  }
  queries.set('common.notification_summary',['id']);
  const items=[...queries.entries()];
  for(let i=0;i<items.length;i+=4){
   await Promise.all(items.slice(i,i+4).map(async ([path,sort])=>{
    const [schema,table]=path.split('.');
    let q=db.schema(schema).from(table).select('*');
    for(const col of sort)q=q.order(col);
    const {error}=await q.limit(1);
    if(error)errors.push([role,path,error.code,error.message]);
    const search=await db.schema('security').rpc('search_records',{p_schema:schema,p_table:table,p_search:'DEMO',p_filters:{},p_offset:0});
    if(search.error)errors.push([role,path+' search',search.error.code,search.error.message]);
   }));
  }
  console.log(role,pages.length,'pages',queries.size,'distinct endpoints with search',errors.filter(e=>e[0]===role).length,'errors');
 }
});
if(errors.length){console.table(errors);process.exitCode=1;}
