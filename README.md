# Al-Haq HMS

Flutter Hospital Management System using Supabase Auth and Postgres. The root
Flutter app is under `lib/`.

## Requirements and setup

1. Install Flutter and Node.js.
2. From the project root, run `flutter pub get`.
3. Use a disposable test Supabase project only. For a fresh schema, apply
      `supabase/all_migrations.sql` and migrations `007` through `020` in order
      using the SQL Editor. Before applying any audit-fix migration to an existing
      schema, run `guide/11_DIAGNOSTIC_SQL.txt` and review its results first. See
      [SQL editor notes](supabase/README_SQL_EDITOR.md).
4. Configure only the public project URL and publishable/anon key for Flutter:

   Copy `.env.example` to `.env` and replace the example values with your
   Supabase project URL and publishable key. `.env` is ignored by Git. Never
   use a secret/service-role key in the Flutter app.

   ```powershell
   Copy-Item .env.example .env
   flutter run -d chrome --dart-define-from-file=.env
   ```

   In VS Code, select the `Flutter Chrome` launch configuration. For other
   targets, run Flutter with the same `--dart-define-from-file=.env` option.
   The app has no embedded Supabase URL or publishable key.

## Initial administrator

The one-time bootstrap script requires `SUPABASE_URL` and
`SUPABASE_SECRET_KEY` in its process environment. Run it in an interactive
terminal; it prompts for a hidden, one-time password (8-128 characters) and
creates the confirmed Auth identity `admin@hms.local` and its `staff_profiles`
record with `must_change_password=true`.

```powershell
$env:SUPABASE_URL = 'https://your-project.supabase.co'
$env:SUPABASE_SECRET_KEY = '<secret key supplied through your secure environment>'
node scripts/bootstrap_admin.mjs
Remove-Item Env:SUPABASE_SECRET_KEY
```

Do not paste secrets into source files, command history, logs, or chat. Sign in
with username `admin` and the one-time password entered at the prompt; the app
requires a password change before opening any workspace.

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
wards, laboratory catalogue, fee schedules, procedure
checklists, audit/print logs, reports, staff accounts, and clinical staff
assignments. Clinical staff accounts require migration 010 and the updated
`create-staff` Edge Function. Nurse and Head Nurse workspaces support
assignment-scoped inpatient charting: vitals, nursing notes, fluid input/output,
and recording outcomes for active prescribed medications. Head Nurses can
submit medication-change and lab-test requests; Consultants and assigned
Medical Officers review requests, with approved orders written by the database.
Medical Officers need an active linked doctor profile to approve orders.
These workflows require migration 011.
Doctor type/account matching, private CNIC/date-of-birth/licence records and
recurring weekday shifts require migration 012. Licence scans use the private
`doctor-licenses` bucket and are accessible only to Admin accounts. Redeploy
the updated `create-staff` Edge Function after migration 012 to enable weekly
shift creation for new clinical accounts.
Ward capacity setup requires migration 013. Admins can create General wards
with up to 50 beds or Room Wards with up to 10 rooms and one or two beds per
room; bed fees are configured per day. New admissions snapshot the selected
bed's daily fee, and discharging a patient creates an itemized, unpaid invoice
for the inclusive Asia/Karachi calendar days of the stay (minimum one day).

Nurse ward-wide bed ranges and the one-active-Head-Nurse-per-ward rule require
migration 014 after migrations 010-013. The migration does not remove existing
assignments. If it finds more than one active Head Nurse assignment for a ward,
resolve those assignments before applying it. Existing active Nurse assignments
without a range must be updated in Clinical Staff Management before they can be
saved under the new range requirement. If legacy ward-wide Nurse assignments
overlap, temporarily deactivate them, set non-overlapping ranges, then
reactivate them.
To replace a ward's Head Nurse, temporarily deactivate that ward's Nurse
assignments, deactivate the existing Head Nurse assignment, add the replacement,
then reactivate the Nurses with the replacement selected.

Receptionist patient registration/lookup, encounter queues, read-only bed
availability, admissions, billing and print records use live repositories.
Insurance navigation is hidden in Reception and Admin. Reception
can read its own print history after migration 015. Migration 016 registers
patients and visits together and reserves the selected bed for inpatients.
Reception can collect partial payments and record refunds in the Cashier tab.
Admins can map effective fees to lab tests and procedure checklists. Migration 017 lets lab staff work a shared queue
through validated result submission and server-attributed alert acknowledgement.
Consultant encounter,
prescription, lab-order/result, fee/room and document screens are connected to
the database; Laboratory queue, result entry, reports and critical alerts are
also database-backed. None of these integrations replaces end-to-end testing
against a migrated Supabase test project.

## Verification checklist

Run `npm ci` and `npm run test:db` for the disposable database suite.
The runner applies all migrations and runs each SQL regression under
`guide/implement`. It also plans the guide's diagnostic queries against the
migrated catalog. On Node 24 or newer, `npm run test:edge` runs the five
Edge Function handlers with synthetic Supabase responses. Run `flutter test`
and `flutter analyze` for the app.

- [ ] Sign in as `admin` with the one-time bootstrap password and change it.
- [ ] Create a Receptionist from User & Staff Accounts, then sign in as them.
- [ ] Reset a staff password and require a password change at next sign-in.
- [ ] Disable the Receptionist and verify sign-in is denied; re-enable afterward.
- [ ] Verify a Receptionist cannot read admin-only records or delete an
      insurance claim.
- [ ] For each connected module, add/edit/delete a record and confirm it remains
      after restarting the app.
- [ ] Configure wards, room wings, beds and linked Medical Officer doctor
      profiles before testing inpatient workflows.
- [ ] Verify ordinary Nurses cannot create Head Nurse requests or approve
      medication/lab orders; verify Head Nurses can request but not approve.
- [ ] Verify Consultants and assigned Medical Officers can approve/reject
      requests, and approved lab requests appear in the Laboratory queue.
- [ ] Verify nursing fluid entries and medication administration outcomes are
      append-only and visible to authorized clinical staff.
- [ ] Sign in with each supported role and verify role-specific routing.
- [ ] Run `flutter analyze lib test` and `flutter test` from the project root.
