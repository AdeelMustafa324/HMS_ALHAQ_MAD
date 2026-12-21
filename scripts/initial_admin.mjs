import {oneTimePassword} from '../supabase/functions/_shared/one_time_password.mjs';
export async function ensureAdmin(client){
 const {data,error}=await client.schema('security').from('profiles').select('id,username,roles').contains('roles',['admin']).limit(1);
 if(error)throw Error('Cannot check administrators. Verify Data API exposure and migration 109.');
 if(data.length)return false;
 const probe=await client.schema('security').rpc('live_staff_session',{p_id:crypto.randomUUID(),p_session:crypto.randomUUID()});
 if(probe.error || probe.data!==false)throw Error('Apply and verify migration 109 before bootstrap.');
 const username='admin',password=oneTimePassword();
 const profile={username,full_name:'Administrator',roles:['admin']};
 const {error:failure}=await client.auth.admin.createUser({
  email:username+'@hms.local',password,email_confirm:true,
  app_metadata:{hms_managed:true,must_change_password:true,
   one_time_password_expires_at:new Date(Date.now()+259200000).toISOString(),
   hms_event:{action:'bootstrap',username,profile}}
 });
 if(failure)throw Error('Creation failed. Check the Auth alias and migration 109. Existing accounts were not overwritten.');
 return {username,password};
}
