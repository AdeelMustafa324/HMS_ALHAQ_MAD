// Phase 1 only. Run after seeding. No writes to application tables.
import {check,login,logout} from './demo_check.mjs';

const workspaces=[
 ['receptionist','patient','encounter_board'],
 ['doctor','patient','encounter_board'],
 ['nurse','patient','encounter_board'],
 ['head_nurse','hospital','wards'],
 ['lab','clinical','clinical_order_items'],
 ['billing','finance','invoices']
];

async function smoke(){
 const ctx=await check();
 if(!ctx)return false;
 await logout(ctx.admin.db);
 const local=(!ctx.staffPassword && process.platform==='win32'&&process.env.LOCALAPPDATA)
   ?await import('./staging_vault.mjs'):null;
 if(!ctx.staffPassword&&!local?.accounts.admin){
  console.error('FAIL  Missing HMS_DEMO_STAFF_PASSWORD');
  return false;
 }
 let passed=true;
 for(const [role,schema,table] of workspaces){
  const name=local?local.fixtureUsername(role):'demo_'+role.replace('_','');
  let account,stage='sign-in';
  try{
   account=await login(ctx.key,name,local?local.accounts[role].password:ctx.staffPassword);
   stage='active profile and role';
   const {data,error}=await account.db.schema('security').from('profiles')
    .select('id,username,full_name,roles,status,department_id,designation').eq('id',account.id).single();
   if(error)throw error;
   if(data.username!==name||data.status!=='active'||data.roles?.length!==1||
      data.roles[0]!==role||data.full_name!==(local?.accounts[role].full_name??'DEMO '+(local?role.replaceAll('_',' '):name.slice(5))))throw Error();
   stage='workspace access';
   const probe=await account.db.schema(schema).from(table).select('id',{head:true}).limit(0);
   if(probe.error||probe.status!==200)throw Error();
   console.log('PASS  '+name+' active profile, matching role and workspace endpoint');
  }catch{
   console.error('FAIL  '+name+' '+stage);
   passed=false;
  }finally{if(account)await logout(account.db);}
 }
 return passed;
}
try{if(!await smoke())process.exitCode=1;}
catch{console.error('FAIL  Smoke test could not start. Check local configuration.');process.exitCode=1;}
