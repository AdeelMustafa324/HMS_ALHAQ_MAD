// One-time bootstrap for the initial admin Auth user and staff_profiles row.
// Credentials are read from the process environment and are never persisted.
const supabaseUrl = process.env.SUPABASE_URL;
const secretKey = process.env.SUPABASE_SECRET_KEY;
const password = process.env.HMS_BOOTSTRAP_ADMIN_PASSWORD;

if (!supabaseUrl || !secretKey || password !== "admin123") {
  throw new Error(
    "Set SUPABASE_URL, SUPABASE_SECRET_KEY, and HMS_BOOTSTRAP_ADMIN_PASSWORD=admin123 in the process environment.",
  );
}

const headers = {
  apikey: secretKey,
  Authorization: `Bearer ${secretKey}`,
  "Content-Type": "application/json",
};

const createResponse = await fetch(`${supabaseUrl}/auth/v1/admin/users`, {
  method: "POST",
  headers,
  body: JSON.stringify({
    email: "admin@hms.local",
    password,
    email_confirm: true,
    user_metadata: { username: "admin" },
  }),
});

if (!createResponse.ok) {
  throw new Error(
    `Admin Auth bootstrap failed with HTTP ${createResponse.status}. The account may already exist.`,
  );
}

const user = await createResponse.json();
if (typeof user.id !== "string") {
  throw new Error("Admin Auth bootstrap returned an invalid user record.");
}

const profileResponse = await fetch(`${supabaseUrl}/rest/v1/staff_profiles`, {
  method: "POST",
  headers: { ...headers, Prefer: "return=minimal" },
  body: JSON.stringify({
    id: user.id,
    username: "admin",
    full_name: "Administrator",
    role: "admin",
    status: "active",
    must_change_password: true,
  }),
});

if (!profileResponse.ok) {
  let profileError = "unknown database error";
  try {
    const responseBody = await profileResponse.json();
    profileError =
      typeof responseBody.message === "string"
        ? responseBody.message
        : typeof responseBody.code === "string"
          ? responseBody.code
          : profileError;
  } catch {
    profileError = "unreadable database error";
  }
  await fetch(`${supabaseUrl}/auth/v1/admin/users/${user.id}`, {
    method: "DELETE",
    headers,
  });
  throw new Error(
    `Admin profile bootstrap failed with HTTP ${profileResponse.status} (${profileError}); the new Auth user was removed.`,
  );
}

console.log("Initial admin account created. Change its password at first sign-in.");
