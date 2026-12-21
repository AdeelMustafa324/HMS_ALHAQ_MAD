import {oneTimePassword} from "../_shared/one_time_password.mjs";
import {handleRequest,jsonResponse,requiredString,usernameOf,temporary,available} from "../_shared/admin_auth.ts";

function optionalText(body: Record<string, unknown>, key: string, limit = 200) {
  if (body[key] == null) return null;
  return requiredString(body, key, limit);
}

function named(value: string, label: string) {
  if (!/\p{L}/u.test(value)) throw jsonResponse(400, {error: "Include a letter in " + label + "."});
  return value;
}

Deno.serve(request => handleRequest(request, async (ctx, body) => {
  const {adminClient, actorId} = ctx;
  const username = usernameOf(body);
  const full_name = named(requiredString(body, "full_name", 160), "the full name");
  const supported = ["admin","receptionist","doctor","nurse","head_nurse","lab","billing"];
  if (!Array.isArray(body.roles) || !body.roles.length || body.roles.some(role => !supported.includes(role))) {
    throw jsonResponse(400, {error:"Choose valid staff roles."});
  }
  const roles = [...new Set(body.roles)];
  if (roles.length !== body.roles.length || (roles.length > 1 &&
      !(roles.length === 2 && (roles.every(r => ["receptionist","billing"].includes(r)) ||
                               roles.every(r => ["nurse","head_nurse"].includes(r)))))) {
    throw jsonResponse(400, {error:"Choose one role, Receptionist + Billing, or Nurse + Head Nurse."});
  }

  const phone = optionalText(body, "phone", 13);
  if (phone && !/^\+923\d{9}$/.test(phone)) {
    throw jsonResponse(400, {error:"Use a Pakistani mobile number."});
  }
  const employee_code = optionalText(body, "employee_code", 32);
  if (employee_code && !/^[A-Za-z0-9][A-Za-z0-9._/-]*$/.test(employee_code)) {
    throw jsonResponse(400, {error:"Invalid employee code."});
  }
  const department_id = optionalText(body, "department_id", 36);
  if (department_id && !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(department_id)) {
    throw jsonResponse(400, {error:"Choose a valid department."});
  }
  const designation = optionalText(body, "designation");
  if (designation) named(designation, "the designation");
  const doctor = roles.includes("doctor") ? {
    specialization: named(requiredString(body,"specialization"), "the specialization"),
    registration_number: requiredString(body,"registration_number",64),
    qualification: optionalText(body,"qualification"),
  } : null;
  if (doctor) {
    if (doctor.qualification) named(doctor.qualification, "the qualification");
    if (!/[\p{L}\p{N}]/u.test(doctor.registration_number)) {
      throw jsonResponse(400, {error:"Invalid doctor registration number."});
    }
  } else if (body.registration_number != null || body.specialization != null || body.qualification != null) {
    throw jsonResponse(400, {error:"Doctor credentials require the doctor role."});
  }
  await available(ctx, username);
  const password = oneTimePassword();
  const profile = {username,full_name,roles,phone,department_id,employee_code,designation};
  const {data,error} = await adminClient.auth.admin.createUser({
    email: username+"@hms.local", password, email_confirm:true,
    app_metadata:{...temporary(),hms_event:{action:"create",actor:actorId,username,profile,doctor}}
  });
  if (error || !data.user) return jsonResponse(409,{error:"Staff creation failed. Check username, department, employee code and doctor registration."});
  return jsonResponse(201,{id:data.user.id,username,one_time_password:password});
}));
