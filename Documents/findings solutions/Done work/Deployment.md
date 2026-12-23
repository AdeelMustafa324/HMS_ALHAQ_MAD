[Done work](README.md) / [Original audit](../README.md)

# Files 01–06 · Staging deployment

**23 December 2026, 20:37 Karachi time.** The connected HMS app uses Supabase project `wcqupnyrowjovqabocrr` at revision **123**. This release covers the [28 findings in files 01–06](README.md). Use fictional records only.

| Target | Result |
| --- | --- |
| Supabase | Verified revision 117 before applying 118–123 in one transaction. All six revisions were present on a separate read afterward. The CLI's default link points elsewhere and was left unchanged. |
| [Connected web app](http://127.0.0.1:5237/) | Replaced the web build on the existing loopback server. The served JavaScript matched the release byte for byte. Reload any tab opened before deployment. |
| Android | Updated `Al-Haq HMS.apk` on the Desktop to 1.0.0, build 2. Verified APK v2 signing, the previous signing certificate, package ID and staging settings for all three architectures. It uses the project's debug signing key. No phone installation or device test was performed. |
| [Local practice](http://127.0.0.1:5238/) | Separate practice server and stored records left unchanged. |

## Checks after deployment

| Check | Result |
| --- | --- |
| [Chrome](../../../scripts/web_roles.mjs) | All 78 pages opened across seven roles. Login, reload, logout and a second reload passed. A network timeout affected Nurse, Head Nurse and Laboratory on the first pass. All three passed on retry. |
| [Connected API](../../../scripts/check_workspaces.mjs) | All 114 role and endpoint combinations passed both list and search checks. The [service check](../../../scripts/demo_check.mjs) passed for all seven application schemas, staff functions and administrator sign-in after retrying a connection timeout. |
| [Staging checks](../../../docs/WEB_STAGING_CHECK.sql) | 13 of 13 passed, including 37 tables with row-level security, 37 restrictive staff policies, 34 workspace views and the active escalation job. The last ten observed job runs succeeded. |
| [Catalog comparison](../../../docs/POST_MIGRATION_CHECK.sql) | 17 of 19 matched a fresh installation. Both differences are inherited foreign keys. [Comparison](../../../docs/FOREIGN_KEY_REVIEW.sql) found all 110 expected keys plus 64 additional constraints. All 111 distinct relationships have a validated RESTRICT rule, including those with 13 additional NO ACTION rules. No keys were removed. [Orphan checks](../../../docs/DATABASE_ORPHAN_CHECK.sql) found zero missing references across the 110 baseline keys. |
| Laboratory and alerts | The verifier saw 12 reports. The doctor saw five authorized released reports and no draft or unreleased verification. All four sampled accounts had matching notification lists and counts. The demo receptionist saw 14 completed bed placements with no repeat action. Thirteen remained unread. |

Hosted checks used existing synthetic accounts and read-only workflow checks. Write scenarios, concurrent edits and failure cases ran in disposable databases. The [release evidence](Deployment-evidence.json) records the aggregate checks, migration hashes and client hashes.

## Data and recovery

The first restore rehearsal exposed a different column order in two clinical views. [Migration 119](../../../supabase/migrations/119_care_worklists.sql) now preserves the order of the original 15 item fields. The [upgrade regression](../../../scripts/test_care_upgrade.mjs) exercises the older layout. The fresh-install tests cover the other layout.

All 1,789 original application rows matched before and after the upgrade when comparing their original fields. The transaction added 13 audit entries. It preserved 70 patients, 25 staff profiles, eight older follow-up dispositions without a structured request, and three verified reports awaiting release. No appointment dates were inferred and no reports were released.

The recovery folder is `%LOCALAPPDATA%\AlHaqHMS\wcqupnyrowjovqabocrr\release-01-06-20261223`. It holds the previous web build and APK, SQL files and Windows-protected application snapshots. The restore test matched all 33 original tables and 1,719 schema entries. Supabase listed no physical backup. The local snapshot covers the seven HMS schemas and excludes hosted Auth credentials, sessions and Storage files. Use the saved restore instructions on the same Windows account.

Before clinical use, review the three pending reports, the historical follow-up decisions and each workflow's policy notes. The [patient identity finding](../08-identity-and-data-display.md#f06) is outside this release.
