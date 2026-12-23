[Done work](README.md) / [Original findings](../06-notifications.md)

# 06 · Notifications and acknowledgment

Deployed to [synthetic staging](Deployment.md) on 23 December 2026. The checks below used fictional records.

| Issue | What staff can do now | Local verification |
| --- | --- | --- |
| [F30](../06-notifications.md#f30) | **Critical pending** stays visible across pages until acknowledgment. Staff can open the alert directly. If refresh fails, the last known count stays on screen with a retry action. Reading a message, acknowledging the alert and reviewing the report are separate actions. | Marked all messages read and returned to My Patients at 320 × 640. The screen showed one critical alert with zero unread. Simulated a failed refresh, retried and acknowledged the alert. The critical count cleared and the report still awaited review. |
| [F16](../06-notifications.md#f16) | A notice identifies the relevant patient or task when access permits. Opening it checks the current assignment and work status. Completed or superseded tasks lose their action. Read receipts remain independent. | Matched two similar admission notices to different visits. A second session allocated a bed and accepted a handover. Reopening each old notice showed the outcome without repeating the action or marking it read. Reassignment hid patient details and prevented use of an older handover. |

## Recheck

Both findings passed local database and Chrome checks. Running escalation twice for the same overdue training alert created one copy. Acknowledgment cleared both critical counts and preserved the unread copy. Recording a review first also left acknowledgment outstanding. Two PostgreSQL sessions confirmed that simultaneous **Mark all read** and **Acknowledge** still left the clinical review open.

The upgrade test covered a former consultant with an outstanding alert. The treating doctor received the warning. The old notice gave no chart access and retained its original read and acknowledgment history.

## Phone screenshots with fictional records

[Zero unread, one critical](Screenshots/critical-pending.png) · [Failed refresh and retry](Screenshots/critical-stale.png) · [Critical alert actions](Screenshots/critical-details.png) · [Bed allocated, still unread](Screenshots/notice-resolved.png) · [Handover from a notice](Screenshots/handover.png)

## Before clinical rollout

Check outstanding critical alerts and older notices using the [read-only upgrade checks](../../../docs/RESULT_UPGRADE_CHECK.sql). Older messages without a unique source have no direct action. Confirm who covers critical results and verify the escalation schedule in the target environment. The local test invoked escalation directly. Physical phones and the installed Android app remain unverified.

[Database tests](../../../scripts/test_results.mjs) · [Browser tests](../../../scripts/test_results_web.mjs) · [Two-session tests](../../../scripts/test_care_concurrency.mjs) · [Flutter tests](../../../test/result_workflow_test.dart)
