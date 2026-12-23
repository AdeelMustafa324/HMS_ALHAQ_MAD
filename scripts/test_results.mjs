// Disposable database scenarios for findings 05 and 06. No hosted project or user data.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {installLocalSchema,upgradePractice} from './local_database.mjs';

const db=await PGlite.create(),dept=randomUUID(),ids={};
const as=async who=>{
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[who]]);
};
const rows=async (sql,params=[])=>(await db.query(sql,params)).rows;
const one=async (sql,params=[])=>(await rows(sql,params))[0];
const view=async (who,source,id)=>{
  await as(who);
  return one('select * from '+source+' where id=$1',[id]);
};
const act=async (who,schema,action,data,request_id=randomUUID())=>{
  await as(who);
  const row=await one('select '+schema+'.hms_command($1,$2::jsonb) saved',[action,{...data,request_id}]);
  return row.saved.id;
};
const desk=(a,d,q)=>act('desk','patient',a,d,q);
const care=(a,d,q)=>act('doctor','clinical',a,d,q);
const lab=(a,d,q)=>act('author','laboratory',a,d,q);
const verifier=(a,d,q)=>act('verifier','laboratory',a,d,q);
const doctor=(a,d,q)=>act('doctor','common',a,d,q);
const admin=(a,d)=>act('admin','hospital',a,d);
const due=()=>new Date(Date.now()+7200000).toISOString();
const request=(id,action='follow_up',owner=ids.doctor)=>({id,action,followup_owner_id:owner,due_at:due()});
const newVisit=async name=>{
  const patient_id=await desk('register_patient',{full_name:name});
  return desk('create_encounter',{patient_id,department_id:dept,doctor_id:ids.doctor,type:'opd'});
};
let service,serial=0,count=0,stage='';
const order=async (encounter_id,service_id=service,sign=true)=>{
  const id=await care('create_order',{encounter_id,order_type:'lab',priority:'urgent'});
  const item=await care('add_order_item',{order_id:id,service_id,quantity:1});
  if(sign)await care('sign_order',{id});
  return {id,item};
};
const collect=id=>lab('collect_specimen',{id,barcode:'SYN-'+(++serial),specimen_type:'Serum'});
const value=(result_id,measured)=>lab('save_result_value',{result_id,component_code:'TRAIN',value:measured});
const snapshot=id=>view('verifier','laboratory.review_snapshot',id);
const getReport=(id,key='doctor')=>view(key,'common.report_details',id);
const work=(id,key='doctor')=>view(key,'common.result_worklist',id);
const inbox=(id,key='doctor')=>view(key,'common.result_inbox',id);
const draft=async (visit,measured='246')=>{
  const {item}=await order(visit);
  const specimen_id=await collect(item);
  await lab('receive_specimen',{id:specimen_id});
  const id=await lab('save_result_draft',{specimen_id});
  const component=await value(id,measured);
  return {id,item,specimen_id,component};
};
const confirm=async id=>{
  const report=await snapshot(id);
  assert.ok(report.complete && report.components.length>0);
  return verifier('verify_result',{id,review_revision:Number(report.review_revision)});
};
const release=async id=>{
  await confirm(id);
  await verifier('release_result',{id});
  return id;
};
const published=async (visit,measured='81')=>release((await draft(visit,measured)).id);
const consult=async encounter_id=>{
  const id=await care('save_note',{encounter_id,note_type:'consult_request',recipient_id:ids.consultant,content:'Training second opinion'});
  await care('sign_note',{id});
  await act('consultant','clinical','accept_consult',{id});
  return id;
};
const consultantDraft=async encounter_id=>{
  const consultant=(a,d)=>act('consultant','clinical',a,d);
  const order_id=await consultant('create_order',{encounter_id,order_type:'lab',priority:'stat'});
  const item=await consultant('add_order_item',{order_id,service_id:service});
  await consultant('sign_order',{id:order_id});
  const specimen_id=await collect(item);
  await lab('receive_specimen',{id:specimen_id});
  const result=await lab('save_result_draft',{specimen_id});
  await value(result,'246');
  return result;
};
async function check(name,fn){
  stage=name;
  await fn();
  console.log('PASS',++count,name);
}
async function setup(){
  await db.exec('begin');
  await db.query("insert into hospital.departments(id,name,code,status) values($1,'Medicine','MED','active')",[dept]);
  const roles={admin:'admin',doctor:'doctor',consultant:'doctor',other:'doctor',nurse:'nurse',relief:'nurse',
    head:'head_nurse',author:'lab',verifier:'lab',billing:'billing',desk:'receptionist',second:'receptionist'};
  for(const [who,role] of Object.entries(roles)){
    const id=ids[who]=randomUUID();
    await db.query('insert into auth.users(id) values($1)',[id]);
    await db.query("insert into security.profiles(id,username,full_name,department_id,status,roles) values($1,$2,$2,$3,'active',$4)",[id,who,dept,[role]]);
    if(role==='doctor')await db.query("insert into security.doctors(id,registration_number,specialization,availability_status) values($1,$2,'Medicine','available')",[id,'TEST-'+who]);
  }
  await db.exec('commit');
  const department_id=await admin('save_department',{name:'Training Laboratory',code:'LAB',department_type:'laboratory',status:'active'});
  service=await admin('save_service',{department_id,type:'lab',code:'SYN',name:'Synthetic panel',price:100,status:'active'});
  await lab('save_test_component',{id:service,code:'TRAIN',name:'Training component',unit:'units',reference_range:'Fictional only',low:1,high:100,critical_high:200});
  await verifier('approve_test_config',{id:service});
}

try{
  await installLocalSchema(db,{through:120});
  await setup();
  await check('upgrade 120, previous ownerless decision and rejected sample, repeat startup',async()=>{
    const encounter=await newVisit('Historical Training');
    const {id}=await draft(encounter);
    await verifier('verify_result',{id});
    await verifier('release_result',{id});
    const historical=await doctor('review_result',{id,action:'repeat_test'});
    const {item}=await order(encounter);
    const sample=await collect(item);
    await verifier('reject_specimen',{id:sample,reason:'Earlier rejection'});
    await db.exec('reset role');
    const history=await db.exec(await readFile('docs/RESULT_UPGRADE_CHECK.sql','utf8'));
    const counts=Object.fromEntries(history[1].rows.map(r=>[r.finding,Number(r.affected)]));
    assert.equal(Object.keys(counts).length,9);
    assert.equal(counts['prior decisions to assign and date'],1);
    assert.equal(counts['prior owners missing or outside the active doctor role'],1);
    assert.equal(counts['pending lab orders with a previous rejection'],1);
    assert.equal(counts['pending critical alerts including escalation copies'],1);
    assert.equal(counts['reports needing definition or component review'],0);
    const formerVisit=await newVisit('Previous Consultant');
    const previousConsult=await consult(formerVisit);
    const previousResult=await consultantDraft(formerVisit);
    await verifier('verify_result',{id:previousResult});
    await verifier('release_result',{id:previousResult});
    await as('consultant');
    const priorAlert=await one('select id from common.notifications where lab_result_id=$1',[previousResult]);
    await act('consultant','common','acknowledge_notification',{id:priorAlert.id});
    await care('close_consult',{id:previousConsult,reason:'Earlier work complete'});
    const pendingVisit=await newVisit('Unresolved Consultation Alert');
    const pendingConsult=await consult(pendingVisit);
    const pendingResult=await consultantDraft(pendingVisit);
    await verifier('verify_result',{id:pendingResult});
    await verifier('release_result',{id:pendingResult});
    await as('consultant');
    const pendingAlert=await one('select id from common.notifications where lab_result_id=$1',[pendingResult]);
    await care('close_consult',{id:pendingConsult,reason:'Past consultation'});
    await db.exec('reset role');
    await upgradePractice(db);
    await upgradePractice(db);
    assert.equal(await getReport(previousResult,'consultant'),undefined);
    assert.equal((await view('consultant','common.notification_board',priorAlert.id)).task_state,'superseded');
    assert.equal(await getReport(pendingResult,'consultant'),undefined);
    const retired=await view('consultant','common.notification_board',pendingAlert.id);
    assert.equal(retired.critical_pending,false);
    assert.equal(retired.acknowledged_at,null);
    assert.equal(retired.read_at,null);
    assert.equal(Number((await one('select critical from common.notification_summary')).critical),0);
    await assert.rejects(()=>act('consultant','common','acknowledge_notification',{id:pendingAlert.id}),/no longer assigned/);
    await as('doctor');
    const current=await rows('select * from common.notification_board where lab_result_id=$1 and critical_pending',[pendingResult]);
    assert.equal(current.length,1);
    await doctor('acknowledge_notification',{id:current[0].id});
    assert.equal((await inbox(pendingResult)).can_review,true);
    assert.equal((await getReport(id)).components[0].value,'246');
    assert.equal((await work(historical)).status,'needs_assignment');
    assert.equal((await work(historical)).due_at,null);
    assert.equal((await view('author','laboratory.pending_orders',item)).previous_barcode,'SYN-2');
    const replacement=await collect(item);
    assert.equal((await view('author','laboratory.lab_specimens',replacement)).replaces_specimen_id,sample);
    await doctor('assign_result_work',{id:historical,revision:1,followup_owner_id:ids.doctor,due_at:due(),reason:'Check previous request'});
    assert.equal((await work(historical)).status,'pending');
    await doctor('accept_result_work',{id:historical,revision:2});
    await assert.rejects(()=>doctor('close_repeat_request',{id:historical,revision:3}),/required/);
    await doctor('close_repeat_request',{id:historical,revision:3,reason:'Historical request reviewed'});
    assert.equal((await work(historical)).status,'closed');
  });

  await check('F01 · stale 246 to 81, missing review, author denial, override and retry',async()=>{
    const {id,component}=await draft(await newVisit('Result Revision'));
    const before=await snapshot(id);
    assert.equal(before.components[0].value,'246');
    assert.equal(await view('doctor','laboratory.review_snapshot',id),undefined);
    const verify=r=>verifier('verify_result',{id,review_revision:Number(r.review_revision)});
    await assert.rejects(()=>lab('verify_result',{id,review_revision:Number(before.review_revision)}),/Another/);
    await assert.rejects(()=>verifier('verify_result',{id}),/review is missing/);
    await value(id,'81');
    await assert.rejects(()=>verify(before),/result changed/);
    const updated=await snapshot(id);
    assert.equal(updated.status,'draft');
    assert.equal(updated.verified_by,null);
    assert.equal(updated.released_at,null);
    assert.equal(updated.components[0].value,'81');
    assert.equal(await getReport(id),undefined);
    await lab('override_result_flag',{id:component,flag:'high',reason:'Synthetic test flag'});
    await assert.rejects(()=>verify(updated),/result changed/);
    const flagged=await snapshot(id);
    assert.equal(flagged.components[0].flag,'high');
    assert.equal(flagged.components[0].automatic_flag,'normal');
    await lab('override_result_flag',{id:component,flag:'high',reason:'Synthetic reason change'});
    await assert.rejects(()=>verify(flagged),/result changed/);
    const reviewed=await snapshot(id);
    assert.equal(reviewed.components[0].override_reason,'Synthetic reason change');
    const data={id,review_revision:Number(reviewed.review_revision)},key=randomUUID();
    await db.exec('reset role');
    assert.equal((await rows('select from common.notifications where lab_result_id=$1',[id])).length,0);
    assert.equal(await verifier('verify_result',data,key),id);
    assert.equal(await verifier('verify_result',data,key),id);
    await assert.rejects(()=>verifier('verify_result',{...data,review_revision:1},key),/differs/);
    await assert.rejects(()=>verify(reviewed),/Only draft/);
    assert.equal((await snapshot(id)).verified_by,ids.verifier);
    await assert.rejects(()=>lab('release_result',{id}),/different/);
    const retry=randomUUID();
    await verifier('release_result',{id},retry);
    await verifier('release_result',{id},retry);
    assert.equal((await getReport(id)).components[0].value,'81');
    assert.equal((await rows('select from common.notifications where lab_result_id=$1',[id])).length,1);
  });

  await check('F20 · reason, collector notice, replacement chain and single charge',async()=>{
    const {item}=await order(await newVisit('Sample Recollection'));
    const original=await collect(item);
    const rejection={id:original,reason:'Synthetic return for recollection'},key=randomUUID();
    await verifier('reject_specimen',rejection,key);
    await verifier('reject_specimen',rejection,key);
    const pending=await view('author','laboratory.pending_orders',item);
    assert.ok(pending.recollection_required);
    assert.equal(pending.rejection_reason,rejection.reason);
    assert.equal(pending.rejected_specimen_id,original);
    const notices=await rows("select * from common.notifications where specimen_id=$1 and type='specimen_recollection'",[original]);
    assert.equal(notices.length,1);
    assert.equal(notices[0].user_id,ids.author);
    assert.equal(await view('billing','laboratory.pending_orders',item),undefined);
    const replacement=await collect(item);
    assert.equal((await view('author','laboratory.lab_specimens',original)).status,'rejected');
    assert.equal((await view('author','laboratory.lab_specimens',replacement)).replaces_specimen_id,original);
    assert.equal(await view('author','laboratory.pending_orders',item),undefined);
    await assert.rejects(()=>collect(item),/already/);
    await lab('receive_specimen',{id:replacement});
    const id=await lab('save_result_draft',{specimen_id:replacement});
    await assert.rejects(()=>verifier('reject_specimen',{...rejection,id:replacement}),/already has a result/);
    await value(id,'81');
    await release(id);
    await as('billing');
    assert.equal((await rows('select * from finance.unbilled_charges where order_item_id=$1',[item])).length,1);
  });

  await check('F20 · a second rejection invalidates an old collection form without breaking replay',async()=>{
    const {item}=await order(await newVisit('Replacement Chain'));
    const original=await collect(item);
    await verifier('reject_specimen',{id:original,reason:'First synthetic return'});
    const data={id:item,barcode:'RETURN-A',specimen_type:'Training',expected_rejected_specimen_id:original};
    const key=randomUUID(),first=await lab('collect_specimen',data,key);
    await verifier('reject_specimen',{id:first,reason:'Second synthetic return'});
    assert.equal(await lab('collect_specimen',data,key),first);
    await assert.rejects(()=>lab('collect_specimen',{...data,barcode:'STALE-A'}),/specimen request changed/);
    await assert.rejects(()=>lab('collect_specimen',{...data,expected_rejected_specimen_id:null}),/specimen request changed/);
    const current=await view('author','laboratory.pending_orders',item);
    assert.equal(current.rejected_specimen_id,first);
    assert.equal(current.previous_barcode,'RETURN-A');
    const notices=await rows("select * from common.notification_board where type='specimen_recollection' and encounter_id=$1",[current.encounter_id]);
    assert.deepEqual(notices.map(r=>r.task_state).sort(),['open','resolved']);
    const second=await lab('collect_specimen',{...data,barcode:'RETURN-B',expected_rejected_specimen_id:first});
    assert.equal((await view('author','laboratory.lab_specimens',second)).replaces_specimen_id,first);
    assert.equal((await rows("select * from common.notification_board where work_id=$1",[item])).length,0);
  });

  await check('F04 · invalid owner, changed access, due state, acceptance, delegation and completion',async()=>{
    const visit=await newVisit('Assigned Follow Up'),id=await published(visit);
    const first=await consult(visit);
    await as('doctor');
    const choices=()=>rows('select * from common.result_owner_choices where encounter_id=$1',[visit]);
    assert.deepEqual((await choices()).map(c=>c.id).sort(),[ids.consultant,ids.doctor].sort());
    assert.ok((await choices()).every(c=>/doctor/.test(c.display_name)));
    const stale=request(id,'follow_up',ids.consultant);
    await care('close_consult',{id:first,reason:'Second opinion no longer needed'});
    assert.equal((await choices()).length,1);
    for(const invalid of [stale,request(id,'follow_up',ids.billing),request(id,'follow_up',ids.other),
      {id,action:'repeat_test'},request(id,'follow_up',null),{...request(id),due_at:'2001-01-01'},
      {id,action:'repeat_test',followup_owner_id:ids.doctor}]){
      await assert.rejects(()=>doctor('review_result',invalid),/eligible doctor|future due/);
      assert.equal((await inbox(id)).can_review,true);
      assert.equal((await rows('select from common.diagnostic_reviews where lab_result_id=$1',[id])).length,0);
    }
    await assert.rejects(()=>act('billing','common','review_result',request(id)),/authorized/);
    await assert.rejects(()=>act('other','common','review_result',request(id)),/outside/);
    const consultId=await consult(visit);
    const payload=request(id,'follow_up',ids.consultant),key=randomUUID();
    const review=await doctor('review_result',payload,key);
    assert.equal(await doctor('review_result',payload,key),review);
    await assert.rejects(()=>doctor('review_result',payload),/already reviewed/);
    await assert.rejects(()=>act('consultant','common','review_result',payload),/outstanding work/);
    assert.equal((await inbox(id)).review_tab,'reviewed');
    assert.equal(await work(review,'other'),undefined);
    const pending=await work(review,'consultant');
    assert.ok(pending.my_work && pending.outstanding && !pending.overdue);
    assert.equal(pending.due_at.toISOString(),payload.due_at);
    assert.equal((await rows("select * from common.notifications where type='result_followup' and review_id=$1",[review])).length,1);
    await db.exec('reset role');
    assert.match((await one('select security.staff_blockers($1) as why',[ids.consultant])).why,/1 open laboratory follow-ups/);
    await assert.rejects(()=>doctor('accept_result_work',{id:review,revision:1}),/assigned doctor/);
    await assert.rejects(()=>care('close_consult',{id:consultId,reason:'Testing access'}),/laboratory follow-up/);
    const take={id:review,revision:1},token=randomUUID();
    const assignee=(a,b,r)=>act('consultant','common',a,b,r);
    await assignee('accept_result_work',take,token);
    await assignee('accept_result_work',take,token);
    await assert.rejects(()=>assignee('accept_result_work',take),/changed/);
    await doctor('assign_result_work',{id:review,revision:2,followup_owner_id:ids.doctor,due_at:due(),reason:'Taking over'});
    await assert.rejects(()=>assignee('complete_result_work',{id:review,revision:2,reason:'Late'}),/changed/);
    await care('close_consult',{id:consultId,reason:'End consultation after reassignment'});
    assert.equal(await work(review,'consultant'),undefined);
    assert.equal(await getReport(id,'consultant'),undefined);
    await doctor('accept_result_work',{id:review,revision:3});
    await assert.rejects(()=>doctor('complete_result_work',{id:review,revision:4}),/required/);
    const done={id:review,revision:4,reason:'Fictional outcome documented'},again=randomUUID();
    await doctor('complete_result_work',done,again);
    await doctor('complete_result_work',done,again);
    assert.equal((await work(review)).status,'completed');
    assert.equal((await inbox(id)).work_pending,false);
    assert.equal((await getReport(id)).reviews[0].decision_reason,done.reason);
  });

  await check('F04 · repeat is explicit, correctly matched, reopened after stop, and resolved once',async()=>{
    const visit=await newVisit('Repeat Request'),id=await published(visit);
    const original=await getReport(id);
    const review=await doctor('review_result',request(id,'repeat_test'));
    await doctor('accept_result_work',{id:review,revision:1});
    const unsuitable=await order(await newVisit('Different Patient'));
    const candidate=await order(visit,service,false);
    const link=(item,revision=2,key)=>doctor('link_repeat_order',{id:review,revision,order_item_id:item},key);
    await assert.rejects(()=>doctor('complete_result_work',{id:review,revision:2,reason:'Cannot bypass repeat'}),/request type/);
    for(const item of [unsuitable.item,candidate.item,original.order_item_id]){
      await assert.rejects(()=>link(item),/new signed order/);
    }
    await care('sign_order',{id:candidate.id});
    const choices=await rows('select id from common.repeat_order_choices where review_id=$1',[review]);
    assert.deepEqual(choices,[{id:candidate.item}]);
    const retry=randomUUID();
    await link(candidate.item,2,retry);
    await link(candidate.item,2,retry);
    assert.equal((await work(review)).status,'linked');
    await care('stop_order',{id:candidate.id,reason:'Repeat cancelled'});
    assert.equal((await work(review)).status,'pending');
    assert.equal((await getReport(id)).reviews[0].status,'pending');
    await doctor('accept_result_work',{id:review,revision:4});
    const replacement=await order(visit);
    await link(replacement.item,5);
    assert.equal((await work(review)).repeat_item_id,replacement.item);
    assert.equal((await work(review)).outstanding,false);
  });

  await check('F19 · exact attachment-free reviewed version, amendment, timeline and revocation',async()=>{
    const visit=await newVisit('Version Review'),id=await published(visit);
    const requestId=await consult(visit);
    await doctor('review_result',{id,action:'no_action'});
    const original=await getReport(id);
    assert.equal(original.documents.length,0);
    assert.equal(original.components[0].value,'81');
    assert.equal(original.reviews[0].reviewer_name,'doctor');
    assert.equal(original.reviews[0].action,'no_action');
    assert.equal((await inbox(id)).review_tab,'reviewed');
    const next=await lab('amend_result',{id,reason:'Synthetic amendment'});
    await value(next,'82');
    assert.equal(await getReport(next),undefined);
    await release(next);
    assert.equal((await inbox(next)).review_tab,'pending');
    assert.equal((await inbox(id)).review_tab,'reviewed');
    assert.equal((await getReport(id)).components[0].value,'81');
    const revised=await getReport(next);
    assert.equal(revised.components[0].value,'82');
    assert.deepEqual(revised.versions.map(v=>v.id),[next,id]);
    assert.equal(revised.reviews.length,0);
    const events=await rows("select id from clinical.encounter_timeline where encounter_id=$1 and event_type='result'",[visit]);
    assert.deepEqual(events.map(v=>v.id).sort(),['lab:'+id,'lab:'+next].sort());
    await assert.rejects(()=>act('consultant','common','review_result',{id,action:'reviewed'}),/amendment/);
    await act('consultant','common','review_result',{id:next,action:'reviewed'});
    assert.ok(await getReport(next,'consultant'));
    await care('close_consult',{id:requestId,reason:'Opinion complete'});
    for(const key of ['consultant','other','billing','desk']){
      for(const version of [id,next]){
        assert.equal(await getReport(version,key),undefined);
        assert.equal(await view(key,'laboratory.review_snapshot',version),undefined);
        assert.equal((await rows('select * from common.diagnostic_reviews where lab_result_id=$1',[version])).length,0);
      }
    }
    assert.equal((await inbox(next)).can_review,true);
  });

  const notices=async (who,where,params=[])=>{
    await as(who);
    return rows('select * from common.notification_board where '+where,params);
  };
  const summary=async who=>{
    await as(who);
    return one('select unread::int,critical::int from common.notification_summary');
  };
  await check('F30 · zero unread, persistent critical count, escalation copies and independent review',async()=>{
    // Clear only earlier training alerts on this disposable copy.
    for(const n of await notices('doctor','critical_pending'))await doctor('acknowledge_notification',{id:n.id});
    const visit=await newVisit('Critical Alert'),id=await published(visit,'246');
    const [notice]=await notices('doctor','lab_result_id=$1',[id]);
    assert.equal(notice.work_type,'report');
    assert.equal(notice.work_id,id);
    assert.equal(notice.full_name,'Critical Alert');
    assert.ok(notice.critical_pending && notice.can_review);
    await assert.rejects(()=>act('other','common','acknowledge_notification',{id:notice.id}),/eligible|record/i);
    const key=randomUUID();
    await doctor('mark_all_notifications_read',{},key);
    assert.deepEqual(await summary('doctor'),{unread:0,critical:1});
    const [read]=await notices('doctor','critical_pending');
    assert.ok(read.read_at && !read.acknowledged_at);
    assert.equal(read.task_status,'Acknowledgment required');
    await db.exec('reset role');
    await db.query("update common.notifications set created_at=now()-interval '16 minutes' where lab_result_id=$1",[id]);
    await db.exec('set role service_role');
    assert.equal((await one('select common.escalate_critical_results() count')).count,1);
    assert.equal((await one('select common.escalate_critical_results() count')).count,0);
    const [escalation]=await notices('verifier','lab_result_id=$1',[id]);
    assert.equal(escalation.work_id,id);
    assert.equal(escalation.can_review,false);
    assert.equal((await summary('verifier')).critical,1);
    await doctor('acknowledge_notification',{id:notice.id});
    assert.deepEqual(await summary('doctor'),{unread:0,critical:0});
    assert.equal((await summary('verifier')).critical,0);
    const copy=await view('verifier','common.notification_board',escalation.id);
    assert.equal(copy.read_at,null);
    assert.ok(copy.acknowledged_at);
    assert.equal((await inbox(id)).can_review,true);
    const updated=await view('doctor','common.notification_board',notice.id);
    assert.equal(updated.task_status,'Acknowledged · review pending');
    await doctor('review_result',{id,action:'reviewed'});
    assert.equal((await view('doctor','common.notification_board',notice.id)).can_review,false);
    const another=await published(visit,'246');
    await doctor('mark_all_notifications_read',{},key);
    assert.deepEqual(await summary('doctor'),{unread:1,critical:1});
    await doctor('review_result',{id:another,action:'no_action'});
    assert.equal((await summary('doctor')).critical,1);
    const [again]=await notices('doctor','critical_pending');
    await doctor('acknowledge_notification',{id:again.id});
  });

  await check('F16 · two admissions, allocation in a second session and a superseded placement notice',async()=>{
    const admit=async name=>{
      const id=await newVisit(name);
      await act('doctor','patient','call',{id});
      await act('doctor','patient','start_consultation',{id});
      const note=await care('save_note',{encounter_id:id,note_type:'consultation',content:'Fictional admission'});
      await care('sign_note',{id:note});
      return act('doctor','patient','approve_admission',{id,reason:'Fictional admission',expected_ward_type:'general',admission_urgency:'routine'});
    };
    const stay=await admit('First Ward Patient'),other=await admit('Second Ward Patient');
    const pending=await notices('desk',"type='admission_approved'");
    assert.equal(pending.length,2);
    const first=pending.find(n=>n.work_id===stay);
    assert.equal(first.full_name,'First Ward Patient');
    assert.equal(pending.find(n=>n.work_id===other).full_name,'Second Ward Patient');
    assert.ok(first.mr_number && first.work_type==='placement');
    assert.equal(await view('second','common.notification_board',first.id),undefined);
    const ward_id=await admin('save_ward',{name:'Test Ward',department_id:dept,head_nurse_id:ids.head,status:'active'});
    const room_id=await admin('save_room',{ward_id,room_number:'45',daily_rate:90,category:'general',status:'active'});
    const bed_id=await admin('save_bed',{room_id,bed_number:'45A',operational_status:'available'});
    for(const nurse_id of [ids.nurse,ids.relief])await admin('set_nurse_ward',{ward_id,nurse_id,status:'active'});
    const bed=await act('second','patient','allocate_bed',{encounter_id:stay,bed_id});
    const done=await view('desk','common.notification_board',first.id);
    assert.equal(done.task_state,'resolved');
    assert.equal(done.work_id,null);
    assert.equal(done.read_at,null);
    assert.equal((await notices('desk',"type='admission_approved' and task_state='open'"))[0].work_id,other);
    const [reserved]=await notices('head',"type='nurse_assignment'");
    assert.equal(reserved.work_id,stay);
    await desk('occupy_bed',{id:bed});
    assert.equal((await view('head','common.notification_board',reserved.id)).task_state,'superseded');
    const [occupied]=await notices('head',"type='nurse_assignment' and task_state='open'");
    assert.equal(occupied.work_type,'assignment');
    const assign=(nurse,previous)=>act('head','patient','assign_nurse',{id:stay,nurse_id:ids[nurse],expected_nurse_id:ids[previous],reason:'Training shift'});
    await assign('nurse');
    assert.equal((await view('head','common.notification_board',occupied.id)).task_state,'resolved');
    const handover=async()=>{
      const id=await act('nurse','clinical','save_note',{encounter_id:stay,note_type:'handover',content:'Fictional shift report',recipient_id:ids.relief});
      await act('nurse','clinical','sign_note',{id});
      return id;
    };
    const note=await handover();
    const [alert]=await notices('relief',"type='handover'");
    assert.equal(alert.work_id,note);
    assert.equal(alert.work_type,'handover');
    assert.equal(alert.full_name,'First Ward Patient');
    await act('relief','clinical','accept_handover',{id:note});
    const accepted=await view('relief','common.notification_board',alert.id);
    assert.equal(accepted.task_status,'Handover accepted');
    assert.equal(accepted.read_at,null);
    assert.equal(accepted.work_id,null);
    await assign('nurse','relief');
    const revoked=await view('relief','common.notification_board',alert.id);
    for(const key of ['encounter_id','work_id','mr_number','full_name'])assert.equal(revoked[key],null);
    assert.equal(await view('relief','common.notifications',alert.id),undefined);
    assert.equal(revoked.unread,true);
    assert.ok((await summary('relief')).unread>0);
    await act('relief','common','read_notification',{id:alert.id});
    assert.equal((await view('relief','common.notification_board',alert.id)).unread,false);
    assert.equal(await view('relief','clinical.clinical_notes',note),undefined);
    const old=await handover();
    const [stale]=await notices('relief','work_id=$1',[old]);
    await assign('relief','nurse');
    await assign('nurse','relief');
    assert.equal((await view('relief','common.notification_board',stale.id)).task_state,'superseded');
    assert.equal(await view('relief','clinical.clinical_notes',old),undefined);
    assert.equal(await view('relief','patient.encounter_board',stay),undefined);
    await db.exec('reset role');
    assert.doesNotMatch((await one('select security.staff_blockers($1) as why',[ids.relief])).why,/pending handovers/);
    await assert.rejects(()=>act('relief','clinical','accept_handover',{id:old}),/assignment changed/);
  });

  await check('F16 · direct links to messages, consultations, recollection and result follow-up',async()=>{
    const visit=await newVisit('Work Context');
    const message=await doctor('send_staff_message',{recipient_id:ids.other,message:'Training message'});
    const [alert]=await notices('other',"type='staff_message'");
    assert.equal(alert.work_id,message);
    await act('other','common','read_message',{id:message});
    assert.equal((await view('other','common.notification_board',alert.id)).task_state,'resolved');
    const consultation=await consult(visit);
    assert.equal((await notices('consultant','work_id=$1',[consultation]))[0].task_status,'Accepted');
    await care('close_consult',{id:consultation,reason:'Complete'});
    for(const n of await notices('consultant',"type='consult_request' and task_state='resolved'")){
      assert.equal(n.full_name,null);
      assert.equal(n.work_id,null);
    }
    const {item}=await order(visit),specimen=await collect(item);
    await verifier('reject_specimen',{id:specimen,reason:'Test rejection'});
    const [returned]=await notices('author','work_id=$1',[item]);
    assert.equal(returned.work_type,'recollection');
    await collect(item);
    assert.equal((await view('author','common.notification_board',returned.id)).task_status,'Recollected');
    const report=await published(visit);
    const review=await doctor('review_result',request(report));
    const [owner]=await notices('doctor','work_id=$1',[review]);
    assert.equal(owner.work_type,'result_work');
    await doctor('accept_result_work',{id:review,revision:1});
    await doctor('complete_result_work',{id:review,revision:2,reason:'Training resolution'});
    const resolved=await view('doctor','common.notification_board',owner.id);
    assert.equal(resolved.task_state,'resolved');
    assert.equal(resolved.read_at,null);
  });

  await check('F16/F19 · a critical report cannot restore access to a former consultant',async()=>{
    const visit=await newVisit('Consultant Access');
    const assignment=await consult(visit);
    const result=await consultantDraft(visit);
    await release(result);
    const [alert]=await notices('consultant','lab_result_id=$1',[result]);
    assert.ok(alert.critical_pending);
    const end=()=>care('close_consult',{id:assignment,reason:'Consultant leaving'});
    await assert.rejects(end,/critical alerts/);
    await act('consultant','common','acknowledge_notification',{id:alert.id});
    await act('consultant','common','review_result',{id:result,action:'reviewed'});
    await end();
    assert.equal(await getReport(result,'consultant'),undefined);
    assert.equal((await view('consultant','common.notification_board',alert.id)).full_name,null);
    assert.equal(await view('consultant','common.notifications',alert.id),undefined);
    const amendment=await lab('amend_result',{id:result,reason:'Updated training report'});
    await value(amendment,'248');await release(amendment);
    assert.equal(await getReport(amendment,'consultant'),undefined);
    assert.equal((await notices('doctor','lab_result_id=$1',[amendment]))[0].critical_pending,true);
    assert.equal((await rows('select * from common.result_owner_choices where encounter_id=$1',[visit])).length,1);
  });

  await check('F01 · a revised test definition invalidates prior review and preserves the original report',async()=>{
    const visit=await newVisit('Definition Amendment'),original=await published(visit);
    const before=await snapshot(original);
    await lab('save_test_component',{id:service,code:'TRAIN',name:'Training component',unit:'revised',low:1,high:100});
    await verifier('approve_test_config',{id:service});
    assert.deepEqual((await snapshot(original)).test_definition,before.test_definition);
    const amended=await lab('amend_result',{id:original,reason:'Synthetic definition change',use_current_definition:true,
      definition_change_reason:'Use updated units'});
    const empty=await snapshot(amended);
    assert.ok(Number(empty.review_revision)>1);
    assert.equal(empty.complete,false);
    await assert.rejects(()=>verifier('verify_result',{id:amended,review_revision:1}),/result changed/);
    await assert.rejects(()=>verifier('verify_result',{id:amended,review_revision:Number(empty.review_revision)}),/every approved component/);
    await value(amended,'82');
    await release(amended);
    assert.equal((await getReport(amended)).components[0].unit,'revised');
    assert.equal((await getReport(original)).components[0].unit,'units');
  });

  await check('D03 · report release and next-day upload remain separate in document details',async()=>{
    const visit=await newVisit('Different Document Dates'),result=await published(visit);
    const report=await snapshot(result);
    // Seed a historical attachment with no independent document release event.
    await db.exec('reset role');
    const path=visit+'/lab/'+report.order_item_id+'/next-day.pdf';
    await db.query("insert into storage.objects(bucket_id,name)values('patient-documents',$1)",[path]);
    const doc=await one(`insert into common.patient_documents
        (encounter_id,order_item_id,lab_result_id,document_type,file_path,uploaded_by,uploaded_at)
      select $1,order_item_id,id,'lab_report',$2,$3,released_at+interval '24 hours'
        from laboratory.lab_results where id=$4 returning id,released_at,uploaded_at`,
      [visit,path,ids.author,result]);
    assert.equal(doc.released_at,null);
    for(const role of ['doctor','author']){
      const detail=await view(role,'common.document_board',doc.id);
      assert.deepEqual(detail.released_at,report.released_at);
      assert.deepEqual(detail.uploaded_at,doc.uploaded_at);
      assert.equal(detail.uploaded_at-detail.released_at,86400000);
      assert.equal(detail.version_number,report.version_number);
      assert.ok(!('file_path' in detail));
    }
    assert.equal(await view('other','common.document_board',doc.id),undefined);
  });
  console.log('PASS all',count,'laboratory and alert groups');
}catch(error){
  console.error('FAIL',stage,error.message,error.where??'',error.detail??'',error.stack?.split('\n').slice(1,5).join('\n'));
  process.exitCode=1;
}finally{await db.close()}
