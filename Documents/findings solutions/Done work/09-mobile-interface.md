[Done work](README.md) / [Original findings](../09-mobile-interface.md)

# 09 · Mobile screens, status and actions

**Local implementation · 23 December 2026.** These changes are in the Flutter source and practice web build. All checks used fictional records. The connected site, saved practice database and Android package are unchanged.

| Issue | Change | Local check |
| --- | --- | --- |
| [U04](../09-mobile-interface.md#u04) | Cards and tables share one set of status fields, including bed service and occupancy. Different icons and text distinguish emergency, routine, overdue, scheduled, allergy and critical indicators. Medication cards group the medicine, dose and route above the action. | Checked accessibility labels in light and dark themes at 320 px with 160% text and high contrast. |
| [U05](../09-mobile-interface.md#u05) | Controlled labels preserve clinical abbreviations such as IPD and STAT. Debug builds report each unfamiliar workflow code once. This leaves stored values and staff-entered notes unchanged. | Checked all catalog states and options, an unknown state, and an underscore in free text. |
| [U06](../09-mobile-interface.md#u06) | Patient choices use name and MR. Visit choices add department, type, labelled token and Karachi time. Admission choices show requested ward type, urgency and approval time, falling back to visit time when needed. | Selected all three record types with a 300 px keyboard inset at 320 × 640. The MR stayed visible and 19:01 UTC became 00:01 the following day in Karachi. |
| [U09](../09-mobile-interface.md#u09) | A single banner leads each visit card. Secondary fields are available in Visit details. Only waiting and called visits show a queue token and elapsed time on the card. Admissions show the available ward and bed. | At 320, 360 and 390 px with long names and 140% text, both visit types showed one identity. The outpatient action was reachable and the inpatient card omitted stale queue data. The navigation heading also wraps at larger sizes. |
| [U12](../09-mobile-interface.md#u12) | Verification explains the effect before the report values. Handover shows responsibility and both nurses above the note. Other confirmation forms use action-specific explanations. | Chrome checked both dialogs at 320 × 640. Cancel sent no command. In widget tests, two taps during a delayed save sent exactly one command for each action. A changed laboratory result required another review. |

[Widget tests](../../../test/result_workflow_test.dart) · [Status and patient widgets](../../../lib/workspace/record_widgets.dart) · [Picker and confirmations](../../../lib/workspace/workflow_form.dart) · [Role pages](../../../scripts/test_mobile_catalog.mjs) · [Care workflows](../../../scripts/test_care_web.mjs) · [Confirmations](../../../scripts/test_results_web.mjs)

## Local checks

Static analysis found no issues. All 101 Flutter tests passed. The isolated browser form suite completed 117 checks across 69 pages without a failure.

The current catalog contains 82 pages across seven roles. Chrome checked 164 accessibility snapshots at widths of 320 and 1440 px. None contained the workflow codes listed in the [catalog check](../../../scripts/test_mobile_catalog.mjs) or a raw ISO date and time. The check samples visible records and deliberately permits underscores in free text.

Run these commands from the project root. The browser suites start and stop a temporary server on port 5244.

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
npm.cmd run test:care:forms
npm.cmd run care:build
npm.cmd run test:mobile:web
node scripts/run_workflow_browser.mjs results care
```

## Screenshots with fictional records

At 320 × 640, see the [emergency queue](Screenshots/09-queue-320.png), [bed board](Screenshots/09-beds-320.png), [admission picker](Screenshots/09-admission-picker-320.png), [verification](Screenshots/09-verify-version-320.png) and [handover](Screenshots/09-handover-320.png).

Compare overdue and scheduled doses on the same prescription at [320 px](Screenshots/09-medication-320.png), [360 px](Screenshots/09-medication-360.png) and [1440 px](Screenshots/09-medication-1440.png).

## Remaining acceptance

Check screen-reader announcements, contrast settings, rotation and the native keyboard on a physical phone. The automated checks used Flutter semantics, simulated keyboard insets and Chrome viewports.
