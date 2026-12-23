import {pathToFileURL} from 'node:url';
import {check,login,logout} from './demo_check.mjs';

const roles={receptionist:'receptionist',doctor:'doctor',nurse:'nurse',headnurse:'head_nurse',lab:'lab',billing:'billing'};
const prefix='DEMO-HMS-v1-';
export async function seed({admin,service,key,staffPassword}){
 const users={admin},skipped=[],credentials=[];
 async function step(label,fn){
  try{
   const value=await fn();
   if(!value)throw Error();
   console.log('PASS  DEMO '+label);
   return value;
  }catch(error){
   const code=/^(?:[0-9A-Z]{5}|PGRST[0-9]{3})$/.test(error?.code||'')?error.code:'check dependencies, permissions or constraints';
   skipped.push(label+' ('+code+')');
   return null;
  }
 }
 async function command(label,who,schema,action,payload,requires=[]){
  return step(label,async()=>{
   if(!users[who]||Object.values(payload).some(x=>x==null)||requires.some(x=>!x))throw Error();
   const {data,error}=await users[who].db.schema(schema).rpc('hms_command',{
    p_action:action,p_payload:{...payload,request_id:prefix+label}
   });
   if(error)throw error;
   return data?.id;
  });
 }
 const hospital=(label,action,payload)=>command(label,'admin','hospital',action,payload);
 try{
  if(!staffPassword||staffPassword.length<8){
   console.error('FAIL  Set HMS_DEMO_STAFF_PASSWORD in the ignored .env before seeding.');
   return false;
  }
  const dept=await hospital('medicine','save_department',{name:'DEMO Medicine',code:'DEMO-MED',status:'active'});
  const labDept=await hospital('laboratory','save_department',{name:'DEMO Laboratory',code:'DEMO-LAB',status:'active'});
  for(const [who,role] of Object.entries(roles)){
   const username='demo_'+who,department_id=who==='lab'?labDept:dept;
   await step(username,async()=>{
    if(!department_id)throw Error();
    const profile={username,full_name:'DEMO '+who,roles:[role],department_id,designation:'DEMO '+role,employee_code:'DEMO-'+who};
    const doctor=role==='doctor'?{specialization:'DEMO Medicine',registration_number:'DEMO-REG-01'}:null;
    const lookup=()=>service.schema('security').from('profiles').select('id,username,full_name,roles,status,department_id,employee_code').eq('username',username).maybeSingle();
    let {data:row,error}=await lookup();
    if(error)throw error;
    if(!row){
     // Same 109 provisioning event as create-staff, with a test-only ready account.
     const created=await service.auth.admin.createUser({email:username+'@hms.local',password:staffPassword,email_confirm:true,
      app_metadata:{hms_managed:true,must_change_password:false,hms_demo:prefix,
       hms_event:{action:'create',actor:admin.id,username,profile,doctor}}});
     if(created.error)throw created.error;
     const saved=await lookup();
     if(saved.error||saved.data?.id!==created.data.user?.id)throw Error();
     row=saved.data;
    }
    if(!row||row.full_name!==profile.full_name||row.employee_code!==profile.employee_code||
     row.department_id!==department_id||row.status!=='active'||row.roles?.length!==1||row.roles[0]!==role)throw Error();
    const identity=await service.auth.admin.getUserById(row.id);
    if(identity.data.user?.app_metadata?.hms_demo!==prefix||identity.data.user.email!==username+'@hms.local')throw Error();
    const account=await login(key,username,staffPassword);
    if(account.id!==row.id){await logout(account.db);throw Error();}
    users[who]=account;
    credentials.push({role,username});
    return row.id;
   });
  }
  const consult=await hospital('consultation','save_service',{department_id:dept,name:'DEMO Consultation',code:'DEMO-CONS',type:'consultation',price:'1500',status:'active'});
  const lab=await hospital('lab-service','save_service',{department_id:labDept,name:'DEMO Lab Test',code:'DEMO-TEST',type:'lab',price:'500',status:'active'});
  const ward=await hospital('ward','save_ward',{department_id:dept,name:'DEMO Ward',head_nurse_id:users.headnurse?.id,status:'active'});
  let bed;
  for(const i of [1,2]){
   const room=await hospital('room-'+i,'save_room',{ward_id:ward,room_number:'DEMO-'+i,category:'general',daily_rate:'2000',status:'active'});
   const item=await hospital('bed-'+i,'save_bed',{room_id:room,bed_number:'DEMO-'+i,operational_status:'available'});
   if(i===1)bed=item;
  }
  const membership=await command('membership','headnurse','hospital','set_nurse_ward',{ward_id:ward,nurse_id:users.nurse?.id,status:'active'});
  const reception=(label,action,payload,requires)=>command(label,'receptionist','patient',action,payload,requires);
  const patients=[];
  for(const name of ['Aster','Birch','Cedar']){
   patients.push(await reception(name,'register_patient',{full_name:'DEMO '+name,allergy_status:'unknown'}));
  }
  const doctor_id=users.doctor?.id;
  // Anchor the appointment to the persisted registration date for identical retries.
  const day=await step('appointment date',async()=>{
   if(!patients[0])throw Error();
   const {data}=await users.receptionist.db.schema('patient').from('patients').select('created_at').eq('id',patients[0]).single();
   return new Date(Date.parse(data.created_at)+29*3600000).toISOString().slice(0,10);
  });
  await reception('appointment','book_appointment',{patient_id:patients[0],doctor_id,service_id:consult,
   scheduled_at:day+'T10:00:00+05:00',end_at:day+'T10:30:00+05:00',reason:'DEMO appointment'},[day]);
  const visit=i=>reception('visit-'+i,'create_encounter',{patient_id:patients[i],department_id:dept,doctor_id,type:'opd',priority:'routine'});
  const original=await visit(2);
  const called=await command('call','doctor','patient','call',{id:original});
  const started=await command('start','doctor','patient','start_consultation',{id:original},[called]);
  const assessment=await command('assessment','doctor','clinical','save_note',{encounter_id:original,note_type:'consultation',content:'DEMO admission assessment'},[started]);
  const documented=await command('assessment-signed','doctor','clinical','sign_note',{id:assessment});
  const inpatient=await command('admission','doctor','patient','approve_admission',{id:original,reason:'DEMO admission',expected_ward_type:'general',admission_urgency:'routine'},[documented]);
  await visit(0);
  await visit(1);
  const allocation=await reception('allocate','allocate_bed',{encounter_id:inpatient,bed_id:bed});
  const occupied=await reception('occupy','occupy_bed',{id:allocation});
  await command('assignment','headnurse','patient','assign_nurse',{id:inpatient,nurse_id:users.nurse?.id,reason:'DEMO assignment'},[membership,occupied]);
  const order=await command('order','doctor','clinical','create_order',{encounter_id:inpatient,order_type:'lab',priority:'routine'});
  const line=await command('order-item','doctor','clinical','add_order_item',{order_id:order,service_id:lab,quantity:1,instructions:'DEMO only'});
  await command('sign','doctor','clinical','sign_order',{id:order},[line]);
  const invoice=await command('invoice','billing','finance','create_invoice',{encounter_id:original},[inpatient,consult]);
  await command('charge','billing','finance','add_consultation_charge',{id:invoice,service_id:consult});
  console.log('DEMO ONLY - shared password from HMS_DEMO_STAFF_PASSWORD');
  console.table(credentials);
  for(const label of skipped)console.log('SKIPPED  DEMO '+label);
  console.log('DEMO skipped items: '+skipped.length);
  return skipped.length===0;
 }finally{await Promise.allSettled(Object.values(users).map(u=>logout(u.db)));}
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 try{
  const context=await check();
  if(!context){console.error('FAIL  Seed blocked by checks.');process.exitCode=1;}
  else if(!await seed(context))process.exitCode=2;
 }catch{console.error('FAIL  Demo interrupted. Check connectivity and rerun.');process.exitCode=1;}
}
