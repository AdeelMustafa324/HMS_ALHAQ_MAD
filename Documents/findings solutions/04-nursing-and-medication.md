[All findings](README.md) / [Retest plan](11-retest-plan.md) / [Implementation and tests](Done%20work/04-nursing-and-medication.md)

# Nursing tasks and medication records

A change of visit, correction or amendment must leave every affected item in an explainable state. Preserve the original record and make unresolved decisions visible.

| ID | Priority | Finding |
| --- | --- | --- |
| [F02](#f02) | P0 | Admission and discharge leave active tasks off the worklist |
| [F03](#f03) | P0 | An invalidated medication outcome leaves no way to resolve the dose |
| [F13](#f13) | P1 | Amending a nursing order loses the scheduled time |
| [U10](#u10) | P1 | Nursing tasks lose urgency and several queues sort by ID |

## F02

**Admission and discharge leave active tasks off the worklist**

**P0** · Clinical handoff · Doctor → My Patients → Approve admission or Discharge → Nurse → Nursing Tasks and Medication Round

**Issue**

Admission took the task count from one to zero. The original task stayed pending and the inpatient visit received zero orders. Discharge hid both items and left both headers signed.

**Reproduce**

Sign a task during an outpatient visit, then approve admission. Separately, discharge an inpatient with a signed task and a scheduled dose after signing the summary.

**Proposed solution**

Before admission, completion or discharge, load outstanding tasks and scheduled occurrences for the source encounter. Require a recorded stop, completion or handoff decision with an accountable recipient. Link any authorized continuation to the original. Require explicit medication review before establishing a replacement schedule. Keep unresolved transitions visible and prevent partial updates.

**Acceptance test**

Start with one task and one dose. Test conversion and discharge separately. Each item must have a recorded outcome or an authorized successor that the receiving team can see. Simulate a failed transfer and confirm the original queue remains intact with no duplicate occurrence.

**Evidence** · Local scenarios **M2**, **M3**

**Source** · [102_workflow_commands.sql L149–163](../../supabase/migrations/102_workflow_commands.sql#L149-L163) · [103_read_models_and_rpc.sql L14–18](../../supabase/migrations/103_read_models_and_rpc.sql#L14-L18) · [106_completion_workflows.sql L50–58](../../supabase/migrations/106_completion_workflows.sql#L50-L58)

## F03

**An invalidated medication outcome leaves no way to resolve the dose**

**P0** · Correction · Nurse → Medication history → Mark outcome entered in error → Medication Round

**Issue**

Order and item moved from completed to in progress. There were zero available occurrences. A second recording was rejected. History is preserved but no correction task appears.

**Reproduce**

Record one scheduled outcome, mark the record in error with a reason, then reopen the round and attempt a replacement.

**Proposed solution**

Keep the original administration and its correction. When a dose is invalidated, create a linked reconciliation task keyed to the original occurrence. Keep it separate from the list of doses to give. Let an authorized reviewer record what occurred and recompute the item and order from effective outcomes. Preserve the one-outcome constraint and history.

**Acceptance test**

Correct a single held outcome and check that one review task appears. A second administration must stay blocked. Resolve the review once and confirm one effective outcome, consistent header and item states and both historical entries. Retry resolution to check duplication.

**Evidence** · Local scenarios **M1**, **M4**

**Source** · [106_completion_workflows.sql L50–58](../../supabase/migrations/106_completion_workflows.sql#L50-L58), [106_completion_workflows.sql L151–161](../../supabase/migrations/106_completion_workflows.sql#L151-L161) · [108_database_hardening.sql L46](../../supabase/migrations/108_database_hardening.sql#L46), [108_database_hardening.sql L172–178](../../supabase/migrations/108_database_hardening.sql#L172-L178), [108_database_hardening.sql L343–354](../../supabase/migrations/108_database_hardening.sql#L343-L354)

## F13

**Amending a nursing order loses the scheduled time**

**P1** · Scheduling · Doctor → Orders → Amend signed order → Order Items → Nurse → Nursing Tasks

**Issue**

The original had a time. The copied draft and replacement task both had no time. Edit draft item has no time field. Separately, a task due tomorrow could be completed today without explanation.

**Reproduce**

Schedule a task for tomorrow. Amend the order and sign the copied draft. Inspect the schedule in both copies and the nurse worklist.

**Proposed solution**

Include `scheduled_at` when copying a nursing item into an amendment. Expose it when editing a draft and show old and new times in local time at signing. Keep the original active until signing succeeds. Define when an early completion needs a reason and distinguish the planned time from `performed_at`.

**Acceptance test**

Amend only tomorrow’s instructions. The nurse must still see tomorrow’s time. Change the time deliberately and verify the signed replacement appears once. Test cancellation of the draft, early completion and attempts to complete a stopped task.

**Evidence** · Local scenarios **M5**, **M6**

**Source** · [catalog.dart L90–113](../../lib/workspace/catalog.dart#L90-L113), [catalog.dart L559–568](../../lib/workspace/catalog.dart#L559-L568), [catalog.dart L751–764](../../lib/workspace/catalog.dart#L751-L764) · [106_completion_workflows.sql L108–122](../../supabase/migrations/106_completion_workflows.sql#L108-L122) · [102_workflow_commands.sql L233](../../supabase/migrations/102_workflow_commands.sql#L233)

## U10

**Nursing tasks lose urgency and several queues sort by ID**

**P1** · Worklist · Nurse → Nursing Tasks, Laboratory → Pending Orders, Doctor → Orders

**Issue**

The database supplies task priority but the task card omits it. These three lists default to ID order, so sequence does not convey urgency or age. A separate orders screen is needed to find priority.

**Reproduce**

Compare the task view fields with the displayed list and inspect the default record order.

**Proposed solution**

Display the priority already returned by clinical.`nursing_tasks`. Apply the hospital’s agreed ordering for priority, due time and waiting age in both the ordinary list and search. Use the record ID only to break ties. Indicate missing due times separately and keep due medication rounds ordered by occurrence.

**Acceptance test**

Mix routine, urgent and stat items on two pages. Verify approved precedence, consistent search order, stable ties and no duplicate or missed rows when paging an unchanged dataset. Check due times after an amendment.

**Evidence** · Local scenarios **M8**

**Source** · [103_read_models_and_rpc.sql L14–18](../../supabase/migrations/103_read_models_and_rpc.sql#L14-L18), [103_read_models_and_rpc.sql L26](../../supabase/migrations/103_read_models_and_rpc.sql#L26) · [catalog.dart L559–568](../../lib/workspace/catalog.dart#L559-L568), [catalog.dart L655](../../lib/workspace/catalog.dart#L655), [catalog.dart L1690–1699](../../lib/workspace/catalog.dart#L1690-L1699) · [schema_repository.dart L269–296](../../lib/core/repositories/schema_repository.dart#L269-L296)

[Back to the index](README.md)
