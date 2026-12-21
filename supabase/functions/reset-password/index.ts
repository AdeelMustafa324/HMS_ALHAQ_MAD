import {oneTimePassword} from "../_shared/one_time_password.mjs";
import {handleRequest,jsonResponse,requiredString,targetName,temporary} from "../_shared/admin_auth.ts";
Deno.serve(request=>handleRequest(request,async(ctx,body)=>{
 const id=requiredString(body,"staff_id",64);
 if(id===ctx.actorId) return jsonResponse(400,{error:"Ask another administrator to manage your own login."});
 const username=await targetName(ctx,id);
 const password=oneTimePassword();
 const {error}=await ctx.adminClient.auth.admin.updateUserById(id,{
  password,app_metadata:{...temporary(),hms_event:{action:"reset",actor:ctx.actorId,username,previous:username}}
 });
 return error?jsonResponse(409,{error:"Reset failed. Refresh staff and retry."}):
  jsonResponse(200,{username,one_time_password:password});
}));
