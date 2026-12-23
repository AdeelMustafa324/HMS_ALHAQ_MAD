[Done work](README.md) / [Original findings](../04-nursing-and-medication.md)

# 04 · Nursing tasks and medication records

Deployed to [synthetic staging](Deployment.md) on 23 December 2026. The checks below used fictional records.

| Issue | What staff can do now | Local verification |
| --- | --- | --- |
| [F02](../04-nursing-and-medication.md#f02) | Completion, admission and discharge check unsigned orders, nursing work, medication orders and unresolved dose reviews. Staff must complete work or explicitly stop an order with a reason. A nurse can accept unassigned outpatient work in the same department without entering observations. | Tried all three transitions, including a dose outside the 24-hour round. The rejected changes left work visible. Explicit stops allowed the transitions. A second claimant, another department and reception could not accept this work. |
| [F03](../04-nursing-and-medication.md#f03) | An invalidated outcome stays in the original history and creates one review. The assigned doctor verifies the past outcome separately from the medication round. Item and order status are recalculated. | Checked blocked duplicate dosing, wrong-role rejection, a verified replacement, a repeat request and the retained original outcome. |
| [F13](../04-nursing-and-medication.md#f13) | Task amendments keep the original planned time. Editing and signing distinguish previous and replacement times. An early completion requires a reason and keeps a separate actual time. | Copied and edited a task, cancelled an amendment, signed a replacement and tested early and stale completion attempts. |
| [U10](../04-nursing-and-medication.md#u10) | Task, pending lab and order lists show priority and sort by urgency, due time and age. Search uses the same order. The record key only breaks ties. | Compared a 64-task list with two search pages and confirmed no skipped or duplicate tasks. |

## Recheck

All four IDs passed the local checks. The phone layout previously skipped an empty planned time on lab and doctor order cards. Both now say **No time set**. The expanded U10 test compared two search pages with the ordinary list for 66 lab items and their 66 orders, including equal priorities, tied times and missing times. The 64 nursing tasks also retained their order.

## Phone screenshots with fictional records

[Assigned task at 320 px](Screenshots/claimed.png) · [Priority and timing](Screenshots/tasks.png) · [Past outcome review](Screenshots/verifydose.png) · [Nursing history](Screenshots/history.png)

## Before clinical rollout

The implementation does not copy medication schedules across encounters. The doctor must review the original and enter an explicit replacement when needed. Any early completion currently requires a reason. Confirm timing rules, doctor review authority, same-department nursing acceptance and STAT, urgent, routine ordering with the responsible leads.

[Workflow tests](../../../scripts/test_care_transitions.mjs) · [Browser tests](../../../scripts/test_care_web.mjs)
