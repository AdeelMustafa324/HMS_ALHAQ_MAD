[All findings](README.md) / [Retest plan](11-retest-plan.md)

# Laboratory orders, verification and review

The verifier must confirm the version they saw. The ordering clinician must be able to retrieve that report later and see who is responsible for any further work.

| ID | Priority | Finding |
| --- | --- | --- |
| [F01](#f01) | P0 | A changed result can be verified without being seen |
| [F04](#f04) | P0 | Result follow-up disappears without reaching an eligible owner |
| [F19](#f19) | P1 | Reviewed results are hard to retrieve without an attachment |
| [F20](#f20) | P2 | Recollection depends on noticing the returned order |

## F01

**A changed result can be verified without being seen**

**P0** · Record integrity · Laboratory → Verification → Verify result

**Issue**

The phone still displayed 246. The server verified 81 and returned success. A separate database run also accepted an unseen change. This was a sequential edit between review and confirmation.

**Reproduce**

Open a draft as the second lab user. Leave the review open. Have the author edit its value in Result Values, then confirm the original review.

**Proposed solution**

Read the complete review payload and a revision together. Increment that revision whenever a component, flag, override or test definition changes. Carry the reviewed revision from `_loadReview` into `_save`. In `verify_result` compare it under the same result lock used by edits. Reject missing or stale revisions and reload for explicit confirmation. Keep the existing separation of author and verifier.

**Acceptance test**

Open the value 246 as verifier and change it to 81 as author. The old confirmation must leave the result in draft with no verifier or release event. Reopen, inspect 81 and confirm once. Repeat with a flag-only change, an override and a duplicate retry.

**Evidence** · Local scenarios **L7** and phone reproduction · Database [D08](10-database.md#d08)

**Source** · [workflow_form.dart L293–325](../../lib/workspace/workflow_form.dart#L293-L325), [workflow_form.dart L538–567](../../lib/workspace/workflow_form.dart#L538-L567), [workflow_form.dart L1263–1287](../../lib/workspace/workflow_form.dart#L1263-L1287) · [102_workflow_commands.sql L279–299](../../supabase/migrations/102_workflow_commands.sql#L279-L299)

## F04

**Result follow-up disappears without reaching an eligible owner**

**P0** · Clinical handoff · Doctor → Results to Review → Record review → Follow-up owner

**Issue**

Billing was accepted, received no notification and could see no review. Both reports left the doctor’s review queue. Repeat test produced zero new orders and no owner. The picker shows names without roles.

**Reproduce**

Choose Follow up and assign an active billing employee. In a separate run, choose Repeat test without an owner.

**Proposed solution**

Limit the owner picker to eligible people who can act on that encounter. Repeat the check at save. For follow-up or repeat testing, save the decision and a linked work item with owner, due state and notification atomically. Keep repeat requests pending until a clinician links an authorized order or closes the request with a reason.

**Acceptance test**

Try an unrelated billing employee, no owner and a person whose access changed while the form was open. Each invalid attempt must leave the result actionable. Confirm a valid owner can receive, accept and complete the request without duplicate tasks.

**Evidence** · Local scenarios **L1**, **L2**

**Source** · [catalog.dart L862–889](../../lib/workspace/catalog.dart#L862-L889) · [workflow_form.dart L727–763](../../lib/workspace/workflow_form.dart#L727-L763) · [102_workflow_commands.sql L392–395](../../supabase/migrations/102_workflow_commands.sql#L392-L395) · [103_read_models_and_rpc.sql L29](../../supabase/migrations/103_read_models_and_rpc.sql#L29) · [108_database_hardening.sql L365–368](../../supabase/migrations/108_database_hardening.sql#L365-L368)

## F19

**Reviewed results are hard to retrieve without an attachment**

**P1** · Record access · Doctor → Results to Review → Record review → Patient history

**Issue**

The report left the review list. The timeline only said “Released report.” The value remained readable in the database. The list offers no reviewed tab and the timeline has no result action. An attached PDF is a separate route.

**Reproduce**

Review a result and return to the same patient’s timeline. Check for a component-level report action.

**Proposed solution**

Offer a Reviewed tab and an Open report action on result events in the timeline. Load the authorized result version and component values by report reference, with reviewer, action, amendment history and outstanding follow-up. Show an attached PDF as an optional document. Recheck clinical access on open.

**Acceptance test**

Review a report with no attachment and find it again from history. Compare values with the reviewed version. Release an amendment, confirm the new version needs review and verify revoked users cannot open either report.

**Evidence** · Local scenarios **L6** · Database [D03](10-database.md#d03), [D08](10-database.md#d08)

**Source** · [catalog.dart L862–890](../../lib/workspace/catalog.dart#L862-L890) · [history_dashboard.dart L87–127](../../lib/workspace/history_dashboard.dart#L87-L127) · [103_read_models_and_rpc.sql L28–29](../../supabase/migrations/103_read_models_and_rpc.sql#L28-L29) · [108_database_hardening.sql L475–477](../../supabase/migrations/108_database_hardening.sql#L475-L477)

## F20

**Recollection depends on noticing the returned order**

**P2** · Notification · Laboratory → Specimens → Reject → Pending Orders

**Issue**

The original was preserved as rejected and replacement collection succeeded. The order reappeared with no new notification. Its list columns have no rejection reason or recollection marker.

**Reproduce**

Reject a collected specimen with a reason, check messages and the pending list, then collect a replacement.

**Proposed solution**

Keep the existing rejection history and requeue behavior. Add a Recollection required marker and authorized rejection reason to pending orders. Notify the responsible collector once and associate the replacement barcode with the original order. Resolve the request on successful recollection.

**Acceptance test**

Reject a specimen and check one visible request and one notification. Collect its replacement and confirm the original stays rejected, the marker clears and no extra charge appears. Verify rejection remains blocked after a result exists.

**Evidence** · Local scenarios **L3**, **L5**

**Source** · [catalog.dart L1689–1708](../../lib/workspace/catalog.dart#L1689-L1708), [catalog.dart L1714–1740](../../lib/workspace/catalog.dart#L1714-L1740) · [102_workflow_commands.sql L255–266](../../supabase/migrations/102_workflow_commands.sql#L255-L266)

[Back to the index](README.md)
