// Shared caller verification for staff credential Edge Functions.
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export type AdminContext = {
  adminClient: SupabaseClient;
  actorId: string;
  username: string;
  session: string;
  metadata: Record<string, unknown>;
};

export function jsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
  });
}

export async function requireActiveAdmin(request: Request, ownAccount = false, setup = false): Promise<AdminContext> {
  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    throw new Response(JSON.stringify({ error: "Authentication required." }), {
      status: 401,
      headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
    });
  }

  const url = Deno.env.get("SUPABASE_URL");
  // Prefer a dedicated secret if configured. Hosted functions also receive
  // their project's server-only service role credential from the platform.
  const secretKey = Deno.env.get("HMS_SUPABASE_SECRET_KEY") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !secretKey) {
    throw new Response(JSON.stringify({ error: "Server configuration is incomplete." }), {
      status: 500,
      headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
    });
  }

  const adminClient = createClient(url, secretKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const token = authorization.slice("Bearer ".length);
  const { data: userData, error: userError } = await adminClient.auth.getUser(token);
  if (userError || !userData.user) {
    throw new Response(JSON.stringify({ error: "Invalid or expired session." }), {
      status: 401,
      headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
    });
  }

  const { data: profile, error: profileError } = await adminClient
    .schema("security").from("profiles")
    .select("id, username, roles, status")
    .eq("id", userData.user.id)
    .maybeSingle();

  if (profileError) {
    throw new Response(JSON.stringify({ error: "Unable to verify staff permissions." }), {
      status: 500,
      headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
    });
  }
  if (!profile || profile.status !== "active" || (!ownAccount && !profile.roles?.includes("admin"))) {
    throw new Response(JSON.stringify({ error: "An active administrator account is required." }), {
      status: 403,
      headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
    });
  }

  const metadata = userData.user.app_metadata ?? {};
  let session = "";
  try {
    const segment = token.split(".")[1].replace(/-/g,"+").replace(/_/g,"/");
    session = JSON.parse(atob(segment)).session_id;
  } catch { throw jsonResponse(401,{error:"Invalid session."}); }
  if (!session) throw jsonResponse(401,{error:"Sign in again."});
  const {data:live,error:sessionError}=await adminClient.schema("security").rpc("live_staff_session",{p_id:userData.user.id,p_session:session});
  if(sessionError || live!==true) throw jsonResponse(401,{error:"Sign in again."});
  if (!setup && (metadata.must_change_password === true || expired(metadata)))
    throw jsonResponse(403,{error:"Complete first login before continuing."});
  return {adminClient,actorId:userData.user.id,username:profile.username,session,metadata};
}

export function expired(metadata: Record<string, unknown>) {
 const until=metadata.one_time_password_expires_at;
 return until==null ? metadata.must_change_password===true : !(Date.parse(String(until))>Date.now());
}
export function usernameOf(body: Record<string, unknown>) {
 const name=requiredString(body,"username",30).toLowerCase();
 if(!/^[a-z0-9._-]{3,30}$/.test(name)|| !/[a-z0-9]/.test(name) ||
     name.startsWith(".") || name.endsWith(".") || name.includes("..") ||
     ["admin","root","system","support"].includes(name))
  throw jsonResponse(400,{error:"Choose an available, non-reserved username of 3 to 30 letters, digits, dots, underscores or hyphens."});
 return name;
}
export function temporary() {
 return {hms_managed:true,must_change_password:true,one_time_password_expires_at:new Date(Date.now()+72*3600000).toISOString()};
}
export async function available(ctx:AdminContext,name:string,except?:string) {
 const {data,error}=await ctx.adminClient.schema("security").from("profiles").select("id").eq("username",name).maybeSingle();
 if(error) throw jsonResponse(503,{error:"Could not check the username."});
 if(data && data.id!==except) throw jsonResponse(409,{error:"Username is taken."});
}
export async function targetName(ctx:AdminContext,id:string) {
 const {data,error}=await ctx.adminClient.schema("security").from("profiles").select("username").eq("id",id).maybeSingle();
 if(error||!data)throw jsonResponse(404,{error:"Staff account not found."});
 return data.username as string;
}

export async function readJsonObject(request: Request): Promise<Record<string, unknown>> {
  let value: unknown;
  try {
    value = await request.json();
  } catch {
    throw jsonResponse(400, { error: "A valid JSON body is required." });
  }
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    throw new Response(JSON.stringify({ error: "A JSON object is required." }), {
      status: 400,
      headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
    });
  }
  return value as Record<string, unknown>;
}

export function requiredString(
  body: Record<string, unknown>,
  field: string,
  maxLength = 200,
): string {
  const value = body[field];
  if (typeof value !== "string" || value.trim().length === 0 || Array.from(value).length > maxLength || /[\x00-\x1f\x7f]/.test(value)) {
    throw new Response(JSON.stringify({ error: `Invalid ${field}.` }), {
      status: 400,
      headers: { ...corsHeaders, "Cache-Control":"no-store", "Content-Type": "application/json" },
    });
  }
  return value.trim();
}

export function requiredPassword(body: Record<string, unknown>, ...usernames: string[]): string {
  const password = body.password;
  if (typeof password !== "string" || password.length < 8 || password.length > 128 ||
      password.trim().length === 0) {
    throw jsonResponse(400, { error: "Password must contain 8 to 128 characters." });
  }
  const lower = password.toLowerCase();
  if (password.startsWith("Hms1!") || usernames.some(n => lower === n.toLowerCase() || lower === n.toLowerCase()+"123")) {
    throw jsonResponse(400,{error:"Choose a password unrelated to your username or one-time password."});
  }
  return password;
}

export async function handleRequest(
  request: Request,
  action: (context: AdminContext, body: Record<string, unknown>) => Promise<Response>,
  ownAccount = false,
  setup = false,
): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed." });
  }

  try {
    const context = await requireActiveAdmin(request, ownAccount, setup);
    try {
    const body = await readJsonObject(request);
    const response=await action(context, body);
    if(setup && !response.ok) throw response;
    return response;
    } catch(error) {
      if(setup) {
        const audit=await context.adminClient.schema("security").rpc("failed_setup",{p_id:context.actorId});
        if(audit.error)throw jsonResponse(503,{error:"Setup unavailable. Contact your administrator."});
      }
      throw error;
    }
  } catch (error) {
    if (error instanceof Response) return error;
    return jsonResponse(500, { error: "The staff account operation failed." });
  }
}
