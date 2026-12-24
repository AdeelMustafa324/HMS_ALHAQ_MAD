# Al-Haq HMS

Flutter hospital management app for the new staff-only database: seven schemas and seven role workspaces. The old implementation is preserved under `legacy/`.

[Revision 127](docs/ROOM_AND_TYPE_REVIEW.md) is installed on synthetic staging and the connected web app. Room numbers are integers from 1 to 9999, unique within each ward. Clinical and invoice quantities now support four decimal places. See the [column checks](docs/ROOM_AND_TYPE_CHECK.sql).

The [24 December staging update](Documents/findings%20solutions/Done%20work/Deployment-126.md) covers database revision 126, the connected web build and Android build 3. The [connected web app](http://127.0.0.1:5237/) runs on this computer and uses the private synthetic Supabase project. Use only fictional data. [Open the demo guide](DEMO.md) for login and restart instructions.

**Revision 126** includes the [billing, identity and mobile changes](Documents/findings%20solutions/Done%20work/README.md) from files 07–09. Keep the connected client paired with its installed database. The new client needs [124–126](supabase/RUN_ORDER.md#124126--identity-procedures-and-billing) for orders, documents and billing.

To try the new version with disposable fictional records, run `npm run care:build`, then `npm run care:serve` and open [the temporary hospital](http://127.0.0.1:5244/). Stopping this server discards its changes. Use `npm run test:billing` for the upgrade and billing checks and `npm run test:workflows:web` for the temporary Chrome suites with the server stopped.

## Test with a populated local hospital

Open [HMS Practice](http://127.0.0.1:5238/) and select a role. Log out to switch roles. The local copy uses fictional patients, staff and test contact numbers. Never enter real patient information, contact these numbers or use practice records for care. [Practice instructions](DEMO.md#local-practice) cover startup, data persistence and sample workflows.

## Run the connected web app

From the project root on the configured Windows account, run `npm run web` if the local server is stopped. In a second terminal, use `powershell.exe -NoProfile -File scripts/show_web_login.ps1` to choose a synthetic role. Each role has its own credential. To rebuild with the public client settings, run `npm run build:web`. The launch scripts leave the global Supabase link unchanged.

## Hospital setup

In Departments, choose Clinical for patient care, Laboratory for lab tests or Support for other units. The ward picker includes active clinical departments only. The service type determines the eligible departments. Each room has a category and a bed capacity of 1 to 50, initially 4. Bed numbers are labels. All beds count toward capacity, including those under maintenance. Move beds before lowering capacity below the current count.

Staging stores room capacity and department type in the shared columns from [115](supabase/migrations/115_hospital_setup.sql). Review inferred department types and earlier browser settings when upgrading an older installation. The database checks capacity when staff add or move beds.

## Input validation

The active forms share [field and workflow checks](lib/workspace/workflow_validation.dart). Incompatible roles are disabled. A rejected edit leaves the previous value intact and prevents saving until the user corrects it or selects **Keep the previous value**. Mobile numbers accept local or international Pakistani formats. Staff employee codes allow up to 32 ASCII letters, digits, dots, slashes, underscores and hyphens, starting with a letter or digit.

Appointments must start in the future. Lab limit checks compare the supplied limits in order. Observation checks enforce numeric structure, the existing positive-value rules and the percentage ceiling for SpO2. They do not assign clinical reference ranges. Document uploads check size, extension and a matching file signature. A matching signature alone cannot establish that a document is safe or intact.

Run `flutter test --no-pub`, `npm run test:edge` and `npm run test:restore` for local checks. After rebuilding and starting the server, run `node scripts/test_web_validation.mjs` to exercise the compiled staff form in Chrome with synthetic responses and no hosted staff writes. Run `npm run test:roles:local` for the other six roles. It opens each page and checks selected workflows using synthetic Chrome responses. The database suite tests the corresponding rules independently.

The handover picker requires [116](supabase/migrations/116_workspace_validation.sql) to identify eligible nurses for the selected admission. Earlier database versions cannot list ward-specific recipients. The picker does not substitute the full staff directory.

## Preview the redesigned workspaces

```powershell
flutter pub get
flutter run -d chrome
```

Choose **Preview workspaces** and switch between Administrator, Receptionist, Doctor, Nurse, Head Nurse, Laboratory and Billing. Preview has no sample patient records and cannot save. Doctor and nurse workflows include patient/allergy context, notes, observations, orders and bedside actions. Nursing Tasks and Allergies now have dedicated pages. Clinical records remain assignment-scoped in the database.

## Completed application features

Implemented app features include: clinical draft autosave/recovery, patient-history timelines, dashboard and ward summaries, server-side search, token/consultation printing, consultation billing, linked order amendments, explicit recurring medication schedules, ward membership, and reasoned lab flag overrides. See [feature workflows](docs/FEATURE_WORKFLOWS.md).

The web build uses packaged CanvasKit and local PDF fonts. The disconnected preview supports layout review. Use the connected build for account management, search, saves, attachments and print authorization.

## Staff login and installation

The designated staging database is at revision 127. The [earlier deployment report](Documents/findings%20solutions/Done%20work/Deployment.md) records the installed changes and existing foreign keys. Do not replay fresh-install SQL or the optional foreign-key cleanup on this project. See [the run order](supabase/RUN_ORDER.md) for a separate installation.

In Data API settings expose security, hospital, patient, clinical, laboratory, finance and common. Keep the migration grants. In Auth settings enable email and password login, disable public signups, require at least eight characters and keep throttling enabled. The temporary credential expires in 72 hours and requires first-login setup.

The seven staff functions are already deployed. The handlers support a dedicated HMS_SUPABASE_SECRET_KEY or the project-provided server credential. Keep both outside Flutter. Bootstrap applies to an empty installation only. Shell environment variables and the default CLI link on this machine can refer to other projects. Always verify a target before using the CLI.

The seven functions are create-staff, reset-password, rename-staff, set-staff-status, delete-staff, complete-first-login and change-own-password. Each verifies the caller in the handler. Deploy all together with supabase/config.toml and the shared helper.

Bootstrap creates an initial admin only if no administrator profile exists. Run it in a private interactive terminal. Copy the generated one-time password immediately and complete first login within 72 hours. Rerunning leaves existing administrators unchanged.

In Staff and Roles, enter the staff details and doctor credentials where applicable. One role is allowed, or receptionist with billing, or nurse with head nurse. The server generates a unique temporary password for every creation and reset. The dialog presents it once. A lost response requires another reset. Reset revokes existing sessions and starts a fresh 72-hour setup window.

Sign in with a username and password. Auth uses a hidden lowercase username@hms.local alias. While setup is pending, application tables are inaccessible. Choose a different unique username of 3 to 30 letters, digits, dots, underscores or hyphens. The names admin, root, system and support are reserved. Confirm a new password distinct from the username, the initial password and the new username followed by 123. Successful setup ends sessions and returns to sign-in. After setup only an administrator may rename the account. Pending accounts must complete setup before a separate rename. Normal password changes use Change password in the workspace. Expired credentials require an administrator reset.

See the [staff checklist](docs/STAFF_STAGING.md) and [recorded outcomes](docs/itrations/10.md).

Copy `.env.example` to an ignored `.env.flutter` and set only:

```dotenv
SUPABASE_URL=https://YOUR-NEW-PROJECT.supabase.co
SUPABASE_PUBLISHABLE_KEY=YOUR-NEW-PUBLISHABLE-KEY
HMS_SCHEMA_VERSION=staff_v2
```

```powershell
flutter run -d chrome --dart-define-from-file=.env.flutter
```

The schema marker prevents an old two-value configuration from silently starting the redesigned app. It does not validate the installed database. The owner-only `.env` contains the server secret. Never pass `.env`, `hms_secrets.env`, or a server secret to Flutter. Use `.env.flutter` for public configuration only. See [the database audit](docs/DATABASE_AUDIT.md) before deployment.

## Local verification

Use the Flutter SDK required by `pubspec.yaml` and Node.js 24 or newer for the Edge Function test runner.

```powershell
npm ci
npm run test:restore
npm run test:edge
npm run test:chrome
flutter analyze
flutter test --no-pub --reporter expanded
flutter build web --release --no-pub
```

The database tests use disposable PGlite storage and a minimal Auth and Storage catalog. Run `npm run test:db` for the full workflow suite, including upgrades, identity, reviewed invoices, corrections and clinical procedures. Edge tests mock network responses. Flutter tests cover role layouts, verification, identity refresh, date validation and stale responses. The [retest record](Documents/findings%20solutions/Done%20work/11-retest-plan.md) lists the current browser, PostgreSQL and print checks.

Real concurrent requests, Supabase Auth/Storage/PostgREST behavior, printing and backups still require staging acceptance. See [the implementation plan](docs/IMPLEMENTATION_PLAN.md) for completed scope and the remaining database/staging acceptance gates.

## Database hardening

The [earlier database fix map](docs/DATABASE_FIXES.md) records the December hardening work. At local revision 126, [schema_contract.json](docs/schema_contract.json) and [SCHEMA_CONSTRAINTS.json](docs/SCHEMA_CONSTRAINTS.json) describe 39 application tables and 119 RESTRICT foreign keys. The [revision 123 deployment](Documents/findings%20solutions/Done%20work/Deployment.md) documents the inherited foreign keys on staging.

Receptionist and Billing may both collect cash. Inpatient encounters are created by a doctor's admission approval on an OPD/emergency visit; reception then reserves and occupies a bed. Bed charges use actual occupancy, one maximum rate per patient per Karachi calendar day, including the discharge day. Reserved time is free. A day's charge becomes invoiceable after Karachi midnight, when its maximum across transfers/readmissions is final; discharge-day settlement can therefore require next-day billing.

The [escalation job](supabase/CRITICAL_ESCALATION_CRON.sql) is active on staging. The [manual acceptance guide](docs/DATABASE_CONCURRENCY.md) also covers load testing and hosted recovery.
