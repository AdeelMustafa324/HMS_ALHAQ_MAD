# Live demo recovery guide

**Phase 1 is blocked. Confirm the project before deploying, bootstrapping or seeding.** The local Supabase CLI link and the shell URL identify the same project. The demo script and both project configuration files identify a different one. This could explain why completed dashboard work is invisible to the app. It does not establish where the migrations or functions were installed.

The [original smoke report](LIVE_TEST_REPORT.md) contains the original response bodies. This follow-up checked local configuration and sent zero-row REST requests and unauthenticated function requests only to the pinned demo project. No changes were made to either project.

## What the evidence establishes

| Check | Finding | What to do |
|---|---|---|
| Project selection | The CLI link in supabase/.temp/project-ref is a valid project reference matching the host in the shell. Both differ from the hostname in .env, .env.flutter and [demo_check.mjs](../scripts/demo_check.mjs). | Compare the dashboard project reference with the intended test project before any write. The preflight fallback does not change CLI linkage. |
| Data API | All seven application schemas again returned HTTP 406 PGRST106. The response listed only public and graphql_public. | Check exposed schemas on the confirmed project. This result cannot tell whether internal tables exist. |
| Edge Functions | All seven routes returned HTTP 404 NOT_FOUND, including complete-first-login and rename-staff. The first report tested only five. | Check function inventory in the same project. The requests never established that handler code ran. |
| Migration 109 | The previous RPC probe was rejected at schema selection. | Recheck after exposure. Use only the final verification SELECT from 109 for catalog evidence. Do not replay the migration. |
| Administrator | The earlier password sign-in returned HTTP 400 invalid_credentials. Neither a new sign-in nor a password reset was attempted in this review. No admin password override is configured. | Confirm the current alias and credentials. A renamed admin cannot use the original alias. Schema exposure alone will not correct rejected Auth credentials. |
| Staff accounts | HMS_DEMO_STAFF_PASSWORD is absent. The previous seed never ran. | Configure the shared test credential privately before seeding. Existing accounts are reused only when the DEMO marker and profile match. |
| Database differences | Earlier owner-supplied checks found 153 foreign keys against 89 expected. Removing 63 duplicate copies would leave 90. | Keep the [foreign key comparison](FOREIGN_KEY_REVIEW.sql) separate. It cannot resolve a missing HTTP route. Do not run cleanup 001 on the 153-key inventory. |

## Recovery order

1. **Identify the target.** Open the dashboard project used for migration 109, the function deployment and the admin account. Compare its project reference with the demo target `wcqupnyrowjovqabocrr`. Check the project selector in each dashboard tab. Confirm it is the isolated synthetic test project. Do not copy keys between projects.

   If the pinned target is correct, use the PowerShell commands below from the repository root. The first command clears the stale URL for this shell only. The CLI link command changes local project selection. Compare the function inventory before deploying.

   ```powershell
   Remove-Item Env:SUPABASE_URL -ErrorAction SilentlyContinue
   supabase login
   supabase link --project-ref wcqupnyrowjovqabocrr
   supabase functions list --project-ref wcqupnyrowjovqabocrr
   ```

   If the dashboard work belongs to the other project and that is the intended test project, stop before using these pinned commands. Update the project constant in [demo_check.mjs](../scripts/demo_check.mjs), the URLs and matching keys in both ignored files, and the project-specific deployment commands together. Keep the server key exclusively in .env or the server environment. Changing the shell URL alone cannot retarget the script. No requests were sent to that other project.

2. **Restore Data API access.** In the confirmed project's Data API settings, add security, hospital, patient, clinical, laboratory, finance and common to Exposed schemas. Preserve intended existing entries and the HMS grants. If a schema is missing from the dashboard, verify the selected project and migration history. Avoid blanket grants. Recheck until all seven probes return 2xx.

3. **Verify onboarding and deployment.** The final SELECT in [109_staff_onboarding.sql](../supabase/migrations/109_staff_onboarding.sql) should return true, 33 and false. Select only that statement. A negative result needs catalog review before any corrective migration. Confirm HMS_SUPABASE_SECRET_KEY is configured in the selected project's Edge secrets. If functions are missing and the pinned target is confirmed, deploy from the repository root.

   ```powershell
   supabase functions deploy --project-ref wcqupnyrowjovqabocrr
   supabase functions list --project-ref wcqupnyrowjovqabocrr
   ```

   Expect create-staff, reset-password, set-staff-status, delete-staff, change-own-password, complete-first-login and rename-staff. An unauthenticated POST should return 401. That response alone cannot verify an authorized request or the server secret.

4. **Confirm the admin identity.** Check the current alias in Auth and the matching active admin profile. Set HMS_DEMO_ADMIN_USERNAME and HMS_DEMO_ADMIN_PASSWORD privately in the ignored .env if the defaults have changed. Set HMS_DEMO_STAFF_PASSWORD there as well. Keep .env.flutter limited to SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY and HMS_SCHEMA_VERSION=staff_v2. If setup is pending, launch Flutter with the command below and complete first login, then update the admin overrides. Bootstrap only if both the intended admin identity and admin profile are absent. The bootstrap script skips an existing administrator and cannot repair a lost password or an orphaned identity.

   ```powershell
   node --env-file=.env scripts/bootstrap_admin.mjs
   ```

5. **Verify each stage separately.** Run each command only after the previous one passes. A seed exit code of 2 means items were skipped. Review them before presenting. The [PowerShell launcher](../scripts/demo.ps1) continues after a partial seed and does not run the role smoke test, so use these separate commands for acceptance.

   ```powershell
   node scripts/demo_check.mjs
   node scripts/demo_seed.mjs
   node scripts/demo_smoke.mjs
   flutter run -d chrome --dart-define-from-file=.env.flutter
   ```

## Demo acceptance

The preflight checks five function routes. Verify both additional onboarding routes separately. The role smoke test checks sign-in, profile identity and zero-row endpoint access. It cannot show whether RLS returns the intended records. Before presenting, use the [walkthrough](../DEMO.md) to confirm the DEMO queue, assigned inpatient, pending lab order and draft consultation invoice are visible under their respective roles.

No new SQL file is indicated by these responses. The project mismatch is confirmed locally. The location of the completed dashboard work, current admin credentials, installed triggers and actual workspace visibility remain unverified.
