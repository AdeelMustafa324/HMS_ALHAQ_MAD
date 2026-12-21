// Explicit, restartable staging check. No signed link or credential is logged.
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync} from 'node:fs';
import {sessions,command,read,accounts} from './staging.mjs';
if(!process.argv.includes('--synthetic'))throw Error('Explicit --synthetic flag required.');
const checkpoint='build/webqa-journey-1.json';
const state=JSON.parse(readFileSync(checkpoint));
const {ipd,labItem,result}=state;
assert(ipd&&labItem&&result);
const roles=['lab','doctor','billing','nurse','receptionist','admin'];
for(const role of roles)assert.equal(accounts[role]?.username,'hms.'+role);
const bucket=db=>db.storage.from('patient-documents');
const path=ipd+'/lab/'+labItem+'/webqa-release-v1.pdf';
const file=readFileSync('build/webqa-report.pdf');
assert(file.subarray(0,5).toString()==='%PDF-');
await sessions(roles,async db=>{
 const [report]=await read(db.lab,'laboratory','released_reports','full_name,encounter_id,order_item_id',{id:result});
 assert(report.full_name.startsWith('DEMO')&&report.encounter_id===ipd&&report.order_item_id===labItem);
 if(!state.document){
  const {error}=await bucket(db.lab).upload(path,file,{contentType:'application/pdf',upsert:false});
  if(error&&String(error.statusCode)!=='409')throw Error('Private upload failed '+error.statusCode+' '+error.message);
  const payload={encounter_id:ipd,lab_result_id:result,order_item_id:labItem,file_path:path,document_type:'lab_report'};
  const attach=()=>command(db.lab,'common','attach_document',payload,'webqa-release-v1');
  state.document=await attach();
  assert.equal(await attach(),state.document);
  writeFileSync(checkpoint,JSON.stringify(state,null,2));
 }
 let temporaryLink;
 for(const role of roles){
  const docs=await read(db[role],'common','document_board','id,lab_result_id',{id:state.document});
  const {data,error}=await bucket(db[role]).createSignedUrl(path,5);
  if(['doctor','lab'].includes(role)){
   assert.equal(docs[0]?.lab_result_id,result,role);
   assert(!error&&data?.signedUrl,role);
   temporaryLink??=data.signedUrl;
   const response=await fetch(data.signedUrl,{redirect:'error'});
   assert(response.ok);
   assert((await response.text()).startsWith('%PDF-'));
   console.log('PASS',role,'authorized metadata and signed document read');
  }else{
   assert.equal(docs.length,0,role);
   assert(error&&!data?.signedUrl,role);
   console.log('PASS',role,'metadata and document denied');
  }
 }
 // A new request must be denied after the temporary authorization expires.
 await new Promise(resolve=>setTimeout(resolve,8500));
 let expired=await fetch(temporaryLink,{redirect:'error',cache:'no-store'});
 if(expired.ok){
   await expired.body?.cancel();
   await new Promise(resolve=>setTimeout(resolve,65000));
   expired=await fetch(temporaryLink,{redirect:'error',cache:'no-store'});
 }
 assert([400,401,403,404].includes(expired.status),'expired URL was not denied');
 console.log('PASS expired URL denied after the storage grace interval',expired.status);
});
