[All findings](README.md) / [Retest plan](11-retest-plan.md) / [Implementation and tests](Done%20work/02-clinical-visits.md)

# Clinical visits, triage and follow-up

Keep the patient and visit visible from the first observation to the closing decision. Each unfinished note, consultation or follow-up needs a visible owner.

| ID | Priority | Finding |
| --- | --- | --- |
| [F05](#f05) | P0 | Voiding a triage entry leaves its priority in the queue |
| [F31](#f31) | P1 | A known allergy can lack any recorded detail |
| [U08](#u08) | P1 | The doctor must reselect a patient across order steps |
| [F10](#f10) | P1 | Completing a visit can lock an unsigned note |
| [F11](#f11) | P1 | Cancellation or redirect can strand work already started |
| [F17](#f17) | P1 | A follow-up disposition creates no trackable next step |
| [F18](#f18) | P1 | Consult requests have no explicit reply and closure path |

## F05

**Voiding a triage entry leaves its priority in the queue**

**P0** · Correction · Nurse → Vitals and Triage → Mark observations entered in error → Receptionist → Visits and Queue

**Issue**

Green was the remaining valid record but the queue still said emergency. Reversing the sequence was more concerning. Correcting green left red as the valid record while the queue still showed routine.

**Reproduce**

Enter green, then red triage on the same open visit. Correct the red entry as entered in error. Read the encounter priority and remaining valid triage.

**Proposed solution**

On `correct_vitals`, lock the visit and reconcile its triage source with the latest valid assessment. Preserve any independent clinician override. Where priority is ambiguous, flag the visit for immediate reassessment under the hospital’s rules. Never silently downgrade priority. Update the board and history in the same transaction.

**Acceptance test**

Run both green-then-red and red-then-green, correcting the newest entry. Confirm the erroneous assessment no longer determines ranking and the surviving red assessment cannot leave a routine queue entry. Test correcting the only assessment and an older entry.

**Evidence** · Local scenarios **Q5**, **Q15**

**Source** · [108_database_hardening.sql L343–354](../../supabase/migrations/108_database_hardening.sql#L343-L354), [108_database_hardening.sql L372–374](../../supabase/migrations/108_database_hardening.sql#L372-L374) · [103_read_models_and_rpc.sql L6](../../supabase/migrations/103_read_models_and_rpc.sql#L6)

## F31

**A known allergy can lack any recorded detail**

**P1** · Data completeness · Receptionist → Patients → Update details → Doctor or Nurse → Allergies

**Issue**

The patient was marked known with zero active detail records. One of four known statuses on staging had this pattern. A reported allergy can be valid before details are obtained, but the status alone does not distinguish it from a documented allergy.

**Reproduce**

Set the allergy status to Known without creating a clinical allergy record. Inspect the banner and the active allergy list.

**Proposed solution**

Keep the allergy warning visible when registration reports an allergy without details. Show “Reported allergy, details pending” and provide an assigned clinician with a review action. Distinguish unknown, no known allergies and a confirmed reaction. Prevent a demographics edit from clearing active clinical details.

**Acceptance test**

Register a known allergy without details. Confirm the warning appears in consultation and nursing views. Add a reaction and verify the pending label resolves. Correct the last detail and require review rather than defaulting to a negative history.

**Evidence** · Local scenarios **Q16** · Database [D10](10-database.md#d10)

**Source** · [catalog.dart L237–242](../../lib/workspace/catalog.dart#L237-L242), [catalog.dart L511–556](../../lib/workspace/catalog.dart#L511-L556) · [102_workflow_commands.sql L63–68](../../supabase/migrations/102_workflow_commands.sql#L63-L68), [102_workflow_commands.sql L181–196](../../supabase/migrations/102_workflow_commands.sql#L181-L196)

## U08

**The doctor must reselect a patient across order steps**

**P1** · Navigation · Doctor → My Patients → Orders → Order Items → Orders

**Issue**

There is no patient-row shortcut to create an order. Starting an order requires a visit selection. Adding items requires a draft selection. The user returns to Orders to sign. Medication schedules are another action.

**Reproduce**

Inspect the patient menu. Open Create order and then the separate Add item and signing actions.

**Proposed solution**

Start Create order directly from the active patient. Return the saved draft reference to the form, then offer Add item, Set schedule where relevant and Review and sign. Pin name, MR and encounter throughout. Keep independent draft lists for resuming interrupted work.

**Acceptance test**

Open visits for two patients. Switch between drafts, recover one after reopening and verify items and schedules remain on the intended visit. Ensure signing is blocked when a required schedule is missing.

**Evidence** · Screen review

**Source** · [catalog.dart L650–778](../../lib/workspace/catalog.dart#L650-L778), [catalog.dart L1414–1469](../../lib/workspace/catalog.dart#L1414-L1469) · [workspace_shell.dart L684–721](../../lib/workspace/workspace_shell.dart#L684-L721), [workspace_shell.dart L879–896](../../lib/workspace/workspace_shell.dart#L879-L896)

## F10

**Completing a visit can lock an unsigned note**

**P1** · Record integrity · Doctor → Notes and Handover → Write note, then My Patients → Complete visit

**Issue**

Completion succeeded. Signing returned “This visit is closed.” A visit with zero notes could be billed. Two of 31 completed non-inpatient visits on staging had no note, neither had an issued invoice.

**Reproduce**

Save an ordinary consultation draft, complete the visit and try to sign. Separately, finish without a note and issue a consultation invoice.

**Proposed solution**

Before completing or converting a visit, list unsigned notes and their authors. Offer sign or return to draft for the author. Provide an audited exception or authorized late-entry path under the documentation policy. Check the same conditions in `complete_visit` and `approve_admission`. Preserve signed amendments.

**Acceptance test**

Try to finish with an ordinary draft and separately with no note. Verify an unresolved draft cannot become permanently unsignable. Test any approved exception, subsequent consultation billing and an amendment to a signed note after closure.

**Evidence** · Local scenarios **Q4**, **Q7** · Database [D04](10-database.md#d04)

**Source** · [catalog.dart L1435–1449](../../lib/workspace/catalog.dart#L1435-L1449) · [102_workflow_commands.sql L149–153](../../supabase/migrations/102_workflow_commands.sql#L149-L153), [102_workflow_commands.sql L177–182](../../supabase/migrations/102_workflow_commands.sql#L177-L182) · [106_completion_workflows.sql L201–209](../../supabase/migrations/106_completion_workflows.sql#L201-L209)

## F11

**Cancellation or redirect can strand work already started**

**P1** · Clinical handoff · Receptionist → Visits and Queue → Cancel visit or Redirect

**Issue**

Cancellation retained recorded triage. Another cancellation left one signed order. An order-only redirect succeeded and the original doctor lost sight of the order. Redirect across departments after vitals was rejected.

**Reproduce**

Record triage while waiting, then cancel. Separately add a signed task before the patient is called. Try cancellation or redirect on a visit containing only the order.

**Proposed solution**

Check observations, notes, orders, allocations and outstanding work together before cancel or redirect. If care has started, offer a documented transfer or correction workflow with an accepting clinician. Keep original authorship and explicitly reassign responsibility for pending work. Reject unsafe changes server-side.

**Acceptance test**

Attempt cancellation after triage, then redirect with only a signed order. Either reject without changing state or show the receiving team and its accepted work. Confirm an untouched waiting ticket can still be cancelled.

**Evidence** · Local scenarios **Q6**, **Q8**, **Q10**, **Q13**

**Source** · [102_workflow_commands.sql L139–148](../../supabase/migrations/102_workflow_commands.sql#L139-L148), [102_workflow_commands.sql L219–233](../../supabase/migrations/102_workflow_commands.sql#L219-L233) · [108_database_hardening.sql L116–124](../../supabase/migrations/108_database_hardening.sql#L116-L124) · [workspace_shell.dart L947–951](../../lib/workspace/workspace_shell.dart#L947-L951)

## F17

**A follow-up disposition creates no trackable next step**

**P1** · Missing workflow · Doctor → My Patients → Complete visit → Follow-up appointments

**Issue**

Completion created zero appointments. All eight staging visits with this disposition had no later booking for that patient in the table. The separate booking page requires a new patient selection. Outside bookings are unknown.

**Reproduce**

Choose Follow up during completion. Check appointments and the work available to Reception. Compare with the separate Book follow-up form.

**Proposed solution**

At completion, offer Book now or Send to reception for a follow-up disposition. Link the source encounter and patient, requested time frame and responsible person. Track booking, deferral, decline or external arrangement. Keep an outstanding request if booking fails.

**Acceptance test**

Complete a visit requiring follow-up. Have reception book the linked request and confirm it leaves the pending list exactly once. Test a failed booking, a decline and an external booking without inventing an internal slot.

**Evidence** · Local scenarios **Q4** · Database [D05](10-database.md#d05)

**Source** · [catalog.dart L1435–1449](../../lib/workspace/catalog.dart#L1435-L1449), [catalog.dart L1498–1525](../../lib/workspace/catalog.dart#L1498-L1525) · [102_workflow_commands.sql L149–153](../../supabase/migrations/102_workflow_commands.sql#L149-L153) · [FEATURE_WORKFLOWS.md L67](../../docs/FEATURE_WORKFLOWS.md#L67)

## F18

**Consult requests have no explicit reply and closure path**

**P1** · Missing workflow · Doctor → Notes and Handover → Consult request

**Issue**

The recipient received a notification and could write a note. The request still had no acceptance time. Only nursing handover has an acceptance action. A progress note does not explicitly answer a request.

**Reproduce**

Sign a request to a second doctor. Have the recipient read it and save a progress note.

**Proposed solution**

Treat a signed `consult_request` as a request with a recipient and status. Offer accept, decline with reason, reply and close. Link the signed reply to the request, notify the requester and handle overdue or reassigned work. Keep the nursing handover command separate.

**Acceptance test**

Send a consult to a second doctor. A free-standing progress note must not close it. Confirm an explicit reply reaches the requester and a decline returns the request for reassignment. Check an unrelated doctor cannot open it.

**Evidence** · Local scenarios **H2**

**Source** · [catalog.dart L168–191](../../lib/workspace/catalog.dart#L168-L191), [catalog.dart L474–516](../../lib/workspace/catalog.dart#L474-L516) · [102_workflow_commands.sql L198–216](../../supabase/migrations/102_workflow_commands.sql#L198-L216) · [FEATURE_WORKFLOWS.md L67](../../docs/FEATURE_WORKFLOWS.md#L67)

[Back to the index](README.md)
