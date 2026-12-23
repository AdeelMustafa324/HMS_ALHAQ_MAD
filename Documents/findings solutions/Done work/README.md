[Master index](../README.md) / [Original retest plan](../11-retest-plan.md)

# Implementation report · Files 01–11

**[Staging update on 24 December](Deployment-126.md)** covers migrations 124 through 126, connected web checks and Android build 3.

**[24 December verification against every finding](Verification/README.md)** · 43 of 46 verified locally. F06 needs a client compatibility decision. U04 and U12 need device checks. The database review identified display issues in D08 and D10. The report below records the original implementation.

**23 December 2026 · Local revision 126.** Files 07–09 add 18 findings to the 28 from files 01–06. Files 10 and 11 cover the overlapping database observations and retest evidence. All new checks used fictional data. The [23 December deployment](Deployment.md) covers files 01–06 at revision 123. The connected app, Android package and saved practice database were left unchanged during this pass.

| Report | Findings | Main change |
| --- | ---: | --- |
| [01 · Reception and queue](01-reception-and-queue.md) | 7 | Continue from the correct MR, recover bookings and prevent duplicate tickets. |
| [02 · Clinical visits](02-clinical-visits.md) | 7 | Keep the right patient and visit through triage, orders, signing, consultation and follow-up. |
| [03 · Admissions and beds](03-admissions-and-beds.md) | 4 | Protect one active stay and one bed claim per patient and route nursing assignments to the receiving ward. |
| [04 · Nursing and medication](04-nursing-and-medication.md) | 4 | Resolve unfinished work before closing a visit. Review invalidated dose records separately from medication rounds. |
| [05 · Laboratory](05-laboratory.md) | 4 | Verify the reviewed values, assign follow-up, retrieve report versions and track recollection. |
| [06 · Notifications](06-notifications.md) | 2 | Keep critical warnings visible until acknowledgment and open the correct task with current access. |
| [07 · Billing](07-billing.md) | 8 | Review changed invoices, correct payments, handle split bills and trace service prices and bed days. |
| [08 · Identity and data display](08-identity-and-data-display.md) | 5 | Recheck patient identity, search by name or MR and keep private paths out of document details. |
| [09 · Mobile interface](09-mobile-interface.md) | 5 | Distinguish urgent work, shorten visit cards and clarify verification and handover. |

## Local verification at 126

The [database report](10-database.md) maps all 11 observations to the repeatable checks and remaining owner decisions. The [retest record](11-retest-plan.md) covers the eight original blockers, the older audit runner, current test commands and remaining device and staging work.

To open a disposable copy, run `npm run care:build` and `npm run care:serve` from the project root. Open [the temporary site](http://127.0.0.1:5244/) and choose a fictional staff account. Stop the server before running the browser suites. The saved practice database uses a separate port.

## Earlier verification at 123

- All 81 Flutter tests passed and static analysis found no issues. The [care tests](../../../test/care_workflow_test.dart) and [result tests](../../../test/result_workflow_test.dart) cover forms, navigation and warnings.
- The [care scenarios](../../../scripts/test_care_transitions.mjs) use separate staff roles. All 12 [laboratory and notification test groups](../../../scripts/test_results.mjs) passed, including the upgrade from revision 120 with historical records.
- [Two-session PostgreSQL tests](../../../scripts/test_care_concurrency.mjs) checked competing tickets, admissions and bed claims, edits during verification, simultaneous follow-up requests and alert acknowledgment.
- The [care upgrade tests](../../../scripts/test_care_upgrade.mjs) start at revision 117. The [restore suite](../../../scripts/test_restore.mjs) passed with 41 table counts, 76 policies and 19 catalog checks.
- Chrome tests cover [care workflows](../../../scripts/test_care_web.mjs) and [laboratory and notification workflows](../../../scripts/test_results_web.mjs). All six findings in files 05–06 passed at phone or desktop sizes. The Android update was verified as a package. Physical device testing remains open.

## Other installations

Rehearse only the missing migrations on a restorable copy. Follow the [run order](../../../supabase/RUN_ORDER.md). At revision 117 run the [care checks](../../../docs/CARE_UPGRADE_CHECK.sql) before applying 118–120. At revision 120 run the [laboratory and notification checks](../../../docs/RESULT_UPGRADE_CHECK.sql) before applying [121](../../../supabase/migrations/121_result_verification.sql), [122](../../../supabase/migrations/122_result_followup.sql) and [123](../../../supabase/migrations/123_notification_work.sql). Run the [catalog checks](../../../docs/POST_MIGRATION_CHECK.sql) and retest with the matching Flutter build.

At 123, use the [billing upgrade inventory](../../../docs/BILLING_UPGRADE_CHECK.sql) before rehearsing migrations 124–126. Follow the [run order](../../../supabase/RUN_ORDER.md) and retest with the matching build. Confirm the policy choices with the responsible teams. [F06 · Patient identity](08-identity-and-data-display.md) still needs verification on the intended deployment.
