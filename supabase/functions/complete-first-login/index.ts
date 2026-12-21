import {handleRequest,jsonResponse,requiredPassword,usernameOf,expired,available} from "../_shared/admin_auth.ts";
Deno.serve(request=>handleRequest(request,async(ctx,body)=>{
 if(ctx.metadata.must_change_password!==true)throw jsonResponse(403,{error:"First login is already complete."});
 if(expired(ctx.metadata))throw jsonResponse(403,{error:"One-time password expired. Ask the administrator to reset it."});
 const username=usernameOf(body),password=requiredPassword(body,username,ctx.username);
 if(username===ctx.username)throw jsonResponse(400,{error:"Choose a different username."});
 await available(ctx,username);
 const {error}=await ctx.adminClient.auth.admin.updateUserById(ctx.actorId,{
  password,email:username+"@hms.local",email_confirm:true,
  app_metadata:{hms_managed:true,must_change_password:false,one_time_password_expires_at:null,
    hms_event:{action:"complete",actor:ctx.actorId,issued_until:ctx.metadata.one_time_password_expires_at,previous:ctx.username,username}}
 });
 if(error)throw jsonResponse(409,{error:"Setup failed. Check username availability or sign in again."});
 return jsonResponse(200,{success:true});
},true,true));
