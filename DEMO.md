# Al-Haq HMS web demonstration

## Disposable preview of revision 126

From the project root, run `npm run care:build` and then `npm run care:serve`. Open [the temporary hospital](http://127.0.0.1:5244/) after the ready message. It uses fictional records in memory and does not open the saved practice database. Stop the server with Ctrl+C before running the automated browser suites.

- **Billing** can resume an invoice, review its lines and request a split. Sign out, choose **Second billing staff**, then open **Billing Approvals** to review it. A different account must decide the request.
- **Doctor** can search Orders by MR and compare the same patient in My Patients. Open **Procedures** to review assigned work.
- **Laboratory verifier** can open Verification and inspect a version before approval. **Relief nurse** can open the handover notification to check both names before accepting care.

The [implementation reports](Documents/findings%20solutions/Done%20work/README.md) describe the local changes and the last deployment. The [connected web build and Android build 3](Documents/findings%20solutions/Done%20work/Deployment-126.md) use revision 126.

## Local practice

Open [HMS Practice](http://127.0.0.1:5238/) and select a role. Log out to switch. The role selector is only available in the dedicated loopback build. Anyone with access to the local server can select any listed role. Use fictional information only. The test numbers are generated and must never be contacted. Hosted account provisioning and password changes are unavailable here.

The starting dataset has 64 fictional patients, 22 staff members, 8 departments, 5 wards, 20 rooms and 55 beds. Dates for scheduled work are relative to the first launch.

| Select | Try this |
|---|---|
| Receptionist | Search Patients for Mariam Khan, then check Visits and Queue or the upcoming appointments. |
| Doctor | Review an active consultation, an admission or a released report. |
| Nurse | Check assigned patients, medication rounds and nursing tasks. |
| Head Nurse | Review the two medical wards, bed allocations and roster. |
| Relief nurse | Open Notes and Handover to review the pending handover. |
| Laboratory | Collect a pending order or open a released PDF in Patient Documents. |
| Laboratory verifier | Verify a result entered by the first lab account. |
| Billing | Compare draft invoices, outstanding balances and receipts. |
| Administrator | Compare occupancy in Ward Summary and review staff and prices. |

The first launch creates a local PGlite database under `.hms-practice/database`. Subsequent launches reuse it, including your edits. **Restarting with the current server applies missing migrations through 126 to the saved copy.** If retaining the earlier version, use the disposable preview above. Before upgrading, stop the saved server and back up the database. Build the matching client with `npm run practice:build`, then start with `npm run practice`. Chrome must be installed for the initial PDF generation. Neither command imports or updates staging. The fictional records and documents are independent from the connected workspace at port 5237.

With the local server running, `npm run test:practice` checks that every workspace page has data, opens a signed PDF for each role with a document page, and exercises each practice login in Chrome. If you have completed or cleared a queue, its page can legitimately be empty.

## Current staging workspace

Open **Documents / itrations / HMS logins** on the provisioning Windows account. Choose the role, then select **Show password** privately. Open [the local application](http://127.0.0.1:5237/) in Chrome. If the server is stopped, launch **Start HMS server** from the same folder and keep its terminal open. The **Open HMS** shortcut points to that local address.

Use synthetic data only. The helper reads the named test accounts from the protected Windows vault. The connected APK and web app share the same staging logins. After a manual password change, use the new credentials. Avoid resetting shared fixtures during automated checks.

| Account in the helper | Workspace and example |
|---|---|
| Administrator | Review staff, doctors, departments, wards and audit records. |
| Receptionist | Find the two demonstration patients by name or MR. Review their visits and tokens. |
| Doctor | Open My Patients and review the signed consultation and clinical timeline. |
| Nurse | Review assigned patients and scheduled doses. The completed journey no longer appears as active work. |
| Head nurse | Review the ward roster, bed status and staffing. |
| Laboratory | Open Released Reports and Patient Documents. |
| Second laboratory verifier | Use the second laboratory login for independent verification. |
| Billing | Review two issued invoices, payment receipts and the remaining advance. |
| Relief nurse | Second nurse for the handover workflow. |

Log out between roles or use separate browser profiles. Tabs in the same profile share a session. The synthetic journey is closed, so an empty active queue is expected. Open a new synthetic visit to demonstrate active work. Print actions require **Open PDF** and the browser print command. Close patient tabs when finished.

### Commands from the project root

```powershell
powershell.exe -NoProfile -File scripts/show_web_login.ps1
npm run build:web
npm run web
```

Rebuilding is optional for an existing release. Only the three public settings from the ignored `.env.flutter` enter the app. The server listens on loopback and serves the compiled client. The Auth, Storage, REST and function requests go to the staging Supabase project. Never serve the repository root.

```powershell
npm run test:staging
npm run test:workspaces
npm run test:web
node scripts/web_draft.mjs
```

The workspace command exports the current Dart catalog for the browser sweep. Automated tests use synthetic role logins on this Windows account. The fixture creation, lifecycle, upload and print scripts require an explicit synthetic flag because they can create records or audit events. Keep the ignored `build/webqa-*.json` checkpoints when replaying the journey. See [verification](docs/VERIFICATION_2026-12-21.md).

## Earlier demo dataset

The following instructions describe a different set of fixtures with the `demo_` prefix. They are preserved for the original optional seed. Skip this section when using the current `hms.` accounts. Do not reapply any migrations to the configured project.

Use only the new isolated test project. The scripts are pinned to its hostname. They never apply migrations or deploy functions.

1. Apply migration 109 after 108 and check its final SELECT. Expose security, hospital, patient, clinical, laboratory, finance and common. Deploy create-staff, reset-password, rename-staff, complete-first-login, set-staff-status, delete-staff and change-own-password with the server secret configured. Have a ready administrator. If setup is pending, complete it using complete-first-login.
2. Use Node 24+, installed npm/Flutter dependencies and Chrome. In ignored .env provide SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY and SUPABASE_SECRET_KEY. Set HMS_DEMO_STAFF_PASSWORD to the shared demo password specified in your request before seeding. Set HMS_DEMO_ADMIN_USERNAME and HMS_DEMO_ADMIN_PASSWORD for an administrator who has completed setup. Use only the matching URL, publishable key and HMS_SCHEMA_VERSION=staff_v2 in .env.flutter.
3. From the project root run `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\demo.ps1`. Answer Y once to seed or N to launch without seeding. Standalone commands are `node scripts/demo_check.mjs` and `node scripts/demo_seed.mjs`. The seed rechecks prerequisites. Checks open and close a sign-in session and never write application records. HTTP 401 verifies the unauthenticated route response only. The 109 session RPC is required. Trigger and policy details remain UNKNOWN through REST.
4. Check the SKIPPED list. After a partial run, fix the reported prerequisites and repeat with the same accounts. Fixed request IDs reuse prior successes. Replaying does not reset workflows you advance during the presentation. The appointment uses the morning after Aster's registration in Karachi. The demo creates no lab reference ranges, results or clinical observations.

Run `node scripts/demo_smoke.mjs` after seeding to verify administrator and staff sign-in, role matching and workspace endpoint access. The workspace checks request zero rows. If the shell URL points elsewhere, demo scripts use the Supabase settings from the matching project files. Verify the project reference in the dashboard before deployment.

## DEMO ONLY

| Role | Username | Password source |
|---|---|---|
| Administrator | admin or configured alias | HMS_DEMO_ADMIN_PASSWORD |
| Receptionist | demo_receptionist | HMS_DEMO_STAFF_PASSWORD |
| Doctor | demo_doctor | HMS_DEMO_STAFF_PASSWORD |
| Nurse | demo_nurse | HMS_DEMO_STAFF_PASSWORD |
| Head nurse | demo_headnurse | HMS_DEMO_STAFF_PASSWORD |
| Laboratory | demo_lab | HMS_DEMO_STAFF_PASSWORD |
| Billing | demo_billing | HMS_DEMO_STAFF_PASSWORD |

Sign out between roles. Use only DEMO rows. The demo uses the same Auth Admin provisioning event as create-staff with setup already complete. Existing accounts without the matching marker are skipped.

## Twelve-minute walkthrough

| Minutes | What to click |
|---|---|
| 0-2 | Admin > Staff and Roles, Departments, Services and Prices, Wards. Show the six demo accounts and two departments. |
| 2-4 | Receptionist > Patients, Appointments, Visits and Queue. Search DEMO and show Aster and Birch waiting. |
| 4-6 | Doctor > My Patients, Orders, Order Items. Show Cedar's admission and signed DEMO Lab Test. |
| 6-7 | Nurse > Assigned Patients. Open Cedar's history and point out the bed allocation. |
| 7-8 | Head nurse > Ward Overview, Ward Nurses, Nurse Assignment. Show the assigned nurse. |
| 8-10 | Laboratory > Pending Orders. Select the DEMO order and show specimen collection without saving. |
| 10-12 | Billing > Invoices, Invoice Lines. Show the draft for Cedar's completed outpatient visit and the consultation charge. Leave it in draft. |
