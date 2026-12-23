[Done work](../README.md) / [Original findings](../../README.md) / [Retest plan](../../11-retest-plan.md)

# HMS verification against the 23 December findings

**24 December 2026 · Local revision 126 · Automated review by Codex**

**[Later staging check](../Deployment-126.md)** confirmed revision 126 after the migration run. The API results below describe the earlier check.

**43 of 46 workflow and interface findings met the local checks.** F06 remains in progress for mixed client versions. U04 and U12 need additional acceptance checks. The 11 database observations overlap the 46 findings. Two of those, D08 and D10, have reproducible display problems.

This review supersedes the earlier summary based on matching report IDs. The original reports and their evidence describe the 23 December runs. The [new evidence](results.json) describes this review. All write tests used fictional records in disposable local databases. Staging checks requested zero rows. No deployment, clinical decision or finance approval was performed.

## Decisions before release

| Priority | Evidence | Next check |
| --- | --- | --- |
| **F06 · P0 · In progress** | After Reception changed a name, the new Flutter form stopped the stale save. The server rejected an outdated `reviewed_visit` and retained the draft. Repeating the sign action without that field succeeded. The [server check](../../../../supabase/migrations/125_doctor_procedures.sql#L90) is optional for compatibility. | Require the reviewed identity on affected writes or retire clients that omit it. Test stale, absent and updated identity with two sessions on the intended deployment. |
| **D10 · Open for inconsistent historical data** | The database check flagged a simulated patient with an active allergy and a stored status of `none_known`. The [doctor board](../../../../supabase/migrations/119_care_worklists.sql#L24) returned both warning flags as false. The [patient banner](../../../../lib/workspace/record_widgets.dart#L194) displayed **“No known allergies”**. The inconsistency was seeded directly in memory. Reception’s normal update could not create it. The original audit reported zero inverse mismatches. | When details and status conflict, show a review warning and suppress the negative label. Review existing conflicts before use. Keep the positive-without-details warning verified under F31. |
| **D08 · Open** | A fictional numeric component had an approved low of 1 and high of 100, with no reference text. A value of 101 retained the high flag. The Flutter component rendered **“No approved range”** together with **“Low 1”** and **“High 100”**. The [PDF renderer](../../../../lib/workspace/document_controller.dart#L94) said “No approved range” and omitted those numeric limits. [The label depends only on the text field.](../../../../lib/workspace/lab_report.dart#L168) | Distinguish missing text from missing numeric limits. Retest text-only, numeric-only, combined and absent definitions and released versions. Have the lab owner review applicability. |
| **U04 and U12 · Ready for retest** | Responsive Chrome and simulated Flutter tests exercised status indicators, confirmation, cancellation and double taps. | On a phone running the installed app check screen-reader output, color-disabled presentation, keyboard and rotation. Confirm each action once, cancel it on a fresh case, then repeat with a double tap and count committed events. |

Seven of the eight original P0 scenarios passed the local checks. F06 passed in the current Flutter path and remains open for the reason above. **No P0 finding is signed off for clinical use here.** The [original retest plan](../../11-retest-plan.md) assigns decisions about appointment windows, transfers, clinical exceptions, lab escalation and pricing to the responsible teams. Tests exercise the choices in the working tree.

## Deployment evidence

- The [23 December deployment](../Deployment.md) records revision 123 for synthetic staging and 28 findings in files 01–06. Local SQL files 118–123, the desktop APK and the connected web JavaScript matched the saved release hashes. The APK is debug-signed. Package checks do not exercise a phone.
- The 24 December staging API check recognized `triage_review`, `review_revision`, `review_id` and `source_action`. Five views added in 124–126 returned HTTP 404 / PGRST205. The existing invoices table responded, but `display_number` returned SQL 42703. At that time the connected API did not expose the contract needed for 126. This is consistent with the recorded 123 deployment. A schema cache check cannot certify the full database revision.
- Five earlier views returned HTTP 403 under the service credential. This does not establish what a signed-in staff role can do. No role logins, workflow writes or migration changes were attempted against staging. The previous deployment recorded two catalog differences and extra foreign keys. This review did not inspect the hosted catalog.
- Files 07–09 cover 18 local changes. Migrations 124–126 and the database review SQL matched [the earlier local evidence](../Local-evidence-126.json). The current practice web JavaScript differs from that file. Its timestamp is later than the saved evidence file. This review tested the current bundle directly and recorded its hash.
- Rehearse only the missing migrations on a restorable copy, run the [upgrade inventory](../../../../docs/BILLING_UPGRADE_CHECK.sql), [catalog check](../../../../docs/POST_MIGRATION_CHECK.sql) and [findings check](../../../../docs/FINDINGS_RECHECK.sql) at the revisions specified in the [run order](../../../../supabase/RUN_ORDER.md). Repeat the eight blockers with matching clients and staff roles.

## How to read the evidence

**Verified** means the described behavior was observed in local scenarios, widget tests or the local browser. **Ready for retest** marks a missing part of the requested check. **In progress** identifies a remaining workflow issue. No status certifies a full release, every role permutation, real devices or hospital policy approval. Local findings were matched by ID and checked against the original acceptance text.

Each ID links to the audit. Each module heading opens the corresponding implementation report. The test links use the following abbreviations. C, L and B are care, laboratory and billing database tests. Wc, Wl and Wb are their Chrome workflows. P denotes separate PostgreSQL sessions, including the [billing races](../../../../scripts/billing_concurrency.mjs). T refers to the existing [care](../../../../test/care_workflow_test.dart), [results](../../../../test/result_workflow_test.dart) and [identity](../../../../test/billing_identity_test.dart) Flutter tests. X and V are the new [database scenarios](acceptance.mjs) and [display checks](display_test.dart). Numbers point to source lines.

## Findings

### [01 · Reception and queue](../01-reception-and-queue.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [U07](../../01-reception-and-queue.md#u07) | P1 | Verified | Two registrations with the same name retained distinct MRs. Cancelling the second patient’s prefilled visit left one registration for that MR and no visit. Booking reopened for the same MR. | [Wc 79–98](../../../../scripts/test_care_web.mjs#L79-L98) |
| [F07](../../01-reception-and-queue.md#f07) | P1 | Verified | Yesterday, tomorrow and ten days ahead failed without creating a visit. The midnight slot succeeded once on replay. The future booking offered a move. | [C 107](../../../../scripts/test_care_transitions.mjs#L107), [Wc 112](../../../../scripts/test_care_web.mjs#L112) |
| [F08](../../01-reception-and-queue.md#f08) | P1 | Verified | A direct redirect preserved the no-show and token. Recall then redirect left one waiting visit visible to the second doctor and kept the original doctor on the checked-in booking. | [C 107](../../../../scripts/test_care_transitions.mjs#L107), [X](acceptance.mjs) |
| [F09](../../01-reception-and-queue.md#f09) | P1 | Verified | Competing desks returned one ticket. A second desk could open its details after a duplicate recall. A completed visit permitted a new ticket. | [C 89 and 131](../../../../scripts/test_care_transitions.mjs#L89), [P](../../../../scripts/test_care_concurrency.mjs), [V](display_test.dart) |
| [F12](../../01-reception-and-queue.md#f12) | P2 | Verified | Closing a booked no-show retained its reason and previous booking outcome. Its rank changed to inactive, recall failed and a later visit succeeded. | [C 131](../../../../scripts/test_care_transitions.mjs#L131), [X](acceptance.mjs) |
| [F28](../../01-reception-and-queue.md#f28) | P1 | Verified | Unavailable services and doctors blocked arrival. A conflicting move left the booking unchanged. Expired slots required a decision and a missed visit produced no attendance or charge. | [C 145](../../../../scripts/test_care_transitions.mjs#L145), [Wc 112](../../../../scripts/test_care_web.mjs#L112), [X](acceptance.mjs) |
| [U13](../../01-reception-and-queue.md#u13) | P1 | Verified | The unassigned emergency retained its nurse and red triage on first assignment. The doctor received the existing visit with a token. Repeat assignment failed. | [C 168](../../../../scripts/test_care_transitions.mjs#L168), [Wc 99](../../../../scripts/test_care_web.mjs#L99) |

### [02 · Clinical visits](../02-clinical-visits.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [F05](../../02-clinical-visits.md#f05) | P0 | Verified | Green then red and the reverse restored the surviving priority on correction. Older and only entries were also checked. Review cases ranked urgently. | [C 244](../../../../scripts/test_care_transitions.mjs#L244), [T](../../../../test/) |
| [F31](../../02-clinical-visits.md#f31) | P1 | Verified | Doctor and nurse saw the pending allergy warning. A reaction cleared it. Correcting the last detail required review. See D10 separately for inconsistent historical records. | [C 264](../../../../scripts/test_care_transitions.mjs#L264), [T](../../../../test/) |
| [U08](../../02-clinical-visits.md#u08) | P1 | Verified | Two medication drafts retrieved by visit kept separate items and schedules. Signing failed without a schedule. Chrome created, populated and signed one pinned nursing order. | [C 220](../../../../scripts/test_care_transitions.mjs#L220), [Wc 160](../../../../scripts/test_care_web.mjs#L160), [T](../../../../test/) |
| [F10](../../02-clinical-visits.md#f10) | P1 | Verified | Missing and unsigned notes blocked closure. The signed note could be amended afterward. The documented exception remained auditable and permitted a consultation charge. | [C 282](../../../../scripts/test_care_transitions.mjs#L282), [X](acceptance.mjs) |
| [F11](../../02-clinical-visits.md#f11) | P1 | Verified | Triage blocked cancellation. Signed work blocked redirect even after stopping the order. An untouched ticket could be cancelled. | [C 168](../../../../scripts/test_care_transitions.mjs#L168) |
| [F17](../../02-clinical-visits.md#f17) | P1 | Verified | A slot conflict left a pending request. Replays, cancellation, deferral, decline and outside arrangements preserved the link. An unrelated appointment did not complete it. | [C 302 and 328](../../../../scripts/test_care_transitions.mjs#L302), [Wc 242](../../../../scripts/test_care_web.mjs#L242), [X](acceptance.mjs) |
| [F18](../../02-clinical-visits.md#f18) | P1 | Verified | A progress note left the consultation open. Explicit reply, decline, reassignment and closure changed ownership. An unrelated doctor could not see the work. | [C 347](../../../../scripts/test_care_transitions.mjs#L347) |

### [03 · Admissions and beds](../03-admissions-and-beds.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [F29](../../03-admissions-and-beds.md#f29) | P0 | Verified | Two connections competed for admission and beds. One active stay and one claim survived. The other consultation stayed open. Transfer freed the original bed. | [C 395](../../../../scripts/test_care_transitions.mjs#L395), [P](../../../../scripts/test_care_concurrency.mjs) |
| [F14](../../03-admissions-and-beds.md#f14) | P1 | Verified | A category mismatch required a recorded explanation. The ward lead assigned the reservation. A different roster required reassignment and the receiving nurse saw the original task and dose. | [C 395 and 444](../../../../scripts/test_care_transitions.mjs#L395), [Wc 127](../../../../scripts/test_care_web.mjs#L127), [X](acceptance.mjs) |
| [F15](../../03-admissions-and-beds.md#f15) | P1 | Verified | Room and ward deactivation failed for both reserved and occupied beds. Separate attempts to allocate a free bed under each inactive parent failed. | [C 395](../../../../scripts/test_care_transitions.mjs#L395), [X](acceptance.mjs) |
| [U11](../../03-admissions-and-beds.md#u11) | P2 | Verified | 401A and 401C had distinct 320 px titles. After another desk took a selected bed, the admission stayed selected and a replacement could be allocated. | [Wc 125](../../../../scripts/test_care_web.mjs#L125), [V](display_test.dart) |

### [04 · Nursing and medication](../04-nursing-and-medication.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [F02](../../04-nursing-and-medication.md#f02) | P0 | Verified | Unresolved tasks or doses blocked admission, closure and discharge, including a future dose. Stops allowed transition. A failed transfer preserved the original nurse, task, dose and bed. | [C 463](../../../../scripts/test_care_transitions.mjs#L463), [P](../../../../scripts/test_care_concurrency.mjs), [X](acceptance.mjs) |
| [F03](../../04-nursing-and-medication.md#f03) | P0 | Verified | A corrected held outcome produced one review and no second dose prompt. Reconciliation retained history, completed the item and order, and tolerated retry. Concurrent decisions produced one outcome. | [C 483 and 509](../../../../scripts/test_care_transitions.mjs#L483), [P](../../../../scripts/test_care_concurrency.mjs) |
| [F13](../../04-nursing-and-medication.md#f13) | P1 | Verified | An instruction edit retained the original time. An explicit change replaced it. Draft cancellation, early completion with reason and stale completion were exercised. | [C 529](../../../../scripts/test_care_transitions.mjs#L529), [T](../../../../test/) |
| [U10](../../04-nursing-and-medication.md#u10) | P1 | Verified | Search and list order agreed across 64 tasks with ties. No IDs were missed or duplicated across pages. Lab and order precedence were checked separately. | [C 555 and 571](../../../../scripts/test_care_transitions.mjs#L555) |

### [05 · Laboratory](../05-laboratory.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [F01](../../05-laboratory.md#f01) | P0 | Verified | Changing 246 to 81 invalidated verification. The draft had no verifier or release. Flag, override and definition changes also invalidated review. Verification and release replayed once. | [L 177 and 565](../../../../scripts/test_results.mjs#L177), [P](../../../../scripts/test_care_concurrency.mjs), [Wl 125](../../../../scripts/test_results_web.mjs#L125) |
| [F04](../../05-laboratory.md#f04) | P0 | Verified | Missing, ineligible and revoked owners left review available. One eligible assignee received and accepted work. Completion, repeat linkage and reopening on stop were checked. | [L 266 and 321](../../../../scripts/test_results.mjs#L266), [P](../../../../scripts/test_care_concurrency.mjs), [Wl 178](../../../../scripts/test_results_web.mjs#L178) |
| [F19](../../05-laboratory.md#f19) | P1 | Verified | The original report reopened without a PDF. An amendment required a fresh review. Revoked access prevented retrieval of both versions. | [L 350 and 543](../../../../scripts/test_results.mjs#L350), [Wl 188](../../../../scripts/test_results_web.mjs#L188) |
| [F20](../../05-laboratory.md#f20) | P2 | Verified | One rejection notice survived retry. Replacement retained the original rejection and cleared the marker. Result entry blocked later rejection and release produced one charge. | [L 218 and 246](../../../../scripts/test_results.mjs#L218), [Wl 224](../../../../scripts/test_results_web.mjs#L224) |

### [06 · Notifications](../06-notifications.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [F30](../../06-notifications.md#f30) | P0 | Verified | Reading all notices left a critical warning. Navigation and failed refresh retained it. Acknowledgment cleared the warning and escalation copies while clinical review remained due. | [L 395](../../../../scripts/test_results.mjs#L395), [Wl 148](../../../../scripts/test_results_web.mjs#L148), [P](../../../../scripts/test_care_concurrency.mjs) |
| [F16](../../06-notifications.md#f16) | P1 | Verified | Two similar admission notices opened distinct work. Placement and handover removed stale actions. Reassignment removed identifying details and retained separate read status. | [L 440 and 512](../../../../scripts/test_results.mjs#L440), [Wl 245](../../../../scripts/test_results_web.mjs#L245) |

### [07 · Billing](../07-billing.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [F21](../../07-billing.md#f21) | P1 | Verified | An old PKR 1,500 confirmation could not spend the advance after a discount. The revised PKR 1,400 issue succeeded once. Replacing a line at equal price also invalidated review. | [B 129 and 148](../../../../scripts/test_billing_identity.mjs#L129), [Wb 304](../../../../scripts/test_billing_web.mjs#L304), [P](../../../../scripts/test_care_concurrency.mjs) |
| [F22](../../07-billing.md#f22) | P1 | Verified | The estimate changed before draft addition. Once added, the price survived later tariff changes and reissue. Finance still owns approval of this pricing rule. | [B 283 and 414](../../../../scripts/test_billing_identity.mjs#L283), [Wb 208](../../../../scripts/test_billing_web.mjs#L208) |
| [F23](../../07-billing.md#f23) | P1 | Verified | Partial and remaining corrections retained the receipt. Excess, self-approval and stale requests failed. A second biller approved PKR 200 against PKR 500, leaving PKR 300 applied. | [B 168](../../../../scripts/test_billing_identity.mjs#L168), [Wb 318](../../../../scripts/test_billing_web.mjs#L318), [P](../../../../scripts/test_care_concurrency.mjs) |
| [F24](../../07-billing.md#f24) | P2 | Verified | Draft resume reused its ID. Separate drafts needed approval. Abandonment released the claim once and prevented issue. Both race orders were tested. | [B 225](../../../../scripts/test_billing_identity.mjs#L225), [Wb 379](../../../../scripts/test_billing_web.mjs#L379), [P](../../../../scripts/test_care_concurrency.mjs) |
| [F25](../../07-billing.md#f25) | P2 | Verified | Duplicate and mixed visit fees failed across active drafts. The implemented policy allows a single visit fee without exceptions. Approval remains outstanding. | [B 148](../../../../scripts/test_billing_identity.mjs#L148), [Wb 364](../../../../scripts/test_billing_web.mjs#L364), [P](../../../../scripts/test_care_concurrency.mjs) |
| [F26](../../07-billing.md#f26) | P2 | Verified | Reservation produced no charge. Same-day transfer showed a provisional higher rate. Moving occupied intervals back one day produced one final PKR 970 charge, including readmission. | [B 349](../../../../scripts/test_billing_identity.mjs#L349), [Wb 403](../../../../scripts/test_billing_web.mjs#L403) |
| [F27](../../07-billing.md#f27) | P2 | Verified | Wrong department, inactive service and duplicate procedure completion failed. Cancellation created no charge. Ordinary lab and nursing orders still passed. | [B 283](../../../../scripts/test_billing_identity.mjs#L283), [Wb 147](../../../../scripts/test_billing_web.mjs#L147), [P](../../../../scripts/test_care_concurrency.mjs) |
| [U03](../../07-billing.md#u03) | P1 | Verified | Old and short references retrieved the same records. Concurrent numbers were unique. Both PDFs reconciled with the ledger. Each 320 px card showed one reference, name and MR. | [B 72](../../../../scripts/test_billing_identity.mjs#L72), [Wb 335](../../../../scripts/test_billing_web.mjs#L335), [P](../../../../scripts/test_care_concurrency.mjs), [V](display_test.dart), [Print](../../../../scripts/test_billing_print.mjs) |

### [08 · Identity and data display](../08-identity-and-data-display.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [F06](../../08-identity-and-data-display.md#f06) | P0 | In progress | The current UI stopped the stale confirmation, refreshed identity and required confirmation again. A command without reviewed_visit still signed after the name changed. Mixed client versions remain a release risk. | [B 249](../../../../scripts/test_billing_identity.mjs#L249), [Wb 160](../../../../scripts/test_billing_web.mjs#L160), [T](../../../../test/), [X](acceptance.mjs) |
| [U01](../../08-identity-and-data-display.md#u01) | P1 | Verified | Delayed, denied and late reads displayed placeholders without a raw key. The action stayed disabled until recovery. The current MR and name replaced the placeholder. | [Wb 191](../../../../scripts/test_billing_web.mjs#L191), [T](../../../../test/) |
| [U14](../../08-identity-and-data-display.md#u14) | P1 | Verified | Authorized name and MR searches matched the patient board across notes, orders and observations. Similar names, other assignments, metadata, old names and offsets were checked. | [B 249](../../../../scripts/test_billing_identity.mjs#L249), [Wb 175](../../../../scripts/test_billing_web.mjs#L175) |
| [U02](../../08-identity-and-data-display.md#u02) | P1 | Verified | Five role and page combinations hid internal keys and paths in visible, copied and accessibility text. Generated lab, consultation and token PDFs were checked. Authorized files opened, expired links failed, renewed links opened and unrelated reads failed. | [B 444](../../../../scripts/test_billing_identity.mjs#L444), [Wb 222](../../../../scripts/test_billing_web.mjs#L222), [V](display_test.dart) |
| [U15](../../08-identity-and-data-display.md#u15) | P2 | Verified | Capacity changed from 3 to 5. A new admin session and Reception agreed. Legacy fallback and shared values showed distinct notices. | [B 349](../../../../scripts/test_billing_identity.mjs#L349), [Wb 259](../../../../scripts/test_billing_web.mjs#L259), [T](../../../../test/) |

### [09 · Mobile interface](../09-mobile-interface.md)

| Original | Priority | Local status | Observed | Checks |
| --- | --- | --- | --- | --- |
| [U04](../../09-mobile-interface.md#u04) | P1 | Ready for retest | Icons, semantics, high contrast, large text and dark theme passed automated checks. Real screen-reader announcements and color-disabled phone comparisons remain untested. | [T](../../../../test/), [Wc 205](../../../../scripts/test_care_web.mjs#L205) |
| [U05](../../09-mobile-interface.md#u05) | P2 | Verified | All role action states and options were checked. Unknown codes, abbreviations and free text with underscores were tested. Chrome sampled 82 pages at two widths. | [T](../../../../test/), [Mobile](../../../../scripts/test_mobile_catalog.mjs) |
| [U06](../../09-mobile-interface.md#u06) | P2 | Verified | Patient, visit and admission pickers retained the MR at 320 × 640 with a simulated keyboard. Karachi midnight conversion omitted fractional seconds. | [T](../../../../test/), [Wc 134](../../../../scripts/test_care_web.mjs#L134) |
| [U09](../../09-mobile-interface.md#u09) | P2 | Verified | Long-name outpatient and inpatient cards showed one identity at 320, 360 and 390 px with enlarged text. Admission cards omitted stale queue fields and the outpatient action remained reachable. | [T](../../../../test/) |
| [U12](../../09-mobile-interface.md#u12) | P2 | Ready for retest | Chrome checked the consequences and cancellation on narrow screens. Flutter double taps produced one command. Confirmation on an installed phone and a device-level event count remain unverified. | [T](../../../../test/), [Wl 125 and 253](../../../../scripts/test_results_web.mjs#L125) |

## Database observations

The [original database review](../../10-database.md) describes a staging snapshot. The [implementation report](../10-database.md) lists owner decisions. The [read-only SQL](../../../../docs/FINDINGS_RECHECK.sql) returned 19 distinct measures spanning D01–D11 locally. A passing synthetic case establishes how the application behaves in that case. It does not reconcile a historical patient, billing entry or notification.

| ID | Local evidence | Disposition |
| --- | --- | --- |
| [D01](../../10-database.md#d01) | Short references, historical alias lookup and collision checks passed. Invoice and receipt PDFs matched the same ledger. | Verified locally. Reconcile older printed references after upgrade. |
| [D02](../../10-database.md#d02) | The list omitted storage paths. Simulated private fields were absent from five combinations of role and page. Opening, expiry, renewal and unrelated access were tested. | Verified locally. Preserve authorized private storage. |
| [D03](../../10-database.md#d03) | An attachment uploaded 24 hours after report release retained both timestamps and its version without a separate document release. | Verified locally. |
| [D04](../../10-database.md#d04) | The extra test separated a reasoned closing exception from an undocumented closure and added a consultation fee. | Review the two historical visits identified in the audit. |
| [D05](../../10-database.md#d05) | An unrelated later slot left the return pending. Explicitly linked booking and resolution paths passed. | Review the eight historical dispositions. |
| [D06](../../10-database.md#d06) | Two desks and two stays produced one outstanding and one placed stay even with multiple unread notices. A transfer preserved work. | A simulated historical cancellation returned one stay to the placement count. Distinguish unread notices from outstanding placements when checking restored data. |
| [D07](../../10-database.md#d07) | An uncovered reservation was counted. After transfer to a different roster the occupied count went from one to zero on reassignment. | Verified locally. Review the original unassigned reservation with the receiving ward. |
| [D08](../../10-database.md#d08) | Text and numeric definitions, missing text, verification and amended versions were exercised. The stored numeric limits survived, but the screen and PDF made a contradictory claim. | **Open.** Correct the display and PDF wording and review existing definitions. |
| [D09](../../10-database.md#d09) | Eligible procedure completion created one charge. Cancellation, wrong department, inactive services and duplicate completion were exercised. | Verified locally. Confirm actual catalog scope, performer and price with service leads. |
| [D10](../../10-database.md#d10) | A known allergy without details displayed a pending warning. Correcting the last reaction triggered review. The reverse mismatch was seeded directly. The query counted it, but the banner showed a negative status. | **Open for conflicting data.** Verify old records and ensure current active details prevent negative labels. |
| [D11](../../10-database.md#d11) | Server-date boundaries and explicit missed status passed. The overdue count fell from one to zero, with no visit, invoice or unbilled charge. | Verified locally. Reception must determine outcomes for historical elapsed slots. |

## Test record

| Check | Result |
| --- | --- |
| Static analysis and existing Flutter tests | No issues. 101 passed. |
| Additional database and widget checks | Twelve positive database checks, an F06 compatibility observation and a D10 conflict fixture. Twelve Flutter cases completed including the D08 and D10 observations. The probes deliberately report those limitations separately from test process exit codes. |
| Local database | 27 migrations from 100 through 126. All 21 care groups, 13 laboratory and notification groups and 12 billing and identity groups passed. These groups do not map one-to-one to the 46 findings. |
| PostgreSQL concurrency and recovery | 15 separate-session scenarios passed. Restore compared 43 table counts, 80 policies and 19 catalog checks. |
| Edge Functions | Eight synthetic handler tests passed. Hosted function execution was outside this review. |
| Forms and mobile | 117 isolated checks across 69 pages. The preceding same-session Chrome run checked 164 accessibility snapshots across 82 pages at 320 and 1440 px. |
| Workflow browser tests | Care, laboratory, notifications, billing and identity used the local practice bundle and disposable records. The bed claim, stale lab review and changed invoice are intentional rejection cases. The first PowerShell wrapper treated expected error output as a failure. A separate run captured standard output and errors independently. |
| Printing | Token, consultation and laboratory text contained an MR and no internal UUID or storage path. The billing check compared the printed invoice and receipt with ledger amounts, allocations and refund. The lab output reproduced D08. |
| Original audit replay | The unchanged runner recorded 50 scenarios. **34 reached their final observation and 16 stopped early.** Its exit code was 1. A completed observation is not a pass. |

### Original scenarios that stopped early

| IDs | Cause | Independent coverage |
| --- | --- | --- |
| Q1, Q2, Q12 | Old check-in dates were outside the Karachi booking day. | F07 and F08 use explicit dates, inspect rejected state, then complete an eligible recall and redirect. |
| Q4, M2, M3, B3 | The sequence lacked a signed note or left unresolved medication or tasks. | F10, F02, F03 and F26 use valid fixtures and check the retained work, discharge and final charge. |
| H7 | A placement mismatch lacked an exception reason. | F14 rejects the mismatch, then records the reason and assigns the receiving nurse. |
| L1, L2, L6 | The seed report had already been reviewed. | F04 uses fresh reports and checks eligibility, repeat linkage and completion. |
| L4, L8 | The old verifier omitted the reviewed revision. | F01, F20 and F30 cover verification, release, duplicate prevention, critical acknowledgment and review. |
| B1, B2, A2 | The old issue action lacked the reviewed total and draft revision. | F21, F23, F25 and the A2 regression check fee claims, corrections and a PKR 1,700 receipt with PKR 200 left over. |

### Reproduce the added checks

From the Flutter project root, with the project dependencies installed, run the following commands. The print test uses Poppler `pdftotext` on PATH, the Git for Windows copy or the `PDFTOTEXT` environment variable. Both scripts are local. They require no staging credentials. Read the F06, D08 and D10 diagnostic lines even when all tests finish successfully.

```powershell
node "Documents/findings solutions/Done work/Verification/acceptance.mjs"
flutter test --no-pub --reporter expanded "Documents/findings solutions/Done work/Verification/display_test.dart"
```

The [existing retest record](../11-retest-plan.md) contains the baseline commands. The [mobile report](../09-mobile-interface.md) describes the two-width catalog run. Run the web suites sequentially on a free port 5244. The [evidence summary](results.json) records the hashes, observed results and outstanding limitations without credentials or patient records.
