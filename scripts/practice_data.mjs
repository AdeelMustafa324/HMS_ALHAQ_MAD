import {reviewedInvoice} from './local_database.mjs';
// Fictional people and encounters for local software practice only.
// All mobile numbers are generated test strings. Never use them to contact anyone.
import {randomUUID} from 'node:crypto';
import {chromium} from 'playwright-core';
import {reviewedResult} from './local_database.mjs';

const staff = [
  ['admin','Faris Siddiqui','Administration','Operations Manager'],
  ['receptionist','Sana Javed','Reception','Front Desk Officer'],
  ['doctor','Dr Amina Shah','Medicine','Consultant Physician'],
  ['nurse','Hina Masood','Medicine','Staff Nurse'],
  ['head_nurse','Samina Abbas','Medicine','Nurse Manager'],
  ['relief','Nadia Zafar','Medicine','Staff Nurse','nurse'],
  ['lab','Bilal Shakir','Laboratory','Laboratory Technologist'],
  ['verifier','Dr Hira Iqbal','Laboratory','Pathologist','lab'],
  ['billing','Kashif Anwar','Accounts','Billing Officer'],
  ['asad.ali','Dr Asad Ali','Cardiology','Cardiologist','doctor'],
  ['rabia.khan','Dr Rabia Khan','Surgery','General Surgeon','doctor'],
  ['umer.raza','Dr Umer Raza','Orthopaedics','Orthopaedic Surgeon','doctor'],
  ['tariq.aziz','Dr Tariq Aziz','Medicine','Consultant Physician','doctor'],
  ['saba.kamal','Saba Kamal','Cardiology','Nurse Manager','head_nurse'],
  ['mehwish.ali','Mehwish Ali','Surgery','Nurse Manager','head_nurse'],
  ['ayesha.rafiq','Ayesha Rafiq','Orthopaedics','Nurse Manager','head_nurse'],
  ['neha.azam','Neha Azam','Cardiology','Staff Nurse','nurse'],
  ['hassan.khan','Hassan Khan','Surgery','Staff Nurse','nurse'],
  ['sahar.malik','Sahar Malik','Orthopaedics','Staff Nurse','nurse'],
  ['ali.raza','Ali Raza','Medicine','Staff Nurse','nurse'],
  ['zoha.farooq','Zoha Farooq','Reception','Front Desk Officer','receptionist'],
  ['hamza.rauf','Hamza Rauf','Accounts','Cashier','billing'],
];
export const logins = [...staff.slice(0,9).map(row=>row[0]),'hamza.rauf'];
const departments = [
  ['Medicine','General Medicine','MED'],['Cardiology','Cardiology','CARD'],
  ['Surgery','General Surgery','SUR'],['Orthopaedics','Orthopaedics','ORTH'],
  ['Laboratory','Clinical Laboratory','LAB','laboratory'],
  ['Administration','Administration','ADM','support'],
  ['Reception','Patient Reception','RECP','support'],
  ['Accounts','Finance and Billing','FIN','support'],
];
const areas = ['Gulshan-e-Iqbal','North Nazimabad','Clifton','Gulistan-e-Johar',
  'Malir','Saddar','Federal B Area','PECHS','Korangi','Bahadurabad','Gulberg','Shah Faisal Colony'];
const women='Mariam Zara Asma Iman Naila Areeba Farah Anum Maham Laiba Rida Komal Sadia Alina Uzma Khadija Sameera Iqra Salma Safia Nadia Amber Hiba Maryam Maira Fariha Nida Aiman Sana Sehrish Sarah Amna'.split(' ');
const men='Hamid Usman Faisal Danish Haris Asif Ahmed Nasir Zain Saad Talha Farhan Shahid Kamran Adnan Irfan Noman Ali Abdul Taha Ahsan Akram Omar Yasir Imran Junaid Rashid Waqas Rehan Nabeel Sohail Naveed'.split(' ');
const surnames='Khan Akhtar Siddiqui Ahmed Yousuf Shaikh Mirza Raza Ansari Malik Farooqi Hasan Butt Qureshi Hussain Baig Arif Tariq Javed Zubair Iqbal Aziz Ali Ismail'.split(' ');
const exams=[
  ['Haemoglobin','HB','g/dL','13.6'],['Blood glucose','GLU','mg/dL','98'],
  ['Serum creatinine','CREA','mg/dL','0.9'],['Platelet count','PLT','10^9/L','246'],
  ['Serum sodium','NA','mmol/L','139'],['Total cholesterol','CHOL','mg/dL','172'],
];
const reasons=['Follow-up visit','Review of prior results','New patient assessment',
  'Outpatient consultation','Review after discharge','Routine health review'];
const future = new Date(Date.now()+5*3600000);
future.setUTCDate(future.getUTCDate()+1);
future.setUTCHours(4,0,0,0); // 09:00 Karachi
const at = mins=>new Date(future.getTime()+mins*60000).toISOString();

export async function seedPractice(db){
  const dept={}, ids={}, doctors=['doctor','asad.ali','rabia.khan','umer.raza'], fees=[], tests=[], procedures=[];
  await db.transaction(async tx=>{
    for(const [key,name,code,type='clinical'] of departments){
      dept[key]=randomUUID();
      await tx.query("insert into hospital.departments(id,name,code,department_type,status) values($1,$2,$3,$4,'active')",[dept[key],name,code,type]);
    }
    for(const [i,[key,name,department,designation,role=key]] of staff.entries()){
      const id=ids[key]=randomUUID();
      await tx.query('insert into auth.users(id,email) values($1,$2)',[id,key+'@hms.local']);
      await tx.query("insert into security.profiles(id,username,full_name,roles,department_id,designation,employee_code,status) values($1,$2,$3,$4,$5,$6,$7,'active')",
        [id,key,name,[role],dept[department],designation,'AH-'+(1001+i)]);
      if(role==='doctor') await tx.query("insert into security.doctors(id,specialization,qualification,registration_number,availability_status) values($1,$2,$3,$4,'available')",
        [id,department,'MBBS, FCPS','LOCAL-'+(5100+i)]);
    }
  });
  async function run(who,schema,action,payload){
    try{
      return await db.transaction(async tx=>{
        await tx.exec('set local role authenticated');
        await tx.query("select set_config('request.jwt.claim.sub',$1,true)",[ids[who]]);
        const r=await tx.query('select '+schema+'.hms_command($1,$2::jsonb) as result',
          [action,JSON.stringify({...payload,request_id:randomUUID()})]);
        return r.rows[0].result.id;
      });
    }catch(e){throw new Error(who+' / '+action+': '+e.message,{cause:e})}
  }
  const setup=(action,data)=>run('admin','hospital','save_'+action,{status:'active',...data});
  const rec=(action,data)=>run('receptionist','patient',action,data);
  const lab=(action,data)=>run('lab','laboratory',action,data);
  const finance=(action,data)=>run('billing','finance',action,data);
  for(const [i,[key,name,code]] of departments.slice(0,4).entries()){
    for(const [kind,suffix,price] of [['consultation','Consultation',1500+i*300],['consultation','Follow-up',900+i*200],['procedure','Dressing change',600+i*100]]){
      const id=await setup('service',{name:name+' '+suffix,code:code+'-'+suffix.slice(0,3).toUpperCase(),type:kind,department_id:dept[key],price});
      if(suffix==='Consultation')fees.push(id);
      if(kind==='procedure')procedures.push(id);
    }
  }
  for(const [i,[name,code,unit]] of exams.entries()){
    const id=await setup('service',{name,code:'LAB-'+code,type:'lab',department_id:dept.Laboratory,price:400+i*150});
    await lab('save_test_component',{id,code,name,unit});
    await lab('approve_test_config',{id});
    tests.push(id);
  }
  const beds=[], wards=[
    ['East Medical Ward','Medicine','head_nurse',['nurse','relief','ali.raza']],
    ['West Medical Ward','Medicine','head_nurse',['nurse','relief']],
    ['Cardiac Care','Cardiology','saba.kamal',['neha.azam']],
    ['Surgical Ward','Surgery','mehwish.ali',['hassan.khan']],
    ['Orthopaedic Ward','Orthopaedics','ayesha.rafiq',['sahar.malik']],
  ];
  for(const [i,[name,key,head,members]] of wards.entries()){
    const ward_id=await setup('ward',{name,department_id:dept[key],head_nurse_id:ids[head]});
    for(const m of members)await run(head,'hospital','set_nurse_ward',{ward_id,nurse_id:ids[m],status:'active'});
    beds[i]=[];
    for(const [j,[category,bed_capacity,daily_rate]] of [['general',4,1800],['general',4,1800],['semi_private',2,3200],['private',1,5500]].entries()){
      const room_id=await setup('room',{ward_id,room_number:String((i+1)*100+j+1),category,bed_capacity,daily_rate});
      for(let b=0;b<bed_capacity;b++){
        const bed_number=String((i+1)*100+j+1)+String.fromCharCode(65+b);
        beds[i].push(await setup('bed',{room_id,bed_number,operational_status:j===1 && b===3 && i%2===0?'maintenance':'available'}));
      }
    }
  }
  const patients=[];
  for(let i=0;i<64;i++){
    const given=(i%2?men:women)[Math.floor(i/2)];
    const name=given+' '+surnames[(i*7)%surnames.length];
    const dob=(1960+(i*17)%45)+'-'+String(1+(i*5)%12).padStart(2,'0')+'-'+String(1+(i*11)%28).padStart(2,'0');
    patients.push(await run(i===39?'nurse':'receptionist','patient','register_patient',{
      full_name:name,gender:i%2?'male':'female',date_of_birth:dob,
      phone:'+9239900'+String(10001+i),emergency_contact_phone:'+9239900'+String(20001+i),
      address:areas[i%areas.length]+', Karachi',blood_group:['A+','B+','O+','AB+','O-','B-','A-','unknown'][i%8],
      emergency_contact_name:(i%2?women:men)[(i+6)%32]+' '+surnames[(i*7)%surnames.length],
      allergy_status:i%3?'none_known':'unknown',
    }));
  }
  for(let i=0;i<20;i++){
    const d=i<10?0:1+(i%3), t=Math.floor(i/10)*1440+(i%10)*30;
    await rec('book_appointment',{patient_id:patients[40+i],doctor_id:ids[doctors[d]],service_id:fees[d],
      scheduled_at:at(t),end_at:at(t+20),reason:reasons[i%reasons.length]});
  }
  for(let i=0;i<40;i++){
    const w=[0,0,0,0,1,1,1,2,3,4,1,0][i];
    const d=i<12?Math.max(0,w-1):i>=28 && i<=30?i-28:i>=31||i%2===0?0:1+i%3;
    const dr=doctors[d], patient_id=patients[i], emergency=i>=38;
    const visit=await rec('create_encounter',{patient_id,doctor_id:i===39?null:ids[dr],department_id:dept[departments[d][0]],
      type:emergency?'emergency':'opd',priority:emergency?'emergency':i%5===0?'urgent':'routine'});
    const care=(action,payload)=>run(dr,'clinical',action,payload);
    const queue=action=>run(dr,'patient',action,{id:visit});
    if(i>=33)continue;
    await queue('call');
    if(i>=31)continue;
    await queue('start_consultation');
    const note=await care('save_note',{encounter_id:visit,note_type:'consultation',
      content:reasons[i%reasons.length]+'. '+(i<12?'Ward admission discussed with the patient.':i<28?'Visit summary shared with the patient.':'Assessment in progress.')});
    if(i!==30)await care('sign_note',{id:note});
    if(i<12){
      const encounter_id=await run(dr,'patient','approve_admission',{id:visit,reason:'Observation and inpatient review',expected_ward_type:'general',admission_urgency:i%3?'routine':'urgent'});
      if(i<11){
        const allocation=await rec('allocate_bed',{encounter_id,bed_id:beds[w].shift()});
        if(i<10)await rec('occupy_bed',{id:allocation});
        const nurse=w<2?(i===6?'relief':'nurse'):wards[w][3][0];
        await run(wards[w][2],'patient','assign_nurse',{id:encounter_id,nurse_id:ids[nurse],reason:'Day shift allocation'});
        const nursing=(action,payload)=>run(nurse,'clinical',action,payload);
        await nursing('record_vitals',{encounter_id,pulse:70+i,spo2:97+i%3,weight_kg:57+i*2,bp_systolic:116+i,bp_diastolic:74+i%5,temperature:36.4+i%4/10});
        if(i%4===0)await nursing('record_allergy',{encounter_id,allergen:i?'Latex':'Adhesive tape',reaction:'Skin irritation',severity:'Mild'});
        const order=async(order_type,fields)=>{
          const order_id=await care('create_order',{encounter_id,order_type,priority:i%4?'routine':'urgent'});
          const item=await care('add_order_item',{order_id,...fields});
          if(order_type==='medication'){
            const first=Date.now()-3600000;
            await care('configure_schedule',{id:item,starts_at:new Date(first).toISOString(),ends_at:new Date(first+86400000).toISOString(),interval_minutes:480});
          }
          await care('sign_order',{id:order_id});
          return item;
        };
        if(i===0 || i===4){
          const id=await order('procedure',{service_id:procedures[d],instructions:'Training procedure'});
          if(i===4)await care('complete_procedure',{id,reason:'Completed in the practice ward.'});
        }
        await order('nursing_task',{scheduled_at:i===1?null:new Date(Date.now()+(i-2)*1800000).toISOString(),instructions:['Record intake chart','Update observation sheet','Complete handover checklist'][i%3]});
        if(i<4){
          const item=await order('medication',{medication_name:'Training placebo',dose:'One unit',route:'Simulation',frequency:'Practice round'});
          if(i===0){
            const due=(await db.query('select id from clinical.scheduled_doses where order_item_id=$1 order by scheduled_at limit 1',[item])).rows[0];
            const original=await nursing('record_scheduled_dose',{id:due.id,status:'held',reason:'Pending review'});
            await nursing('correct_medication_outcome',{id:original,reason:'Training entry requires verification'});
            const request=await care('save_note',{encounter_id,note_type:'consult_request',recipient_id:ids['tariq.aziz'],content:'Training review of ward progress'});
            await care('sign_note',{id:request,due_at:at(1440)});
          }
        }
        if(i===2){
          const id=await nursing('save_note',{encounter_id,note_type:'handover',recipient_id:ids.relief,content:'Evening shift handover. Observation sheet updated.'});
          await nursing('sign_note',{id});
        }
        for(let j=0;j<2;j++){
          const k=(i+j*3)%tests.length, phase=(i+j*4)%8;
          const item=await order('lab',{service_id:tests[k],quantity:1});
          if(i===0 && j===0){
            const original=await lab('collect_specimen',{id:item,barcode:'SP-RETURN-01',specimen_type:'Whole blood'});
            await run('verifier','laboratory','reject_specimen',{id:original,reason:'Training sample returned for a replacement label'});
          }
          if(phase<2)continue;
          const specimen_id=await lab('collect_specimen',{id:item,barcode:'SP-'+(84001+2*i+j),specimen_type:k===0||k===3?'Whole blood':'Serum'});
          if(phase===2)continue;
          await lab('receive_specimen',{id:specimen_id});
          if(phase===3)continue;
          const result_id=await lab('save_result_draft',{specimen_id});
          await lab('save_result_value',{result_id,component_code:exams[k][1],value:exams[k][3]});
          if(phase===4)continue;
          const reviewed=await db.transaction(async tx=>{
            await tx.exec('set local role authenticated');
            await tx.query("select set_config('request.jwt.claim.sub',$1,true)",[ids.verifier]);
            return reviewedResult(tx,result_id);
          });
          await run('verifier','laboratory','verify_result',reviewed);
          if(phase===5)continue;
          await run('verifier','laboratory','release_result',{id:result_id});
          if(i===2 && j===1)await run(dr,'common','review_result',{
            id:result_id,action:'follow_up',followup_owner_id:ids[dr],due_at:at(180)});
        }
      }
    }else if(i<28){
      await run(dr,'patient','complete_visit',{id:visit,disposition:i===12||i%2?'follow_up':'completed',
        ...(i===12||i%2?{requested_for:at(7*1440).slice(0,10)}:{})});
    }
    if(i<28){
      const id=await finance('create_invoice',{encounter_id:visit});
      await finance('add_consultation_charge',{id,service_id:fees[d]});
      if(i%5!==0){
        await finance('issue_invoice',await reviewedInvoice(db,id));
        if(i%4!==0)await finance('record_payment',{patient_id,amount:[0,750,1500+d*300,2000+d*300][i%4],reference:'Counter '+(1+i%2)+' / '+(2100+i)});
      }
    }
  }
  const [draft]=(await db.query("select id from finance.invoices where status='draft' order by created_at,id limit 1")).rows;
  await run('hamza.rauf','finance','request_split',{id:draft.id,reason:'Separate counter collection requested in this practice case.'});
  for(const [from,to,message] of [
    ['receptionist','doctor','The morning clinic list is ready for review.'],
    ['doctor','nurse','Please confirm the ward handover list.'],
    ['nurse','head_nurse','The east ward census has been updated.'],
    ['head_nurse','admin','Please review maintenance requests for the medical wards.'],
    ['billing','receptionist','The second payment counter is now open.'],
    ['admin','billing','Please reconcile both counter totals at shift close.'],
    ['nurse','lab','The next specimen collection sheet is ready.'],
    ['lab','verifier','New results are awaiting verification.'],
    ['head_nurse','relief','The evening shift roster is ready.'],
  ])await run(from,'common','send_staff_message',{recipient_id:ids[to],message});
  // Keep practice files in local Storage rows. No patient data leaves loopback.
  await db.exec('alter table storage.objects add column body bytea, add column mime text, add unique(bucket_id,name)');
  const reports=await db.query('select r.*,v.value,v.unit from laboratory.released_reports r join laboratory.lab_result_values v on v.result_id=r.id');
  const browser=await chromium.launch({channel:'chrome',headless:true});
  try{
    const page=await browser.newPage();
    for(const r of reports.rows){
      const file_path=r.encounter_id+'/lab/'+r.order_item_id+'/'+r.id+'.pdf';
      await page.setContent('<style>body{font:16px Arial;color:#172b43;margin:60px}h1{color:#1458a8}p{padding:16px 0;border-top:1px solid #ccc}</style>'+
        '<h1>AL-HAQ HMS</h1><h2>Laboratory report</h2><p>'+r.full_name+' &nbsp; / &nbsp; '+r.mr_number+'</p>'+
        '<p>'+r.test_name+' &nbsp; <strong>'+r.value+' '+(r.unit??'')+'</strong></p>'+
        '<p>Fictional practice record. For software testing only.</p>');
      const pdf=await page.pdf({format:'A4'});
      await db.query("insert into storage.objects(bucket_id,name,body,mime) values('patient-documents',$1,$2,'application/pdf')",[file_path,pdf]);
      await run('lab','common','attach_document',{encounter_id:r.encounter_id,lab_result_id:r.id,order_item_id:r.order_item_id,file_path,document_type:'lab_report'});
    }
  }finally{await browser.close();}
  return ids;
}
