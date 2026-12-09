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
};

export function jsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

export async function requireActiveAdmin(request: Request): Promise<AdminContext> {
  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    throw new Response(JSON.stringify({ error: "Authentication required." }), {
      status: 401,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const url = Deno.env.get("SUPABASE_URL");
  const secretKey = Deno.env.get("HMS_SUPABASE_SECRET_KEY");
  if (!url || !secretKey) {
    throw new Response(JSON.stringify({ error: "Server configuration is incomplete." }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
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
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const { data: profile, error: profileError } = await adminClient
    .from("staff_profiles")
    .select("id, role, status")
    .eq("id", userData.user.id)
    .maybeSingle();

  if (profileError) {
    throw new Response(JSON.stringify({ error: "Unable to verify staff permissions." }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
  if (!profile || profile.status !== "active" || profile.role !== "admin") {
    throw new Response(JSON.stringify({ error: "An active administrator account is required." }), {
      status: 403,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  return { adminClient, actorId: userData.user.id };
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
      headers: { ...corsHeaders, "Content-Type": "application/json" },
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
  if (typeof value !== "string" || value.trim().length === 0 || value.length > maxLength) {
    throw new Response(JSON.stringify({ error: `Invalid ${field}.` }), {
      status: 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
  return value.trim();
}

export function requiredPassword(body: Record<string, unknown>): string {
  const password = body.password;
  if (typeof password !== "string" || password.length < 8 || password.length > 128 ||
      password.trim().length === 0) {
    throw jsonResponse(400, { error: "Password must contain 8 to 128 characters." });
  }
  return password;
}

export async function handleRequest(
  request: Request,
  action: (context: AdminContext, body: Record<string, unknown>) => Promise<Response>,
): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed." });
  }

  try {
    const context = await requireActiveAdmin(request);
    const body = await readJsonObject(request);
    return await action(context, body);
  } catch (error) {
    if (error instanceof Response) return error;
    return jsonResponse(500, { error: "The staff account operation failed." });
  }
}
