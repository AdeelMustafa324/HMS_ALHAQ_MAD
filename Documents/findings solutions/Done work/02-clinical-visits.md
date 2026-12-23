[Done work](README.md) / [Original findings](../02-clinical-visits.md)

# 02 · Clinical visits, triage and follow-up

Deployed to [synthetic staging](Deployment.md) on 23 December 2026. The checks below used fictional records.

| Issue | What staff can do now | Local verification |
| --- | --- | --- |
| [F05](../02-clinical-visits.md#f05) | Corrections restore the latest valid triage priority. A potential downgrade or missing assessment gets a review flag and urgent sorting. History retains the correction. | Tested red then green, green then red, correction of an older assessment and withdrawal of the only one. |
| [F31](../02-clinical-visits.md#f31) | A reported allergy without detail stays visible to the care team. Assigned staff can add the reaction or review the status. Reception cannot clear a reported allergy. | Verified the warning with an assigned doctor and nurse. Correcting the last active detail marked the history unknown for review until a clinician confirmed it. |
| [U08](../02-clinical-visits.md#u08) | A doctor can start an order from My Patients, add and edit items, set medication schedules and review before signing. Open drafts remain available from Orders. | Created, populated and signed a nursing order in Chrome. Switched between two medication drafts and confirmed separate schedules. Signing without a schedule failed. |
| [F10](../02-clinical-visits.md#f10) | The closing review lists unsigned notes by author and allows the author to review and sign. An ordinary consultation needs a signed note or a recorded documentation exception. | Checked missing and unsigned notes, an audited exception, subsequent billing and a signed amendment after closure. A nurse with an ordinary draft could finish it before reassignment. |
| [F11](../02-clinical-visits.md#f11) | The queue prevents cancellation, no-show and redirect after care starts. Initial assignment of a triaged emergency within its department remains possible. | Tried cancellation after triage, redirect after a signed order, and cancellation of an untouched waiting visit. |
| [F17](../02-clinical-visits.md#f17) | Follow-up completion creates a dated request linked to the original encounter. The doctor can book immediately or leave it for reception. Deferred, declined and outside arrangements remain traceable. | Tested a slot conflict, a successful booking, repeat submission, cancellation recovery, deferral and two external outcomes. |
| [F18](../02-clinical-visits.md#f18) | Signed consult requests have a worklist, optional due time and named recipient. Acceptance, signed reply, decline, reassignment and closure are explicit actions. | Verified that an unrelated progress note leaves the request open, an unrelated doctor cannot see it, and a signed reply reaches the requester. Staff assignment checks follow the current recipient. |

## Recheck

All seven IDs passed the local command or Chrome checks. The browser run included signing the correct draft before closure and sending the dated return request to reception. The upgrade test recovered a historical consult and flagged withdrawn triage.

## Phone screenshots with fictional records

[Visit and draft](Screenshots/draft.png) · [Unfinished note](Screenshots/closure.png)

## Before clinical rollout

A clinical transfer after treatment starts is blocked at reception. The treating team retains responsibility. Consult deadlines are set by the requester. The documentation exception requires a reason and cannot override an unsigned ordinary draft. Confirm the exception policy with clinical leadership.

[Workflow tests](../../../scripts/test_care_transitions.mjs) · [Browser tests](../../../scripts/test_care_web.mjs)
