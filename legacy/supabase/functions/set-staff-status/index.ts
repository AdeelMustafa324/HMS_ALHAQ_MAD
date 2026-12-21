// Enables/disables an account after checking the active administrator caller.
import {
  handleRequest,
  jsonResponse,
  requiredString,
} from "../_shared/admin_auth.ts";

Deno.serve((request) =>
  handleRequest(request, async ({ adminClient, actorId }, body) => {
    const staffId = requiredString(body, "staff_id", 64);
    const status = requiredString(body, "status", 16);
    if (!["active", "disabled"].includes(status)) {
      return jsonResponse(400, { error: "Status must be active or disabled." });
    }
    if (staffId === actorId && status === "disabled") {
      return jsonResponse(400, { error: "You cannot disable your own account." });
    }

    const { data: target, error: targetError } = await adminClient
      .from("staff_profiles")
      .select("id")
      .eq("id", staffId)
      .maybeSingle();
    if (targetError) return jsonResponse(400, { error: targetError.message });
    if (!target) return jsonResponse(404, { error: "Staff account not found." });

    const { error: updateError } = await adminClient
      .from("staff_profiles")
      .update({ status })
      .eq("id", staffId);
    if (updateError) return jsonResponse(400, { error: updateError.message });

    const { error: authError } = await adminClient.auth.admin.updateUserById(staffId, {
      ban_duration: status === "disabled" ? "876000h" : "none",
    });
    if (authError) return jsonResponse(400, { error: authError.message });
    return jsonResponse(200, { success: true });
  })
);
