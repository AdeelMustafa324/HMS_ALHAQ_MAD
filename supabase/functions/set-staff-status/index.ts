import {handleRequest,jsonResponse,requiredString} from "../_shared/admin_auth.ts";
Deno.serve(request=>handleRequest(request,async({adminClient,actorId},body)=>{
 const id=requiredString(body,"staff_id",64),status=requiredString(body,"status",16);
 if(!["active","inactive"].includes(status))return jsonResponse(400,{error:"Choose active or inactive."});
 if(id===actorId&&status==="inactive")return jsonResponse(400,{error:"You cannot deactivate your own account."});
 const {data:target,error:lookup}=await adminClient.schema("security").from("profiles").select("id,status").eq("id",id).maybeSingle();
 if(lookup||!target)return jsonResponse(404,{error:"Staff account not found."});
 const {error}=await adminClient.schema("security").rpc("set_staff_status",{p_id:id,p_status:status});
 if(error)return jsonResponse(409,{error:error.message});
 const {error:authError}=await adminClient.auth.admin.updateUserById(id,{ban_duration:status==="inactive"?"876000h":"none"});
 if(authError){
  // Keep an inactive profile blocked by RLS. Activation failure also returns it to inactive.
  await adminClient.schema("security").rpc("set_staff_status",{p_id:id,p_status:"inactive"});
  return jsonResponse(500,{error:"The account remains inactive. Auth status could not be synchronized; retry the activation or deactivation."});
 }
 return jsonResponse(200,{success:true});
}));
