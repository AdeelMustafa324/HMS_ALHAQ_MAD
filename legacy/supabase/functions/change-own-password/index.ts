// Changes the authenticated staff member's own password and clears first-login state.
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respond(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") return respond(405, { error: "Method not allowed." });

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return respond(401, { error: "Authentication required." });
  }

  let body: Record<string, unknown>;
  try {
    const parsed: unknown = await request.json();
    if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed)) {
      return respond(400, { error: "A JSON object is required." });
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return respond(400, { error: "A valid JSON body is required." });
  }
  const password = body.password;
  if (typeof password !== "string" || password.length < 8 || password.length > 128 || password.trim().length === 0) {
    return respond(400, { error: "Password must be 8 to 128 characters." });
  }

  const url = Deno.env.get("SUPABASE_URL");
  const secretKey = Deno.env.get("HMS_SUPABASE_SECRET_KEY");
  if (!url || !secretKey) return respond(500, { error: "Server configuration is incomplete." });

  const adminClient = createClient(url, secretKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const token = authorization.slice("Bearer ".length);
  const { data: userData, error: userError } = await adminClient.auth.getUser(token);
  if (userError || !userData.user) return respond(401, { error: "Invalid or expired session." });

  const { data: profile, error: profileError } = await adminClient
    .from("staff_profiles")
    .select("id, status")
    .eq("id", userData.user.id)
    .maybeSingle();
  if (profileError) return respond(500, { error: "Unable to verify staff account." });
  if (!profile || profile.status !== "active") {
    return respond(403, { error: "An active staff account is required." });
  }

  const { error: passwordError } = await adminClient.auth.admin.updateUserById(
    userData.user.id,
    { password },
  );
  if (passwordError) return respond(400, { error: "Unable to update password." });

  const { error: profileUpdateError } = await adminClient
    .from("staff_profiles")
    .update({ must_change_password: false })
    .eq("id", userData.user.id);
  if (profileUpdateError) {
    return respond(500, { error: "Password changed, but account setup could not be completed." });
  }
  return respond(200, { success: true });
});
