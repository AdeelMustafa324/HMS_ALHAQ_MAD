// Deletes a staff profile and its Auth identity after admin authorization.
import {
  handleRequest,
  jsonResponse,
  requiredString,
} from "../_shared/admin_auth.ts";

Deno.serve((request) =>
  handleRequest(request, async ({ adminClient, actorId }, body) => {
    const staffId = requiredString(body, "staff_id", 64);
    if (staffId === actorId) {
      return jsonResponse(400, { error: "You cannot delete your own account." });
    }
    const { data: linkedDoctors, error: lookupError } = await adminClient
      .from("doctors")
      .select("id, status")
      .eq("staff_profile_id", staffId);
    if (lookupError) return jsonResponse(400, { error: lookupError.message });

    if (linkedDoctors?.length) {
      const { error: unlinkError } = await adminClient
        .from("doctors")
        .update({ staff_profile_id: null, status: "inactive" })
        .eq("staff_profile_id", staffId);
      if (unlinkError) return jsonResponse(400, { error: unlinkError.message });
    }

    const { error } = await adminClient.auth.admin.deleteUser(staffId);
    if (error) {
      for (const doctor of linkedDoctors ?? []) {
        const { error: restoreError } = await adminClient
          .from("doctors")
          .update({
            staff_profile_id: staffId,
            status: doctor.status,
          })
          .eq("id", doctor.id);
        if (restoreError) {
          return jsonResponse(500, {
            error: "Account deletion failed and the doctor link could not be restored.",
          });
        }
      }
      return jsonResponse(400, { error: error.message });
    }
    return jsonResponse(200, { success: true });
  })
);
