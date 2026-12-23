[Done work](README.md) / [Original findings](../01-reception-and-queue.md)

# 01 · Reception, appointments and the queue

Deployed to [synthetic staging](Deployment.md) on 23 December 2026. The checks below used fictional records.

| Issue | What staff can do now | Local verification |
| --- | --- | --- |
| [U07](../01-reception-and-queue.md#u07) | After registration, start the visit or book from the saved MR. The patient menu has the same shortcuts. Nurses can start emergency visits only. | Registered two people with the same name, confirmed the second MR at 320 × 640, cancelled the visit and reopened booking without creating another patient. |
| [F07](../01-reception-and-queue.md#f07) | Today's slots appear first in Karachi time. Confirmation includes patient, doctor, service and time. A server check prevents ordinary arrival on another date. | Checked both sides of midnight, a booking ten days ahead and replay of an eligible check-in. |
| [F08](../01-reception-and-queue.md#f08) | Recall restores the linked appointment before redirect. The board distinguishes booked and treating doctors. | Direct redirect failed on a no-show. Recall and redirect retained the original booking and moved the visit. |
| [F09](../01-reception-and-queue.md#f09) | A second active outpatient ticket for the same patient, doctor and day opens the existing visit. The original booking is preserved. | Tested two live local PostgreSQL connections, separate requests, replay, check-in, recall, redirect, a later visit and emergency access. |
| [F12](../01-reception-and-queue.md#f12) | No-shows have a separate filter. Staff can close one with a reason. The visit leaves the active list without a consultation. | Verified closure history and blocked recall after closure. A stale form could not save an observation, note or order against an absent patient. |
| [F28](../01-reception-and-queue.md#f28) | The booking review list flags unavailable staff or services and expired slots. Reception can move the booking, change doctor, cancel or confirm a missed visit. Setup shows affected times. | Rejected invalid check-ins, a conflicting move, an outdated edit and premature missed status. A valid replacement retained the booking ID. |
| [U13](../01-reception-and-queue.md#u13) | Reception and nursing can find unassigned emergencies. Reception assigns the first doctor on the existing visit. The cards show priority, department and waiting time. | Recorded triage, assigned a doctor once and confirmed the token and original nurse remained on the same encounter. |

## Recheck

All seven IDs passed the local command or Chrome checks. Two simultaneous PostgreSQL connections returned one ticket for the same visit. The browser run covered registration at 320 px, an unassigned emergency and recovery of a future appointment.

## Phone screenshots with fictional records

[Registration at 320 px](Screenshots/registered.png) · [Unassigned emergency](Screenshots/queue.png)

## Before clinical rollout

The local rule allows check-in on the booked Karachi calendar date, including later that day. Reception must explicitly confirm a missed slot. Recall is limited to the queue date. A later return needs a new visit. Confirm these rules before rollout.

[Workflow tests](../../../scripts/test_care_transitions.mjs) · [Browser tests](../../../scripts/test_care_web.mjs) · [Two-session tests](../../../scripts/test_care_concurrency.mjs)
