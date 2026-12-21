import {handleRequest,jsonResponse,requiredPassword} from "../_shared/admin_auth.ts";
Deno.serve(request=>handleRequest(request,async({adminClient,actorId,username},body)=>{
 const password=requiredPassword(body,username);
 const {error}=await adminClient.auth.admin.updateUserById(actorId,{password,app_metadata:{must_change_password:false}});
 return error?jsonResponse(400,{error:"Unable to change password. Retry."}):jsonResponse(200,{success:true});
},true));
