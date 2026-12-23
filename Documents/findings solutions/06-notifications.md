[All findings](README.md) / [Retest plan](11-retest-plan.md)

# Notifications and acknowledgment

Reading a message, acknowledging an alert and completing the underlying work are three distinct events. Staff need to see which are still outstanding.

| ID | Priority | Finding |
| --- | --- | --- |
| [F30](#f30) | P0 | The bell clears while a critical result still needs acknowledgment |
| [F16](#f16) | P1 | Alerts do not identify the patient or open the work |

## F30

**The bell clears while a critical result still needs acknowledgment**

**P0** · Notification · Doctor → Notifications → Mark read → My Patients

**Issue**

The summary returned zero unread and one critical pending. The phone bell lost its badge. Opening Notifications still showed a critical item. Acknowledging it cleared that count while review remained separate.

**Reproduce**

Release a deliberately flagged training result, mark all notices read without acknowledging the result and return to the main page.

**Proposed solution**

Read both unread and critical from common.`notification_summary`. Show a persistent labeled critical indicator whenever critical is positive, including when unread is zero. Open the pending alert directly and keep Mark read, Acknowledge and Record review distinct. On refresh failure retain the last known warning with a stale-state message.

**Acceptance test**

Release a flagged fictional report, mark all messages read and change pages. Expect zero unread and one visible critical indicator. Acknowledge it and confirm the critical count resolves while the review remains pending. Repeat on a phone and check escalation copies.

**Evidence** · Local scenarios **L8** and phone reproduction

**Source** · [workspace_shell.dart L167–175](../../lib/workspace/workspace_shell.dart#L167-L175), [workspace_shell.dart L331–340](../../lib/workspace/workspace_shell.dart#L331-L340) · [103_read_models_and_rpc.sql L19–25](../../supabase/migrations/103_read_models_and_rpc.sql#L19-L25) · [102_workflow_commands.sql L390–395](../../supabase/migrations/102_workflow_commands.sql#L390-L395)

## F16

**Alerts do not identify the patient or open the work**

**P1** · Notification · Receptionist and Doctor → Notifications, Nurse → Notes and Handover

**Issue**

The same generic message repeats. Actions are View details, Mark read and Acknowledge. A handover alert stayed unread after acceptance. On staging, 25 of 26 unread admission notices had a corresponding allocation in history.

**Reproduce**

Compare admission or result alerts. Open the menu and complete the related work through its separate page. Recheck notifications.

**Proposed solution**

Link each notice to the triggering event and resolve its current state on open. Show role-appropriate patient or task context and a direct action. When placement or handover is completed or superseded, mark the task resolved without manufacturing a read receipt. Check access again after reassignment.

**Acceptance test**

Create two similar notices for different visits. Verify they lead to the right records. Complete a bed allocation and accept a handover on a second device. Old notices must show current status without repeating the operation or exposing a reassigned patient.

**Evidence** · Local scenarios **H3**, **H5**, **H8**, **L4** · Database [D06](10-database.md#d06)

**Source** · [catalog.dart L909–928](../../lib/workspace/catalog.dart#L909-L928) · [102_workflow_commands.sql L159](../../supabase/migrations/102_workflow_commands.sql#L159), [102_workflow_commands.sql L209–216](../../supabase/migrations/102_workflow_commands.sql#L209-L216), [102_workflow_commands.sql L390–395](../../supabase/migrations/102_workflow_commands.sql#L390-L395) · [103_read_models_and_rpc.sql L19–24](../../supabase/migrations/103_read_models_and_rpc.sql#L19-L24)

[Back to the index](README.md)
