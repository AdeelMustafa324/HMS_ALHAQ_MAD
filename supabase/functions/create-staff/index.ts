// Admin-only account creation; credentials are sent to Auth and never stored in profiles.
import {
  handleRequest,
  jsonResponse,
  requiredString,
} from "../_shared/admin_auth.ts";

Deno.serve((request) =>
  handleRequest(request, async ({ adminClient }, body) => {
    const username = requiredString(body, "username", 40).toLowerCase();
    const fullName = requiredString(body, "full_name", 160);
    const password = requiredString(body, "password", 256);
    const role = requiredString(body, "role", 32);
    const status = requiredString(body, "status", 16);
    if (!/^[a-z0-9._-]{3,40}$/.test(username)) {
      return jsonResponse(400, { error: "Username must be 3–40 lowercase letters, digits, dots, underscores or hyphens." });
    }
    if (password.length < 6) {
      return jsonResponse(400, { error: "Password must contain at least 6 characters." });
    }
    if (!["admin", "receptionist", "consultant", "lab"].includes(role)) {
      return jsonResponse(400, { error: "Unsupported staff role." });
    }
    if (!["active", "disabled"].includes(status)) {
      return jsonResponse(400, { error: "Unsupported staff status." });
    }

    const email = `${username}@hms.local`;
    const { data: created, error: createError } = await adminClient.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
    });
    if (createError || !created.user) {
      return jsonResponse(400, { error: createError?.message ?? "Unable to create Auth account." });
    }

    const { data: profile, error: profileError } = await adminClient
      .from("staff_profiles")
      .insert({
        id: created.user.id,
        username,
        full_name: fullName,
        role,
        status,
        must_change_password: true,
      })
      .select("id, username, full_name, role, status, last_login_at, must_change_password")
      .single();

    if (profileError) {
      await adminClient.auth.admin.deleteUser(created.user.id);
      return jsonResponse(400, { error: profileError.message });
    }
    if (status === "disabled") {
      await adminClient.auth.admin.updateUserById(created.user.id, {
        ban_duration: "876000h",
      });
    }
    return jsonResponse(201, { staff: profile });
  })
);
