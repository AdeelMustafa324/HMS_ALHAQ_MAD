[All findings](README.md) / [Retest plan](11-retest-plan.md)

# Patient identity, search and technical data

Use the same authorized identity fields for lists, search, pickers and dialogs. A delayed lookup must never turn an internal key into a patient label.

| ID | Priority | Finding |
| --- | --- | --- |
| [F06](#f06) | P0 | Orders keep an old patient name after a correction |
| [U01](#u01) | P1 | Patient keys flash while the screen waits for names |
| [U14](#u14) | P1 | Searching by a displayed patient name misses the record |
| [U02](#u02) | P1 | Document details expose storage paths and internal keys |
| [U15](#u15) | P2 | Room setup incorrectly says capacity is stored in the browser |

## F06

**Orders keep an old patient name after a correction**

**P0** · Record integrity · Receptionist → Patients → Update details, then Doctor → Orders and My Patients

**Issue**

Orders kept the old name and sent zero encounter lookups on refresh. My Patients and the saved row showed the new name. Orders also lacked an MR on its list. The test restored the fictional name.

**Reproduce**

Load Orders. In a second local session correct the first patient’s name. Press Refresh records in the doctor session and find that MR in My Patients.

**Proposed solution**

Include authorized patient name and MR in the orders read model. Refresh these labels with the corresponding rows and invalidate cached entries on refresh, role change or patient correction. Ignore late responses from previous loads. Revalidate the selected visit before saving an order.

**Acceptance test**

With Orders open, correct the patient in a second session. Refresh and compare the same MR in Orders, My Patients and the signing dialog. Force a delayed old response and confirm it cannot overwrite the corrected name.

**Evidence** · Two-session browser test

**Source** · [workspace_controller.dart L18](../../lib/workspace/workspace_controller.dart#L18), [workspace_controller.dart L41–76](../../lib/workspace/workspace_controller.dart#L41-L76), [workspace_controller.dart L117–123](../../lib/workspace/workspace_controller.dart#L117-L123) · [catalog.dart L650–655](../../lib/workspace/catalog.dart#L650-L655)

## U01

**Patient keys flash while the screen waits for names**

**P1** · Technical data · Doctor → Orders, also the shared reference renderer

**Issue**

Full UUIDs appeared in the Encounter field, then names replaced them. Eight separate lookups ran. The normal settled page sample had no bare UUID matches. This is reproducible under latency.

**Reproduce**

Load Orders with a 3.6-second delay on patient-name lookups. Compare the same cards before and after the lookups return.

**Proposed solution**

In `WorkspaceController`.display, distinguish reference fields from text. While resolving references show a short loading label. When missing or denied show an unavailable state with a safe retry. Disable actions requiring an unconfirmed patient. Prefer authorized joined labels or one batched lookup per list.

**Acceptance test**

Delay resolution for 3.6 seconds, then simulate missing and denied lookups. No UUID may appear in the card, dialog or accessibility label. When data arrives the correct display name and MR must replace the placeholder.

**Evidence** · Screen review

**Source** · [workspace_controller.dart L41–76](../../lib/workspace/workspace_controller.dart#L41-L76), [workspace_controller.dart L117–123](../../lib/workspace/workspace_controller.dart#L117-L123) · [workspace_shell.dart L642–679](../../lib/workspace/workspace_shell.dart#L642-L679)

## U14

**Searching by a displayed patient name misses the record**

**P1** · Search · Doctor → Orders, Notes and Handover, Vitals and Triage

**Issue**

The phone showed zero order matches and two visits for the same name. The database test found zero name matches in each of the three clinical lists but found the rows using a key. The search also matched the internal field name `registered_by`.

**Reproduce**

Read the patient name from an order, enter it in Search all records and repeat the search in My Patients. Compare with a search on the encounter key in the local database test.

**Proposed solution**

Replace matching against serialized row JSON with explicit searchable fields on caller-scoped views. For notes, orders and observations include the authorized name, MR and visit label used by the UI. Keep the same filters and ordering for browsing and search. Avoid searching schema field names or hidden IDs as ordinary text.

**Acceptance test**

Search by a displayed name, then MR, in all three clinical lists. Cross-check against My Patients. Use two similar names, a patient outside the assignment and the literal field name `registered_by`. Only permitted user-facing matches may appear.

**Evidence** · Local scenarios **S1** and phone reproduction

**Source** · [schema_repository.dart L75–99](../../lib/core/repositories/schema_repository.dart#L75-L99) · [workspace_controller.dart L47–76](../../lib/workspace/workspace_controller.dart#L47-L76) · [106_completion_workflows.sql L63–81](../../supabase/migrations/106_completion_workflows.sql#L63-L81)

## U02

**Document details expose storage paths and internal keys**

**P1** · Technical data · Doctor, Nurse and Laboratory → Patient Documents → View details

**Issue**

The document displayed a storage path with three UUIDs. On staging all seven document paths included an encounter or item key. Patient details also exposed ID and Registered By UUIDs when expanded. This concerns presentation to signed-in staff.

**Reproduce**

Open a lab PDF’s details without expanding Technical references. Separately expand that section on a patient record.

**Proposed solution**

Replace generic enumeration of record fields with a per-page list of staff-facing fields. Show report title, version, uploader and distinct release and upload times. Remove storage paths and the technical reference drawer from routine screens. Resolve the authorized file only when Open is requested. Keep the existing private storage policy.

**Acceptance test**

Open document and patient details for each permitted role. Check visible text, copying, accessibility labels and print output for keys and paths. Verify the authorized PDF still opens, expired links can be renewed and unrelated users cannot fetch it.

**Evidence** · Screen review · Database [D02](10-database.md#d02), [D03](10-database.md#d03)

**Source** · [workspace_shell.dart L792–841](../../lib/workspace/workspace_shell.dart#L792-L841), [workspace_shell.dart L993–996](../../lib/workspace/workspace_shell.dart#L993-L996) · [112_workspace_read_models.sql L37–41](../../supabase/migrations/112_workspace_read_models.sql#L37-L41)

## U15

**Room setup incorrectly says capacity is stored in the browser**

**P2** · Technical data · Administrator → Rooms → Add room and Departments → Add department

**Issue**

The form says “Bed capacity is saved in this browser.” The department form uses a similar message. Migration 115 saves and returns both settings from shared tables. Local fallback only applies when the server omits them. Staff may wrongly assume these settings differ by workstation.

**Reproduce**

Open Add room on a narrow phone. Compare the helper text with the shared settings command and its response.

**Proposed solution**

Replace the unconditional browser message with a description of how department type or bed capacity affects setup. Read the server-confirmed setting after save. Show a local-only warning only if the response truly lacks that field and the fallback was used. Keep local defaults distinct from confirmed shared values.

**Acceptance test**

Create a room and edit its capacity. Reopen it in another session and compare both views with the shared setting. Simulate a legacy response missing capacity and check the warning only appears with the fallback.

**Evidence** · Screen review

**Source** · [workflow_form.dart L362–374](../../lib/workspace/workflow_form.dart#L362-L374) · [hospital_settings.dart L22–62](../../lib/core/repositories/hospital_settings.dart#L22-L62) · [115_hospital_setup.sql L109–126](../../supabase/migrations/115_hospital_setup.sql#L109-L126)

[Back to the index](README.md)
