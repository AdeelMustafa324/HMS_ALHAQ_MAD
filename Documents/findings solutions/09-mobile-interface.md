[All findings](README.md) / [Retest plan](11-retest-plan.md)

# Mobile screens, status and actions

Show the patient, current state and next action first. Use the same language on the phone, desktop and printed output. Keep identifiers that staff use, such as the medical record number (MR).

| ID | Priority | Finding |
| --- | --- | --- |
| [U04](#u04) | P1 | Emergency priority and overdue work look like ordinary text |
| [U05](#u05) | P2 | Database status words reach ordinary staff |
| [U06](#u06) | P2 | Pickers wrap raw UTC timestamps into several lines |
| [U09](#u09) | P2 | One visit fills most of a phone screen |
| [U12](#u12) | P2 | High-impact confirmations use the same generic instruction |

## U04

**Emergency priority and overdue work look like ordinary text**

**P1** · Mobile design · Doctor → My Patients, Nurse → Medication Round and Receptionist → Bed Board

**Issue**

Mobile renders plain Priority and Status lines. Overdue and emergency have no distinctive marker. Allergy chips and notification badges still have color. The blue and white theme dominates the rest.

**Reproduce**

Compare a waiting emergency visit, overdue dose and bed status on a 360-pixel phone with desktop status cells.

**Proposed solution**

Use the same status widget on cards and tables. Give urgent and overdue states a visible text label, icon and contrasting color next to the task or visit. Keep allergy and critical indicators distinct. Use blue for normal progress and reserve stronger emphasis for actions needing attention.

**Acceptance test**

At 320 and 360 pixels, compare an emergency and a routine visit, then overdue and future doses. Each pair must remain distinguishable with color disabled, larger text and a screen reader. Check desktop and dark or high-contrast settings where supported.

**Evidence** · Screen review

**Source** · [workspace_shell.dart L474–542](../../lib/workspace/workspace_shell.dart#L474-L542), [workspace_shell.dart L656–679](../../lib/workspace/workspace_shell.dart#L656-L679) · [record_widgets.dart L6–52](../../lib/workspace/record_widgets.dart#L6-L52) · [hms_theme.dart L3–37](../../lib/core/theme/hms_theme.dart#L3-L37)

## U05

**Database status words reach ordinary staff**

**P2** · Technical data · Patient cards, notifications, order and document lists across roles

**Issue**

Underscore codes appeared in 17 phone and 15 desktop page snapshots. Examples include `none_known`, `nursing_task`, `in_progress` and `admission_approved`. These are valid stored codes. The issue is the display layer.

**Reproduce**

Compare the first visible rows across the 71 role pages at each width. Inspect symbols in the staff-facing values.

**Proposed solution**

Centralize user-facing labels for controlled values in cards, tables, details, dialogs and print. For example, show “No known allergies” for `none_known` and “Unknown” for unknown. Keep free text unchanged. Provide a readable fallback for new states while recording the unmapped code for maintainers.

**Acceptance test**

Run a display test over every supported state in the role catalog. Check an unknown future value, a user-entered underscore and clinical abbreviations. Compare phone and desktop and confirm the stored codes have not changed.

**Evidence** · Screen review

**Source** · [workspace_shell.dart L514–542](../../lib/workspace/workspace_shell.dart#L514-L542), [workspace_shell.dart L672–679](../../lib/workspace/workspace_shell.dart#L672-L679), [workspace_shell.dart L998–1028](../../lib/workspace/workspace_shell.dart#L998-L1028) · [record_widgets.dart L6–52](../../lib/workspace/record_widgets.dart#L6-L52)

## U06

**Pickers wrap raw UTC timestamps into several lines**

**P2** · Technical data · Start visit → Choose patient, Create order → Choose visit, Allocate bed → Choose admission

**Issue**

Creation times include T, fractional seconds and +00:00. Patient names wrap around technical metadata. Some visit choices contain an unlabeled token and raw type. The search hint is truncated.

**Reproduce**

Open a picker at 320 × 640 and compare it with the Karachi time shown on ordinary lists.

**Proposed solution**

Build picker subtitles by record type. Show name and MR for people, and department, labeled token and Karachi date for visits. Reuse the date formatter, omit irrelevant creation times and provide enough width for search and selection on phones. Keep timestamps in their current storage format.

**Acceptance test**

Open each picker at 320 × 640 with the keyboard visible. Verify no ISO timestamp or fractional seconds appear, date conversion crosses midnight correctly and the selected MR remains legible after selection.

**Evidence** · Screen review

**Source** · [workflow_form.dart L1513–1577](../../lib/workspace/workflow_form.dart#L1513-L1577) · [workspace_shell.dart L998–1028](../../lib/workspace/workspace_shell.dart#L998-L1028)

## U09

**One visit fills most of a phone screen**

**P2** · Mobile design · Doctor → My Patients and Receptionist → Visits and Queue

**Issue**

The same name appears in the banner, heading and Full Name row. MR, type and token repeat. Inpatients get “Not recorded” for queue fields that do not apply. One complete visit fits before scrolling.

**Reproduce**

Inspect the first card at 360 × 800. Compare a visit with an inpatient admission using the same card.

**Proposed solution**

Render a single `PatientBanner` with name and MR. Put status, priority and the next action directly below it. Show a token only for a queued visit and bed or ward for an admission when available. Move secondary fields to details and keep search and refresh aligned where they fit.

**Acceptance test**

Compare outpatient and inpatient cards at 320, 360 and 390 pixels. The identity must appear once, the primary action must be reachable without horizontal scrolling and inapplicable queue rows must be absent. Repeat with long names and enlarged text.

**Evidence** · Screen review

**Source** · [workspace_shell.dart L411–465](../../lib/workspace/workspace_shell.dart#L411-L465), [workspace_shell.dart L656–679](../../lib/workspace/workspace_shell.dart#L656-L679) · [record_widgets.dart L56–110](../../lib/workspace/record_widgets.dart#L56-L110)

## U12

**High-impact confirmations use the same generic instruction**

**P2** · Mobile design · Laboratory → Verify result, Nurse → Accept handover and shared confirmation form

**Issue**

Both say “This changes its workflow state” and use Confirm. The form does show result values and handover content. The consequence and recipient of the action remain unclear.

**Reproduce**

Compare the final prompts for verification and handover on a 320-pixel phone.

**Proposed solution**

Replace the shared confirmation paragraph with action-specific summaries. Verification should identify patient, test and version and use “Verify version 1”. Handover should identify the patient, outgoing nurse and receiving assignment and use “Accept care”. Keep Cancel accessible and disable a second submission while saving.

**Acceptance test**

Use the same phone to verify a report and accept a handover. Confirm each dialog identifies its consequence before saving. Cancel and confirm separately. Cancellation must change nothing and a double tap must create only one event.

**Evidence** · Screen review

**Source** · [workflow_form.dart L570–579](../../lib/workspace/workflow_form.dart#L570-L579), [workflow_form.dart L657–673](../../lib/workspace/workflow_form.dart#L657-L673)

[Back to the index](README.md)
