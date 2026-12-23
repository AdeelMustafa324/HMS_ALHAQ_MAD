[Done work](README.md) / [Original findings](../03-admissions-and-beds.md)

# 03 · Admissions, beds and ward staffing

Deployed to [synthetic staging](Deployment.md) on 23 December 2026. The checks below used fictional records.

| Issue | What staff can do now | Local verification |
| --- | --- | --- |
| [F29](../03-admissions-and-beds.md#f29) | The database protects one admitted inpatient stay per patient. Admission also checks previous bed claims awaiting release. A blocked duplicate leaves the originating consultation open. | Two PostgreSQL connections attempted admission and then competing bed reservations. One stay and one bed claim survived. The second consultation remained open. |
| [F14](../03-admissions-and-beds.md#f14) | Reception sees approved admissions by urgency and approval time. Placement shows the requested category, department and reason. A mismatch requires a separate explanation. Reservation, occupancy and transfer update ward assignment work. | Rejected an unexplained mismatch, recorded a justified placement, tested a transfer to another roster and verified head nurse alerts. A ward without a head nurse raised a setup alert with no patient details. |
| [F15](../03-admissions-and-beds.md#f15) | Rooms and wards cannot be deactivated while a bed is reserved or occupied. | Tested both parent locations at reservation and occupancy. After release, inactive locations disappeared from available choices. |
| [U11](../03-admissions-and-beds.md#u11) | Phone cards lead with ward and bed number. Occupancy, service condition and category are separate. Vacant beds omit patient fields. Reception can start allocation from an available bed. | Checked distinct bed titles, vacancy filters and the selected admission during a competing claim. |

## Recheck

All four IDs passed the local checks. A second ward form could overwrite a nurse chosen after that form opened. [Migration 120](../../../supabase/migrations/120_ward_assignment.sql) compares the previous nurse and checks the stay and ward again. The new regression first reproduced the overwrite, then verified that stale assignments and post-discharge assignments fail. Replaying the original successful request still returns the same assignment.

## Phone screenshots with fictional records

[Awaiting a bed](Screenshots/awaiting.png) · [Bed choices](Screenshots/beds.png) · [Placement exception](Screenshots/exception.png)

## Before clinical rollout

The requested placement category is compared with the room category. The placing staff member records a category exception. Confirm who may authorize exceptions and when to escalate delays in nurse assignment. Existing occupants retain their original allocation history.

[Workflow tests](../../../scripts/test_care_transitions.mjs) · [Browser tests](../../../scripts/test_care_web.mjs) · [Two-session tests](../../../scripts/test_care_concurrency.mjs)
