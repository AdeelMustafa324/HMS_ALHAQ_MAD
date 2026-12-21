import {handleRequest,jsonResponse,requiredString} from "../_shared/admin_auth.ts";
Deno.serve(request=>handleRequest(request,async({adminClient,actorId},body)=>{
 const id=requiredString(body,"staff_id",64);
 if(id===actorId)return jsonResponse(400,{error:"You cannot delete your own account."});
 const {error}=await adminClient.schema("security").rpc("remove_unused_staff",{p_id:id});
 if(error)return jsonResponse(409,{error:error.message});
 const {error:authError}=await adminClient.auth.admin.deleteUser(id);
 if(authError)return jsonResponse(500,{error:"The unused profile was removed and cannot access the app. Retry to remove its remaining Auth identity."});
 return jsonResponse(200,{success:true});
}));
