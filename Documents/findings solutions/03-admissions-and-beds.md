[All findings](README.md) / [Retest plan](11-retest-plan.md) / [Implementation and tests](Done%20work/03-admissions-and-beds.md)

# Admissions, beds and ward staffing

Use one current inpatient stay per patient. Show the receiving ward what was requested, where the patient is going and who will take responsibility.

| ID | Priority | Finding |
| --- | --- | --- |
| [F29](#f29) | P0 | One patient can occupy two beds through two admissions |
| [F14](#f14) | P1 | Bed allocation hides the doctor’s request and nurse follow-up |
| [F15](#f15) | P1 | An occupied room and its ward can be deactivated |
| [U11](#u11) | P2 | Bed Board emphasizes the room number over the bed |

## F29

**One patient can occupy two beds through two admissions**

**P0** · Duplicate record · Doctor → My Patients → Approve admission → Receptionist → Admissions and Beds

**Issue**

Both admissions remained active. Both beds became occupied for the same patient. Checks for one bed per encounter and one occupant per bed did not catch this. The additional staging check found zero duplicate patients across 12 active allocations.

**Reproduce**

Use the same MR for two separate visits in sequence. Approve an inpatient stay from each visit without discharging the first. Reserve and occupy a different bed on each admission.

**Proposed solution**

Check the patient before closing the source consultation. Add a unique constraint through a partial index on patient.encounters(`patient_id`) for admitted inpatient stays after checking existing conflicts. During allocation and occupancy, also check for another active reservation or occupancy for that patient, including a previous stay awaiting bed release. Preserve the existing bed and encounter guards. Offer Open current stay or Transfer.

**Acceptance test**

Repeat with two visits for one MR and with simultaneous submissions from two desks. Only one active admission and one active allocation may survive. The rejected attempt must leave its source visit usable. Confirm a completed transfer frees the previous bed.

**Evidence** · Local scenarios **Q14**

**Source** · [102_workflow_commands.sql L105–123](../../supabase/migrations/102_workflow_commands.sql#L105-L123), [102_workflow_commands.sql L154–159](../../supabase/migrations/102_workflow_commands.sql#L154-L159) · [108_database_hardening.sql L116–135](../../supabase/migrations/108_database_hardening.sql#L116-L135)

## F14

**Bed allocation hides the doctor’s request and nurse follow-up**

**P1** · Clinical handoff · Receptionist → Admissions and Beds → Allocate bed → Head Nurse → Nurse Assignment

**Issue**

The picker omitted the requested ward type, urgency and reason. A private placement succeeded without an exception reason. Head Nurse could find the patient manually but received zero new notifications. The staging allocation without a nurse was a reservation. Every occupied bed had a nurse.

**Reproduce**

Approve a general admission, choose it in Allocate bed, reserve a private room and mark occupied. Check assignment and staff notifications.

**Proposed solution**

Add expected ward type, urgency, reason and department to the authorized placement review. Limit clinical detail to the permitted role. Flag mismatched placement for a documented exception. Create receiving-ward assignment work at reservation and refresh it at occupancy and transfer. Agree with ward leadership when escalation is needed.

**Acceptance test**

Request general placement and choose private. Check that an exception is visible and recorded. Confirm unassigned reservations appear separately from occupied beds. Assign an eligible nurse once and test a transfer to another roster.

**Evidence** · Local scenarios **H7** · Database [D07](10-database.md#d07)

**Source** · [catalog.dart L384–415](../../lib/workspace/catalog.dart#L384-L415), [catalog.dart L1605–1626](../../lib/workspace/catalog.dart#L1605-L1626) · [workflow_form.dart L743–746](../../lib/workspace/workflow_form.dart#L743-L746), [workflow_form.dart L1550–1575](../../lib/workspace/workflow_form.dart#L1550-L1575) · [102_workflow_commands.sql L105–123](../../supabase/migrations/102_workflow_commands.sql#L105-L123)

## F15

**An occupied room and its ward can be deactivated**

**P1** · Setup integrity · Administrator → Beds, Rooms and Wards → Edit

**Issue**

The bed change was blocked. Both parent changes succeeded. The allocation remained occupied and the bed was still listed.

**Reproduce**

Try to put an occupied bed into maintenance. Then deactivate its room and ward while the allocation remains open.

**Proposed solution**

Apply the occupied-bed dependency check to room and ward changes in the same transaction as the setup edit. Include reservations. If the hospital needs to stop new bookings, represent that separately from deactivating a location. Keep existing occupants visible and preserve transfer and release actions.

**Acceptance test**

Try to deactivate a room and a ward containing an occupied bed or reservation. Verify all three boards agree and existing patients remain reachable. Release all beds, deactivate the parent and confirm new allocations are blocked.

**Evidence** · Local scenarios **H4**

**Source** · [102_workflow_commands.sql L37–49](../../supabase/migrations/102_workflow_commands.sql#L37-L49) · [108_database_hardening.sql L154–159](../../supabase/migrations/108_database_hardening.sql#L154-L159)

## U11

**Bed Board emphasizes the room number over the bed**

**P2** · Mobile design · Receptionist or Head Nurse → Bed Board

**Issue**

The title is 401 for bed 401C. Vacant beds show “Full Name: Not recorded”. Operational and occupancy fields both read available. Cards from different wards appear together.

**Reproduce**

Compare the bold card heading with the Room Number and Bed Number fields in a multi-bed room.

**Proposed solution**

Use a bed-specific heading such as “Surgical Ward · Bed 401C”. Group by ward and room, label occupancy and maintenance separately, and hide patient fields for empty beds. Offer Allocate from an eligible bed for authorized users. Recheck availability before commit.

**Acceptance test**

Show beds 401A and 401C together on a phone. Staff must distinguish them from the titles alone. Filter by occupancy, then claim the selected bed in another session. Refresh without losing the admission selection.

**Evidence** · Screen review

**Source** · [schema_repository.dart L12–31](../../lib/core/repositories/schema_repository.dart#L12-L31), [schema_repository.dart L296](../../lib/core/repositories/schema_repository.dart#L296) · [catalog.dart L368–384](../../lib/workspace/catalog.dart#L368-L384) · [workspace_shell.dart L644–679](../../lib/workspace/workspace_shell.dart#L644-L679)

[Back to the index](README.md)
