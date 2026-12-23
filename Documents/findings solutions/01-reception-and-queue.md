[All findings](README.md) / [Retest plan](11-retest-plan.md) / [Implementation and tests](Done%20work/01-reception-and-queue.md)

# Reception, appointments and the queue

Reception should be able to find a patient once, confirm arrival and route the correct visit. An emergency can start before doctor assignment. Keep the outstanding assignment visible.

| ID | Priority | Finding |
| --- | --- | --- |
| [U07](#u07) | P1 | Registration does not lead into the selected patient’s visit |
| [F07](#f07) | P1 | Future bookings enter today’s waiting queue |
| [F08](#f08) | P1 | Redirect reopens a no-show without restoring its appointment |
| [F09](#f09) | P1 | The same patient can receive two active tokens |
| [F12](#f12) | P2 | A no-show remains open with no direct close action |
| [F28](#f28) | P1 | Bookings have no recovery path when availability changes |
| [U13](#u13) | P1 | Unassigned emergencies are hard to spot in the queue |

## U07

**Registration does not lead into the selected patient’s visit**

**P1** · Navigation · Receptionist → Patients → Register patient, then Visits and Queue → Start visit

**Issue**

The patient menu provides details and update. The save handler reloads the list and the new visit starts with an empty patient picker. The same pattern separates emergency registration and visit creation.

**Reproduce**

Inspect the patient menu and the post-save handler. Open Start visit from navigation.

**Proposed solution**

Return the newly created patient reference from `register_patient` through `SchemaRepository` and `WorkspaceController`. Offer Start visit and Book appointment on the success panel and patient menu. Pass the patient into the next form and show their name and MR. Limit nursing intake to permitted emergency actions.

**Acceptance test**

Register two patients with similar names. Start a visit from the second record and confirm its MR is selected without another search. Cancel the visit and verify that the patient is still registered only once.

**Evidence** · Screen review

**Source** · [catalog.dart L245–295](../../lib/workspace/catalog.dart#L245-L295), [catalog.dart L1540–1570](../../lib/workspace/catalog.dart#L1540-L1570) · [workspace_shell.dart L879–896](../../lib/workspace/workspace_shell.dart#L879-L896) · [schema_repository.dart L126–152](../../lib/core/repositories/schema_repository.dart#L126-L152)

## F07

**Future bookings enter today’s waiting queue**

**P1** · Scheduling · Receptionist → Appointments → Check in → Visits and Queue

**Issue**

A booking for 25 December was checked in on 23 December and received token 6. The dialog showed only name and MR. A second test succeeded ten days early. The list shows the furthest future booking first.

**Reproduce**

Select a scheduled visit on a later day and press Save. Search the MR in the queue.

**Proposed solution**

Show today’s arrivals first in `appointment_board`, then upcoming slots in ascending order. In the check-in dialog show patient, doctor, service and local time. Validate arrival against server time using the hospital’s approved window. Offer a reasoned exception or rebooking when permitted. Keep walk-ins and emergency intake separate.

**Acceptance test**

Select a booking ten days ahead. Ordinary check-in must leave both booking and token count unchanged. Check an eligible arrival twice with the same request ID and expect one visit. Test both sides of Karachi midnight.

**Evidence** · Local scenarios **Q1** and phone reproduction

**Source** · [catalog.dart L330–367](../../lib/workspace/catalog.dart#L330-L367) · [schema_repository.dart L269–270](../../lib/core/repositories/schema_repository.dart#L269-L270) · [102_workflow_commands.sql L81–102](../../supabase/migrations/102_workflow_commands.sql#L81-L102)

## F08

**Redirect reopens a no-show without restoring its appointment**

**P1** · State mismatch · Receptionist → Visits and Queue → Mark no show → Redirect

**Issue**

The visit was open and waiting under the new doctor. Its booking stayed no show under the original doctor. Ordinary Recall correctly restored checked in.

**Reproduce**

Check in a booked visit, mark it no show and redirect it to another available doctor. Compare Appointments with Visits and Queue.

**Proposed solution**

Use a single transition for the booking and its linked visit. Hide Redirect on a no-show until Recall succeeds. Enforce the same condition in the patient command. Preserve the booked doctor and show the current doctor separately after a redirect.

**Acceptance test**

Direct redirect on a no-show must fail without issuing a token. Recall, then redirect. Confirm a checked-in appointment, one waiting visit, the new doctor’s queue entry and the original booking history.

**Evidence** · Local scenarios **Q2**, **Q12**

**Source** · [catalog.dart L298–321](../../lib/workspace/catalog.dart#L298-L321) · [102_workflow_commands.sql L133–148](../../supabase/migrations/102_workflow_commands.sql#L133-L148)

## F09

**The same patient can receive two active tokens**

**P1** · Duplicate record · Receptionist → Visits and Queue → Start visit

**Issue**

Both submissions succeeded and two waiting rows existed. Replaying the same request is a different case. The staging snapshot contained no matching duplicate.

**Reproduce**

Start two outpatient visits with separate submissions for the same patient, physician and day.

**Proposed solution**

Check for another active ticket for the same MR, doctor and Karachi queue date inside the creation transaction. Apply the guard to both walk-in and appointment arrivals and recheck on recall and redirect. Return the existing ticket with an Open visit action. Preserve separate valid visits and emergency access.

**Acceptance test**

Submit the same patient at two desks using different request IDs. Only one active ticket may remain. Verify the other desk can reopen it. A completed earlier visit must not permanently block a new visit.

**Evidence** · Local scenarios **Q3**

**Source** · [catalog.dart L278–295](../../lib/workspace/catalog.dart#L278-L295) · [102_workflow_commands.sql L81–102](../../supabase/migrations/102_workflow_commands.sql#L81-L102)

## F12

**A no-show remains open with no direct close action**

**P2** · State mismatch · Receptionist → Visits and Queue → Mark no show

**Issue**

The visit stayed open at rank zero. A new ticket was allowed. The command to cancel the old one rejected it as an active consultation. The row offers Recall or Redirect instead.

**Reproduce**

Mark a waiting ticket no show, inspect its active rank and try ending it without first recalling the patient.

**Proposed solution**

Separate no-shows from the working queue. Offer Close no-show with a reason and keep the appointment outcome. Permit Recall only for eligible tickets and define when staff should start a new visit. Do not record a consultation or a fake recall to clear a ticket.

**Acceptance test**

Mark a patient absent, close the ticket and refresh both lists. Check that it no longer ranks as active, history retains the reason and a later arrival follows the agreed return process.

**Evidence** · Local scenarios **Q11** · Database [D11](10-database.md#d11)

**Source** · [catalog.dart L298–328](../../lib/workspace/catalog.dart#L298-L328) · [102_workflow_commands.sql L133–148](../../supabase/migrations/102_workflow_commands.sql#L133-L148) · [103_read_models_and_rpc.sql L6](../../supabase/migrations/103_read_models_and_rpc.sql#L6)

## F28

**Bookings have no recovery path when availability changes**

**P1** · Scheduling · Administrator → Services and Prices or Doctor → My availability → Receptionist → Appointments

**Issue**

An inactive service still checked in. An unavailable doctor blocked check-in and left the booking scheduled. Appointment actions offer cancel and check-in but no reassignment or reschedule. At the staging recheck, 10 of 20 scheduled appointments were past their end time. No direct missed-booking action was available on Appointments.

**Reproduce**

After booking, deactivate the service. In a separate test mark the physician unavailable. Attempt check-in for each.

**Proposed solution**

Before changing a service or doctor’s availability, show affected bookings. Give reception an exception list with Reschedule, Reassign, Cancel and Record missed visit. Recheck service, department, clinician and overlap rules when moving or checking in. Preserve the previous booking if a replacement fails.

**Acceptance test**

Deactivate a booked service and separately mark a doctor unavailable. Each booking must have a visible next step. Simulate a clash during rebooking. No duplicate slot or lost booking is acceptable. Flag expired bookings for review without assuming a no-show.

**Evidence** · Local scenarios **A1**, **A3** · Database [D11](10-database.md#d11)

**Source** · [catalog.dart L330–367](../../lib/workspace/catalog.dart#L330-L367), [catalog.dart L1482–1495](../../lib/workspace/catalog.dart#L1482-L1495) · [102_workflow_commands.sql L70–102](../../supabase/migrations/102_workflow_commands.sql#L70-L102)

## U13

**Unassigned emergencies are hard to spot in the queue**

**P1** · Clinical handoff · Nurse → Emergency Intake → Receptionist → Visits and Queue → Doctor → My Patients

**Issue**

The visit was waiting without a token or doctor. It was absent from the doctor’s board until redirect. Reception’s default columns omit both doctor and department. A missing token alone does not explain what to do.

**Reproduce**

Create an emergency visit with no doctor. Record triage, inspect the queue columns and then redirect to an available doctor.

**Proposed solution**

Add an Unassigned emergencies view to the authorized intake and reception worklists. Show department, urgency, elapsed time and Assign doctor. Update the existing encounter and issue the correct queue token when a doctor is selected. Surface outstanding cases to the responsible team.

**Acceptance test**

Start an emergency without a doctor or payment. Record triage and find the same visit under unassigned work. Assign once and verify it moves to the right doctor with its observations intact.

**Evidence** · Local scenarios **Q9**

**Source** · [catalog.dart L265–277](../../lib/workspace/catalog.dart#L265-L277), [catalog.dart L1540–1569](../../lib/workspace/catalog.dart#L1540-L1569) · [102_workflow_commands.sql L87–102](../../supabase/migrations/102_workflow_commands.sql#L87-L102), [102_workflow_commands.sql L142–148](../../supabase/migrations/102_workflow_commands.sql#L142-L148)

[Back to the index](README.md)
