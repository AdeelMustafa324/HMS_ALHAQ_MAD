// One-time bootstrap for the initial admin Auth user and staff_profiles row.
// Project credentials come from the environment; the one-time password is prompted securely.
import { StringDecoder } from "node:string_decoder";

const supabaseUrl = process.env.SUPABASE_URL;
const secretKey = process.env.SUPABASE_SECRET_KEY;

if (!supabaseUrl || !secretKey) {
  throw new Error(
    "Set SUPABASE_URL and SUPABASE_SECRET_KEY in the process environment.",
  );
}

const password = await readPassword();
if (Array.from(password).length < 8 || Array.from(password).length > 128) {
  throw new Error("Password must contain 8 to 128 characters.");
}

function readPassword() {
  if (
    !process.stdin.isTTY ||
    !process.stdout.isTTY ||
    typeof process.stdin.setRawMode !== "function"
  ) {
    throw new Error("Run this script in an interactive terminal to enter the one-time password.");
  }

  process.stdout.write("One-time initial admin password (8-128 characters): ");
  process.stdin.setRawMode(true);
  process.stdin.resume();

  return new Promise((resolve, reject) => {
    const decoder = new StringDecoder("utf8");
    let value = "";

    const finish = (callback, result) => {
      process.stdin.off("data", onData);
      process.stdin.setRawMode(false);
      process.stdin.pause();
      process.stdout.write("\n");
      callback(result);
    };

    const onData = (chunk) => {
      for (const character of decoder.write(chunk)) {
        if (character === "\u0003") {
          finish(reject, new Error("Password entry cancelled."));
          return;
        }
        if (character === "\r" || character === "\n") {
          finish(resolve, value);
          return;
        }
        if (character === "\u007f" || character === "\b") {
          value = Array.from(value).slice(0, -1).join("");
        } else if (character >= " ") {
          value += character;
        }
      }
    };

    process.stdin.on("data", onData);
  });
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
