// Admin-only password reset via Supabase Auth; password values are never logged.
import {
  handleRequest,
  jsonResponse,
  requiredString,
} from "../_shared/admin_auth.ts";

Deno.serve((request) =>
  handleRequest(request, async ({ adminClient }, body) => {
    const staffId = requiredString(body, "staff_id", 64);
    const password = requiredString(body, "password", 256);
    if (password.length < 8) {
      return jsonResponse(400, { error: "Password must contain at least 8 characters." });
    }

    const { error: updateError } = await adminClient.auth.admin.updateUserById(staffId, {
      password,
    });
    if (updateError) return jsonResponse(400, { error: updateError.message });

    const { error: profileError } = await adminClient
      .from("staff_profiles")
      .update({ must_change_password: true })
      .eq("id", staffId);
    if (profileError) return jsonResponse(400, { error: profileError.message });

    return jsonResponse(200, { success: true });
  })
);
