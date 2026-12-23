[All findings](README.md) / [Database review](10-database.md)

# Cross-module retest plan

Use a fresh fictional case for each path. Keep a record of the build, migration set, staff roles and expected state before and after each action. These are proposed acceptance checks. The original audit results provide the baseline.

## 1. Reproduce the release blockers

| Test | Roles and sequence | Required evidence |
| --- | --- | --- |
| [F01](05-laboratory.md#f01) L7 | Lab author edits a draft after the verifier opens it. Verify from the original dialog. | The old confirmation fails. The draft is still editable. Only a new review succeeds. |
| [F02](04-nursing-and-medication.md#f02) M2, M3 | Doctor admits or discharges with open nursing work. Check both source and destination as the nurse. | Every pending item has a recorded disposition or an accepted successor. Rejected transitions leave the original work visible. |
| [F03](04-nursing-and-medication.md#f03) M1, M4 | Nurse corrects a dose outcome. A second authorized user reconciles the record. | One effective outcome, original history retained, no duplicate administration prompt and consistent item and order status. |
| [F04](05-laboratory.md#f04) L1, L2 | Doctor selects an ineligible owner or requests a repeat without an owner. Repeat with a permitted assignee. | Invalid submissions preserve actionable work. A valid submission creates a visible, linked request for the correct person. |
| [F05](02-clinical-visits.md#f05) Q5, Q15 | Nurse corrects the latest triage assessment. Reception checks the queue. Repeat in reverse order. | The board never relies on an invalid entry. The remaining red assessment cannot be hidden by a routine priority. |
| [F06](08-identity-and-data-display.md#f06) Two sessions | Reception updates a fictional patient while the doctor views Orders. Refresh and compare My Patients. | Same MR and corrected name on both pages. Late responses cannot restore the outdated label. |
| [F29](03-admissions-and-beds.md#f29) Q14 | Two desks try to admit the same patient from separate visits and assign different beds. | Only one active admission and one active bed claim. Confirm the rejected request did not close its source visit. |
| [F30](06-notifications.md#f30) L8 | Release a flagged training result. Mark all notices read, navigate away, then acknowledge. | With zero unread, the critical warning stays visible. Acknowledging clears that warning while the review remains outstanding. |

## 2. Exercise the complete workflows

| Path | Retest across roles | Findings |
| --- | --- | --- |
| Appointment to consultation | Register once, book, check in, mark absent, recall and redirect. Compare booking and queue after each transition. | [U07](01-reception-and-queue.md#u07), [F07](01-reception-and-queue.md#f07), [F08](01-reception-and-queue.md#f08), [F09](01-reception-and-queue.md#f09), [F12](01-reception-and-queue.md#f12), [F28](01-reception-and-queue.md#f28) |
| Emergency intake | Start without an assigned doctor, record triage and reported allergy, then assign. Confirm that work reaches the doctor without a second registration. | [U13](01-reception-and-queue.md#u13), [F05](02-clinical-visits.md#f05), [F31](02-clinical-visits.md#f31) |
| Consultation to closure | Save a draft, order work, request another opinion and complete with follow-up. Check signed notes, referrals and ownership before billing. | [F10](02-clinical-visits.md#f10), [F11](02-clinical-visits.md#f11), [F17](02-clinical-visits.md#f17), [F18](02-clinical-visits.md#f18), [U08](02-clinical-visits.md#u08) |
| Admission to discharge | Allocate, assign, amend a timed task, accept handover, transfer, discharge and release. Compare the bed board, task list and notifications after each action. | [F13](04-nursing-and-medication.md#f13), [F14](03-admissions-and-beds.md#f14), [F15](03-admissions-and-beds.md#f15), [F16](06-notifications.md#f16), [F29](03-admissions-and-beds.md#f29), [U10](04-nursing-and-medication.md#u10), [U11](03-admissions-and-beds.md#u11) |
| Lab to clinician | Reject a specimen, recollect, verify independently, release and review. Retrieve the reviewed result from history without relying on a PDF. | [F01](05-laboratory.md#f01), [F04](05-laboratory.md#f04), [F19](05-laboratory.md#f19), [F20](05-laboratory.md#f20), [U02](08-identity-and-data-display.md#u02) |
| Services to settlement | Review configured services, adjust a draft, issue after a tariff change, collect payment, reconcile an advance and test correction. Include same-day discharge and next-day bed charges. | [F21](07-billing.md#f21), [F22](07-billing.md#f22), [F23](07-billing.md#f23), [F24](07-billing.md#f24), [F25](07-billing.md#f25), [F26](07-billing.md#f26), [F27](07-billing.md#f27), [U03](07-billing.md#u03) |
| Identity and settings | Correct a name, delay a lookup, search by MR and name, and verify shared room settings across sessions. | [F06](08-identity-and-data-display.md#f06), [U01](08-identity-and-data-display.md#u01), [U14](08-identity-and-data-display.md#u14), [U15](08-identity-and-data-display.md#u15) |
| Phone and desktop | Use long names, enlarged text and delayed responses. Check search, status labels, actions, confirmations and keyboard visibility at each size. | [U04](09-mobile-interface.md#u04), [U05](09-mobile-interface.md#u05), [U06](09-mobile-interface.md#u06), [U09](09-mobile-interface.md#u09), [U12](09-mobile-interface.md#u12) |

### Preserve the controls that passed

- **H1** — accepting a nursing handover changes the assignment and removes the former nurse’s access where appropriate.
- **H6** — a same-department transfer ends the previous allocation and retains a nurse who belongs to the destination ward.
- **M7** — a stopped nursing task disappears and a stale completion attempt fails.
- **A2** — a PKR 1,700 receipt settles a PKR 1,500 invoice and leaves PKR 200 as an advance.
- **L3 and L4** — recollection preserves specimen history, self-verification fails and release yields one review and one billable line.

## 3. Run the local baseline

From the Flutter project root, with the project’s Node dependencies and Chrome installed, run the original audit runner on its workstation.

```powershell
node "$HOME\Documents\HMS Workflow Audit 2026-12-23\Recheck\Recheck.mjs"
```

The runner creates an in-memory database from the current checkout. Each scenario rolls back and the runner writes a timestamped JSON file beside itself. Compare it with `Local results.json`. A completed run can reproduce defects. Inspect each expected state change. A new guard may stop an old scenario early, so check the persisted state before treating a rejection as a pass.

The runner does not exercise the Flutter UI, physical devices, live role sessions or simultaneous database connections. Repeat timing-sensitive actions with separate sessions in a disposable environment. For device acceptance, include an actual phone, the on-screen keyboard, slow connections, large text and orientation changes. Recheck critical changes through the server commands as well as the UI.

## 4. Implementation decisions and sign-off

| Decision | Suggested reviewers | Affected findings |
| --- | --- | --- |
| Arrival window, no-show closure and return policy | Reception lead and outpatient operations | [F07](01-reception-and-queue.md#f07), [F08](01-reception-and-queue.md#f08), [F12](01-reception-and-queue.md#f12), [F28](01-reception-and-queue.md#f28) |
| Exception handling for notes, triage corrections, medication reconciliation and handoff | Clinical and nursing leads | [F02](04-nursing-and-medication.md#f02), [F03](04-nursing-and-medication.md#f03), [F05](02-clinical-visits.md#f05), [F10](02-clinical-visits.md#f10), [F11](02-clinical-visits.md#f11), [F13](04-nursing-and-medication.md#f13), [F14](03-admissions-and-beds.md#f14) |
| Follow-up eligibility, consult closure, critical escalation and lab definitions | Clinical lead and laboratory lead | [F04](05-laboratory.md#f04), [F17](02-clinical-visits.md#f17), [F18](02-clinical-visits.md#f18), [F30](06-notifications.md#f30), [D08](10-database.md#d08) |
| Tariff event, fee combinations, deposit correction, discharge settlement and procedure scope | Finance and service leads | [F22](07-billing.md#f22), [F23](07-billing.md#f23), [F25](07-billing.md#f25), [F26](07-billing.md#f26), [F27](07-billing.md#f27) |

Keep the existing [command lock and retry behavior](../../supabase/migrations/108_database_hardening.sql#L317-L332), role checks and row-level access rules. Test a duplicate submission, stale screen and unauthorized role for each affected write. A retry of a successful request must return the existing outcome without a second side effect.

Record the issue ID, revision, fixture, roles, expected and observed results, redacted evidence and reviewer. Use **Open**, **In progress**, **Ready for retest** or **Verified**. Do not close a blocker based only on a successful page load.
