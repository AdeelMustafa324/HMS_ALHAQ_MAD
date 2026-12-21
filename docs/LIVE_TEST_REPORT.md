# Phase 1 live smoke test

[Live demo recovery guide](LIVE_TEST_SOLUTIONS.md) covers the confirmed CLI and app project mismatch, all seven function routes and the verification sequence.

16 December 2026, Asia/Karachi. **Blocked before seeding.** The two project files agree on project `wcqupnyrowjovqabocrr`. The shell has a different URL. Verify the project reference in the dashboard where setup was completed. No request was sent to the other URL.

| Check | Result | Cause | Fix or file |
|---|---|---|---|
| Initial configuration | FAIL, then PASS | A shell URL overrode the two project files. Initial HTTP 0 lines were skipped requests with no HTTP code or body. | Fixed [demo_check.mjs](../scripts/demo_check.mjs) to require matching pinned project files when the shell points elsewhere. Rechecked live. |
| Public Flutter configuration and four required settings | PASS | Matching project settings in the files | No change required |
| Data API for all seven schemas | FAIL, HTTP 406 PGRST106 | The API lists only public and graphql_public | Verify the target project and save all seven names in Data API Exposed schemas. Preserve existing grants. |
| Migration 109 session RPC | UNKNOWN, HTTP 406 PGRST106 | The security schema is unavailable to REST | Retry after exposure. No evidence requiring migration replay. |
| Migration 109 triggers and policies | UNKNOWN | No catalog SQL executed | Use the existing final read-only verification SELECT in 109 if needed. |
| Five unauthenticated function probes | FAIL, HTTP 404 NOT_FOUND each | Routes unavailable on this project. No handler execution established. | Verify deployment target and deploy the existing handlers if absent. |
| Admin sign-in | FAIL, HTTP 400 invalid_credentials | Default alias sign-in rejected. No override password configured. This response cannot distinguish a changed account from an absent one. | Check the bootstrapped project and set current HMS_DEMO_ADMIN_USERNAME and HMS_DEMO_ADMIN_PASSWORD locally. |
| Admin profile and workspace | BLOCKED | No signed-in session | Retry after sign-in succeeds. |
| Seed | BLOCKED | Preflight failed. HMS_DEMO_STAFF_PASSWORD is also absent. | Set the shared demo credential in ignored .env before seeding. |
| demo_receptionist sign-in, profile, role and workspace | NOT RUN | Seed blocked and no configured credential | Run the smoke check after seeding. |
| demo_doctor sign-in, profile, role and workspace | NOT RUN | Seed blocked and no configured credential | Run the smoke check after seeding. |
| demo_nurse sign-in, profile, role and workspace | NOT RUN | Seed blocked and no configured credential | Run the smoke check after seeding. |
| demo_headnurse sign-in, profile, role and workspace | NOT RUN | Seed blocked and no configured credential | Run the smoke check after seeding. |
| demo_lab sign-in, profile, role and workspace | NOT RUN | Seed blocked and no configured credential | Run the smoke check after seeding. |
| demo_billing sign-in, profile, role and workspace | NOT RUN | Seed blocked and no configured credential | Run the smoke check after seeding. |

## Failure bodies

For schema HEAD probes the body was empty. A matching GET with limit zero returned the JSON below. The RPC, Edge and Auth entries show the original POST responses. Skipped checks received no response.

- HTTP 406 on `/rest/v1/profiles` with schema `security` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: security"}`.
- HTTP 406 on `/rest/v1/departments` with schema `hospital` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: hospital"}`.
- HTTP 406 on `/rest/v1/patients` with schema `patient` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: patient"}`.
- HTTP 406 on `/rest/v1/clinical_notes` with schema `clinical` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: clinical"}`.
- HTTP 406 on `/rest/v1/lab_results` with schema `laboratory` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: laboratory"}`.
- HTTP 406 on `/rest/v1/invoices` with schema `finance` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: finance"}`.
- HTTP 406 on `/rest/v1/notifications` with schema `common` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: common"}`.
- HTTP 406 on `/rest/v1/rpc/live_staff_session` with schema `security` returned `{"code":"PGRST106","details":null,"hint":"Only the following schemas are exposed: public, graphql_public","message":"Invalid schema: security"}`.
- HTTP 404 on `/functions/v1/create-staff` returned `{"code":"NOT_FOUND","message":"Requested function was not found"}`.
- HTTP 404 on `/functions/v1/reset-password` returned `{"code":"NOT_FOUND","message":"Requested function was not found"}`.
- HTTP 404 on `/functions/v1/set-staff-status` returned `{"code":"NOT_FOUND","message":"Requested function was not found"}`.
- HTTP 404 on `/functions/v1/delete-staff` returned `{"code":"NOT_FOUND","message":"Requested function was not found"}`.
- HTTP 404 on `/functions/v1/change-own-password` returned `{"code":"NOT_FOUND","message":"Requested function was not found"}`.
- HTTP 400 on `/auth/v1/token` returned `{"code":"invalid_credentials","message":"Invalid login credentials"}`.

## Retry

Confirm the pinned project first. If this is the intended project, expose security, hospital, patient, clinical, laboratory, finance and common. Verify the Edge secret in that project. If the functions are absent, run `supabase functions deploy --project-ref wcqupnyrowjovqabocrr` from the repository root. This deploys all seven local handlers including the two onboarding functions. Only the five requested routes were probed.

Run each command only when the preceding step succeeds.

```powershell
node scripts/demo_check.mjs
node scripts/demo_seed.mjs
node scripts/demo_smoke.mjs
```

The role checker validates staff aliases, active profiles, roles and endpoint permissions with zero-row requests. It does not certify rendered screens. Its successful path was tested locally with mocked HTTP, including repeat seeding and a rejected charge. No live demo records were created, so no cleanup was needed. No SQL, deployment or commit was performed. No database migration or function code change is justified by the current responses. Phase 2 has not started.
