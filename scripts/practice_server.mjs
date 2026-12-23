// Loopback only. This is a fictional role simulator, never a production auth server.
import {createServer} from 'node:http';
import {randomUUID} from 'node:crypto';
import {mkdir,mkdtemp,realpath,rename,stat} from 'node:fs/promises';
import {resolve,join} from 'node:path';
import {PGlite} from '@electric-sql/pglite';
import {installLocalSchema,upgradePractice} from './local_database.mjs';
import {seedPractice,logins} from './practice_data.mjs';
import {sendWebAsset} from './web_assets.mjs';

// Browser acceptance uses a separate loopback origin and a disposable in-memory database.
const ephemeral=process.argv.includes('--ephemeral');
const root=await realpath(ephemeral?'build/care-web':'build/practice-web');
const home=resolve('.hms-practice');
const folder=join(home,'database');
const host='127.0.0.1', port=ephemeral?5244:5238, origin='http://'+host+':'+port;
const schemas=new Set(['security','hospital','patient','clinical','laboratory','finance','common']);
const sessions=new Map(), downloads=new Map();
let db;
async function openPractice(){
  if(ephemeral){
    const fresh=await PGlite.create();
    await installLocalSchema(fresh);
    await seedPractice(fresh);
    return fresh;
  }
  await mkdir(home,{recursive:true});
  const existing=await stat(folder).catch(e=>{if(e.code!=='ENOENT') throw e;});
  if(!existing){
    // Publish only a complete seed. A failed launch never overwrites another run.
    const temp=await mkdtemp(join(home,'initial-'));
    const fresh=await PGlite.create(temp);
    try{
      await installLocalSchema(fresh);
      await seedPractice(fresh);
    }finally{await fresh.close()}
    await rename(temp,folder);
  }
  const local=await PGlite.create(folder);
  try{
    if(existing)await upgradePractice(local);
    return local;
  }catch(e){
    await local.close();
    throw e;
  }
}
function requireValid(condition,code=400,message='Invalid local request.'){
  if(!condition) throw Object.assign(new Error(message),{status:code});
}
function column(key){
  requireValid(/^[a-z][a-z0-9_]*$/.test(key));
  return '"'+key+'"';
}
async function readTable(tx,schema,table,url,req){
  const params=url.searchParams, args=[], filters=[];
  for(const [key,value] of params){
    if(['order','limit','offset','select'].includes(key))continue;
    requireValid(value.startsWith('eq.'));
    args.push(value.slice(3));
    filters.push(column(key)+'=$'+args.length);
  }
  const order=(params.get('order')||'').split(',').filter(Boolean).map(part=>{
    const [key,dir,nulls]=part.split('.');
    return column(key)+(dir==='desc'?' desc':' asc')+(nulls==='nullsfirst'?' nulls first':' nulls last');
  });
  const fields=params.get('select')||'*';
  const projection=fields==='*'?'*':fields.split(',').map(k=>column(k.trim())).join(',');
  const offset=Number(params.get('offset')||0),limit=Number(params.get('limit')||50);
  requireValid(Number.isSafeInteger(offset)&&offset>=0&&Number.isSafeInteger(limit)&&limit>=0&&limit<=1000);
  const sql='select '+projection+' from '+schema+'.'+column(table)+
    (filters.length?' where '+filters.join(' and '):'')+(order.length?' order by '+order.join(','):'')+
    ' limit '+limit+' offset '+offset;
  // Let PostgreSQL encode date-only fields and timestamps as PostgREST does.
  const result=await tx.query('select to_jsonb(item) as record from ('+sql+') item',args);
  const rows=result.rows.map(r=>r.record);
  if(req.headers.accept?.includes('vnd.pgrst.object')){
    requireValid(rows.length===1,406);
    return rows[0];
  }
  return rows;
}
async function rest(tx,req,url,data){
  const get=req.method==='GET';
  const schema=req.headers[get?'accept-profile':'content-profile'];
  requireValid(schemas.has(schema));
  const resource=url.pathname.slice('/rest/v1/'.length);
  if(get)return readTable(tx,schema,resource,url,req);
  if(resource==='rpc/hms_command'){
    const result=await tx.query('select '+schema+'.hms_command($1,$2::jsonb) as answer',
      [data.p_action,JSON.stringify(data.p_payload)]);
    return result.rows[0].answer;
  }
  if(resource==='rpc/search_records' && schema==='security'){
    const {p_schema,p_table,p_search,p_offset,p_filters}=data;
    requireValid(schemas.has(p_schema));
    column(p_table);
    const result=await tx.query('select security.search_records($1,$2,$3,$4,$5::jsonb) as row',
      [p_schema,p_table,p_search,p_offset,JSON.stringify(p_filters)]);
    return result.rows.map(r=>r.row);
  }
  requireValid(false,404);
}
async function storage(tx,url,req,body){
  const sign=url.pathname.startsWith('/storage/v1/object/sign/');
  const prefix='/storage/v1/object/'+(sign?'sign/':'')+'patient-documents/';
  requireValid(req.method==='POST' && url.pathname.startsWith(prefix));
  const name=decodeURIComponent(url.pathname.slice(prefix.length));
  if(sign){
    const file=(await tx.query("select body,mime from storage.objects where bucket_id='patient-documents' and name=$1",[name])).rows[0];
    requireValid(file,404);
    const token=randomUUID();
    downloads.set(token,file);
    setTimeout(()=>downloads.delete(token),60000).unref();
    return {signedURL:'/object/sign/'+token};
  }
  const form=await new Response(body,{headers:{'Content-Type':req.headers['content-type']}}).formData();
  const file=[...form.values()].find(v=>typeof v!=='string');
  requireValid(file && file.size<=10485760 && ['application/pdf','image/png','image/jpeg'].includes(file.type));
  await tx.query("insert into storage.objects(bucket_id,name,body,mime) values('patient-documents',$1,$2,$3)",
    [name,new Uint8Array(await file.arrayBuffer()),file.type]);
  return {Key:'patient-documents/'+name};
}
async function request(req,res){
  const url=new URL(req.url,origin);
  requireValid(req.headers.host===host+':'+port && url.origin===origin &&
    (!req.headers.origin || req.headers.origin===origin),403);
  if(!/^\/(auth|rest|functions|storage)\/v1\//.test(url.pathname))return sendWebAsset(root,req,res);
  requireValid(db,503,'Practice database is starting.');
  if(req.method==='GET' && url.pathname.startsWith('/storage/v1/object/sign/')){
    const file=downloads.get(url.pathname.split('/').at(-1));
    requireValid(file,404);
    res.writeHead(200,{'Content-Type':file.mime,'Content-Security-Policy':"sandbox"});
    return res.end(file.body);
  }
  requireValid(['GET','POST'].includes(req.method),405);
  let bytes=0;
  const chunks=[];
  for await(const chunk of req){
    bytes+=chunk.length;
    requireValid(bytes<11*1024*1024,413);
    chunks.push(chunk);
  }
  const raw=Buffer.concat(chunks);
  const data=bytes && !url.pathname.startsWith('/storage/')?JSON.parse(raw.toString()):{};
  const send=v=>{res.setHeader('Content-Type','application/json');res.end(JSON.stringify(v))};
  const token=req.headers.authorization?.replace(/^Bearer /,'');
  if(url.pathname==='/auth/v1/token' && req.method==='POST'){
    const alias=data.email?.split('@')[0];
    requireValid(logins.includes(alias)&&data.email===alias+'@hms.local'&&data.password==='local-practice',401);
    const account=(await db.query("select id from security.profiles where username=$1 and status='active'",[alias])).rows[0];
    requireValid(account,401);
    const user={id:account.id,email:data.email,aud:'authenticated',created_at:new Date().toISOString(),app_metadata:{},user_metadata:{}};
    const key=randomUUID();
    sessions.set(key,user);
    setTimeout(()=>sessions.delete(key),86400000).unref();
    return send({access_token:key,refresh_token:randomUUID(),expires_in:86400,token_type:'bearer',user});
  }
  if(url.pathname==='/auth/v1/logout'){sessions.delete(token);return send({})}
  const user=sessions.get(token);
  requireValid(user,401,'Select a practice role again.');
  if(url.pathname==='/auth/v1/user')return send(user);
  requireValid(!url.pathname.startsWith('/functions/'),400,'Staff account management is unavailable in local practice.');
  // Keep the simulated identity inside one transaction, even on concurrent reads.
  const result=await db.transaction(async tx=>{
    await tx.exec('set local role authenticated');
    await tx.query("select set_config('request.jwt.claim.sub',$1,true)",[user.id]);
    if(url.pathname.startsWith('/storage/'))return storage(tx,url,req,raw);
    requireValid(url.pathname.startsWith('/rest/'),404);
    return rest(tx,req,url,data);
  });
  send(result);
}
const server=createServer((req,res)=>{
  res.setHeader('Cache-Control','no-store');
  res.setHeader('X-Content-Type-Options','nosniff');
  request(req,res).catch(e=>{
    if(!e.status)console.error(req.method,req.url.split('?')[0],e.code,e.message);
    res.writeHead(e.status||400,{'Content-Type':'application/json'});
    res.end(JSON.stringify({message:e.message,error:e.message,code:e.code||'P0001'}));
  });
});
server.listen(port,host,async()=>{
  try{
    db=await openPractice();
    console.log('HMS local practice ready at '+origin+'/');
  }catch(e){console.error(e.message,e.cause?.message);server.close();process.exitCode=1}
});
if(ephemeral)process.stdin.on('data',async data=>{
  if(data.toString().trim()==='stop'){
    server.close(async()=>{await db?.close();process.stdin.pause();});
    server.closeAllConnections();
  }
});
for(const signal of ['SIGINT','SIGTERM']){
  process.once(signal,()=>server.close(async()=>{await db?.close()}));
}
