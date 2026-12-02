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
    const contactPhone = body.contact_phone;
    const departmentId = body.department_id;
    const assignments = body.assignments ?? [];
    if (!/^[a-z0-9._-]{3,40}$/.test(username)) {
      return jsonResponse(400, { error: "Username must be 3–40 lowercase letters, digits, dots, underscores or hyphens." });
    }
    if (password.length < 6) {
      return jsonResponse(400, { error: "Password must contain at least 6 characters." });
    }
    if (![
      "admin",
      "receptionist",
      "consultant",
      "lab",
      "nurse",
      "head_nurse",
      "medical_officer",
    ].includes(role)) {
      return jsonResponse(400, { error: "Unsupported staff role." });
    }
    if (!["active", "disabled"].includes(status)) {
      return jsonResponse(400, { error: "Unsupported staff status." });
    }
    if (
      contactPhone !== undefined &&
      contactPhone !== null &&
      (typeof contactPhone !== "string" || contactPhone.length > 40)
    ) {
      return jsonResponse(400, { error: "Invalid contact_phone." });
    }
    if (
      departmentId !== undefined &&
      departmentId !== null &&
      typeof departmentId !== "string"
    ) {
      return jsonResponse(400, { error: "Invalid department_id." });
    }
    if (!Array.isArray(assignments)) {
      return jsonResponse(400, { error: "Assignments must be an array." });
    }
    if (
      assignments.some((assignment) =>
        assignment === null ||
        typeof assignment !== "object" ||
        Array.isArray(assignment)
      )
    ) {
      return jsonResponse(400, {
        error: "Each clinical assignment must be an object.",
      });
    }
    if (
      assignments.some((assignment) =>
        assignment.shifts !== undefined && !Array.isArray(assignment.shifts)
      )
    ) {
      return jsonResponse(400, { error: "Weekly shifts must be an array." });
    }
    if (
      assignments.some((assignment) =>
        Array.isArray(assignment.shifts) &&
        assignment.shifts.some((shift) =>
          shift === null ||
          typeof shift !== "object" ||
          Array.isArray(shift)
        )
      )
    ) {
      return jsonResponse(400, {
        error: "Each weekly shift must be an object.",
      });
    }
    const clinicalRole = ["nurse", "head_nurse", "medical_officer"].includes(role);
    if (clinicalRole && assignments.length === 0) {
      return jsonResponse(400, {
        error: "At least one valid clinical assignment is required.",
      });
    }
    if (!clinicalRole && assignments.length > 0) {
      return jsonResponse(400, {
        error: "Clinical assignments are only valid for clinical staff roles.",
      });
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
        contact_phone: typeof contactPhone === "string" ? contactPhone.trim() : null,
        department_id: typeof departmentId === "string" ? departmentId : null,
      })
      .select("id, username, full_name, role, status, last_login_at, must_change_password")
      .single();

    if (profileError) {
      const { error: cleanupError } = await adminClient.auth.admin.deleteUser(
        created.user.id,
      );
      if (cleanupError) {
        return jsonResponse(500, {
          error: "Profile creation failed and the new Auth account could not be removed.",
        });
      }
      return jsonResponse(400, { error: profileError.message });
    }
    if (assignments.length > 0) {
      for (const assignment of assignments) {
        const { shifts: requestedShifts = [], ...fields } = assignment;
        const { data: savedAssignment, error: assignmentError } = await adminClient
          .from("clinical_staff_assignments")
          .insert({
            ...fields,
            staff_profile_id: created.user!.id,
            assignment_role: role,
          })
          .select("id")
          .single();
        if (assignmentError || !savedAssignment) {
          const { error: cleanupError } = await adminClient.auth.admin.deleteUser(
            created.user.id,
          );
          if (cleanupError) {
            return jsonResponse(500, {
              error: "Clinical assignments failed and account cleanup failed.",
            });
          }
          return jsonResponse(400, {
            error: assignmentError?.message ??
              "Unable to load the saved assignment.",
          });
        }

        const shifts = requestedShifts.map((shift) => ({
          ...shift,
          assignment_id: savedAssignment.id,
        }));
        if (shifts.length > 0) {
          const { error: shiftError } = await adminClient
            .from("clinical_staff_shifts")
            .insert(shifts);
          if (shiftError) {
            const { error: cleanupError } = await adminClient.auth.admin.deleteUser(
              created.user.id,
            );
            if (cleanupError) {
              return jsonResponse(500, {
                error: "Shift creation failed and account cleanup failed.",
              });
            }
            return jsonResponse(400, { error: shiftError.message });
          }
        }
      }
    }
    if (status === "disabled") {
      const { error: banError } = await adminClient.auth.admin.updateUserById(
        created.user.id,
        {
        ban_duration: "876000h",
        },
      );
      if (banError) {
        const { error: cleanupError } = await adminClient.auth.admin.deleteUser(
          created.user.id,
        );
        if (cleanupError) {
          return jsonResponse(500, {
            error: "Account activation failed and account cleanup failed.",
          });
        }
        return jsonResponse(400, { error: banError.message });
      }
    }
    return jsonResponse(201, { staff: profile });
  })
);
