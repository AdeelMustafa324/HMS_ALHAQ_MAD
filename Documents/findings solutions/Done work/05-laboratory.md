[Done work](README.md) / [Original findings](../05-laboratory.md)

# 05 · Laboratory orders, verification and review

Deployed to [synthetic staging](Deployment.md) on 23 December 2026. The checks below used fictional records.

| Issue | What staff can do now | Local verification |
| --- | --- | --- |
| [F01](../05-laboratory.md#f01) | A second laboratory user verifies the exact values, flags and test definition shown on screen. If the draft changes, the form reloads and asks the verifier to confirm the updated values. | Changed 246 to 81 while verification was open. The old confirmation left the report in draft with no verifier or release. Checked flag and override changes, a revised definition, missing components, author restrictions and duplicate retries. |
| [F04](../05-laboratory.md#f04) | Follow-up and repeat requests require an eligible doctor and a future due time. The owner can open the request from a notice and accept it. A repeat needs a matching signed order or a reason for closure. | Billing, a missing owner and a doctor who lost access were rejected. Completed a follow-up, linked a repeat for the same patient and test, and confirmed that stopping the linked order reopened the request. |
| [F19](../05-laboratory.md#f19) | Doctors can open reports from **Reviewed** or patient history without a PDF. Each version shows its own values, review and follow-up. | Reopened the original value of 81 and its completed follow-up. The amendment showed 82 and required a new review. A former consultant could no longer open either version. |
| [F20](../05-laboratory.md#f20) | **Recollection required** shows the rejected barcode and reason. A notice opens the correct order. The replacement links back to the rejected specimen. | Retrying a rejection produced one notice. Recollection cleared the marker, preserved the original rejection and left one charge. A second rejection invalidated the old collection form. Rejection after result entry failed. |

## Recheck

All four findings passed local database and Chrome checks. Two PostgreSQL sessions tested both orders of events. An edit invalidated the open review, and a completed verification blocked a waiting edit. Concurrent reviews and acceptance attempts produced one request, one notice and one acceptance.

## Screenshots with fictional records

[Updated draft](Screenshots/result-stale.png) · [Assigned follow-up](Screenshots/result-work.png) · [Link a repeat order](Screenshots/repeat-link.png) · [Report from history](Screenshots/report-reviewed.png) · [Amended report](Screenshots/report-amended.png) · [Recollection](Screenshots/recollection.png)

## Before clinical rollout

Run the [read-only upgrade checks](../../../docs/RESULT_UPGRADE_CHECK.sql) after revision 120. Review previously verified drafts awaiting release and incomplete test definitions. Historical follow-up and repeat decisions appear under **Needs assignment** until a doctor and deadline are recorded. Check **Pending Orders** for earlier rejections. For new rejections, the original collector receives the notice if still eligible. Otherwise it goes to the laboratory user who rejected the specimen.

[Database tests](../../../scripts/test_results.mjs) · [Browser tests](../../../scripts/test_results_web.mjs) · [Two-session tests](../../../scripts/test_care_concurrency.mjs) · [Flutter tests](../../../test/result_workflow_test.dart)
