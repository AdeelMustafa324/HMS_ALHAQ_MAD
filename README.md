# Al-Haq HMS

Flutter Hospital Management System using Supabase Auth and Postgres. The root
Flutter app is under `lib/`; the `integrate/` directory contains separate
projects and is not part of this app.

## Requirements and setup

1. Install Flutter and Node.js.
2. From the project root, run `flutter pub get`.
3. Apply the six approved SQL files in `supabase/migrations/` in order using
   the Supabase SQL Editor. See [SQL editor notes](supabase/README_SQL_EDITOR.md).
4. Configure only the public project URL and publishable/anon key for Flutter:

   ```powershell
   flutter run `
     --dart-define=SUPABASE_URL=https://your-project.supabase.co `
     --dart-define=SUPABASE_KEY=your-publishable-key
   ```

   The same defines can be passed to `flutter test` or a Flutter build. The app
   has no embedded Supabase URL or key. Never provide a secret/service-role key
   as a Dart define.

## Initial administrator

The one-time bootstrap script requires `SUPABASE_URL`,
`SUPABASE_SECRET_KEY`, and `HMS_BOOTSTRAP_ADMIN_PASSWORD=admin123` in its process
environment. It creates the confirmed Auth identity `admin@hms.local` and its
`staff_profiles` record with `must_change_password=true`.

```powershell
$env:SUPABASE_URL = 'https://your-project.supabase.co'
$env:SUPABASE_SECRET_KEY = '<secret key supplied through your secure environment>'
$env:HMS_BOOTSTRAP_ADMIN_PASSWORD = 'admin123'
node scripts/bootstrap_admin.mjs
Remove-Item Env:SUPABASE_SECRET_KEY
Remove-Item Env:HMS_BOOTSTRAP_ADMIN_PASSWORD
```

Do not paste secrets into source files, command history, logs, or chat. Sign in
with username `admin` and password `admin123`; the app requires a password change
before opening any workspace.

## Edge Functions and staff accounts

Deploy `create-staff`, `reset-password`, `set-staff-status`, `delete-staff`,
and `change-own-password` to the intended Supabase project. Each staff
management function authorizes the caller as an active administrator; the
password-change function authorizes the active caller and only updates that
caller's own account. The secret is configured as `HMS_SUPABASE_SECRET_KEY`
because the Supabase CLI reserves environment names beginning with
`SUPABASE_`. Never put that key in the Flutter app.

Only an administrator can create staff accounts. Usernames are normalized and
map to hidden Auth email aliases of `<username>@hms.local`. New accounts are
created with confirmed email; reset passwords and first-use passwords require
the user to change the password at sign-in. Passwords are sent only to Auth
through Edge Functions and are not stored in `staff_profiles`.

## Current integration status

Supabase startup, session restoration, role routing, real username/password
authentication, staff account listing/actions, and the forced password-change
flow are implemented in the root app. Staff create/reset/status/delete and
password change depend on the Edge Functions being deployed and configured.
The Admin module uses live repositories for its dashboard, doctors, rooms,
insurance providers, laboratory catalogue, fee schedules, procedure
checklists, audit/print logs, and reports. Other Receptionist, Consultant, and
Laboratory screens still require their planned database-backed CRUD
integration; do not treat their existing preview content as live records.

## Verification checklist

- [ ] Sign in as `admin` / `admin123` and change the password.
- [ ] Create a Receptionist from User & Staff Accounts, then sign in as them.
- [ ] Reset a staff password and require a password change at next sign-in.
- [ ] Disable the Receptionist and verify sign-in is denied; re-enable afterward.
- [ ] Verify a Receptionist cannot read admin-only records or delete an
      insurance claim.
- [ ] For each connected module, add/edit/delete a record and confirm it remains
      after restarting the app.
- [ ] Sign in with each supported role and verify role-specific routing.
- [ ] Run `flutter analyze lib test` and `flutter test` from the project root.
