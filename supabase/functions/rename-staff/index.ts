import {handleRequest,jsonResponse,requiredString,targetName,available,usernameOf} from "../_shared/admin_auth.ts";
Deno.serve(request=>handleRequest(request,async(ctx,body)=>{
 const id=requiredString(body,"staff_id",64);
 if(id===ctx.actorId) return jsonResponse(400,{error:"Ask another administrator to manage your own login."});
 const previous=await targetName(ctx,id),username=usernameOf(body);
 if(previous===username) throw jsonResponse(400,{error:"Choose a different username."});
 await available(ctx,username,id);
 const {error}=await ctx.adminClient.auth.admin.updateUserById(id,{
  email:username+"@hms.local",email_confirm:true,
  app_metadata:{hms_managed:true,hms_event:{action:"rename",actor:ctx.actorId,previous,username}}
 });
 return error?jsonResponse(409,{error:"Rename failed. Check availability and finish initial setup first."}):jsonResponse(200,{username});
}));
