[Implementation report](README.md) / [Previous deployment](Deployment.md) / [Findings verification](Verification/README.md)

# Connected staging update on 24 December 2026

The synthetic staging database, the web app served on port 5237 and Android build 3 use revision 126. Migrations 124, 125 and 126 have been applied. Do not replay them on this project.

## Checks after the migration run

- The catalog contained all 39 application tables and 45 expected views. The 119 baseline foreign key checks found no orphans. Staging retains inherited constraints from the [previous deployment](Deployment.md).
- All 22 active test accounts signed in with named aliases. The 21 linked active staff kept their IDs, roles and department assignments. The one unused billing profile was recreated with its original employee code. Three inactive profiles remain blocked. Login details stay outside the repository.
- Chrome opened all 82 pages for seven roles, including reload and logout checks. The corresponding endpoint and search checks returned zero errors.
- Flutter analysis found no issues and 101 tests passed. The local database suites passed 21 care, 13 laboratory and alert, and 12 billing and identity groups. All 15 concurrency checks and eight Edge Function tests passed.
- Android 1.0.0 build 3 installed on an Android API 37 emulator. A doctor signed in, opened My Patients and signed out. The APK uses the same test signing certificate as build 2. Its SHA-256 digest is `5e9d4516db99996c7e75b46f13ef9a88707361169a855ba7846951239e3a184d`.

The [outstanding findings](Verification/README.md#decisions-before-release) still require follow-up. The emulator run did not cover physical-device acceptance. The local practice database was left unchanged.
