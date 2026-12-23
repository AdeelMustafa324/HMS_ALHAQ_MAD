# Al-Haq HMS findings and proposed solutions

This folder preserves the **46 workflow and interface findings** from the 23 December 2026 audit of revision `fe09799`. The [implementation index](Done%20work/README.md) distinguishes the 28 findings in files 01–06 [deployed to synthetic staging](Done%20work/Deployment.md) from the 18 local changes in [Billing](Done%20work/07-billing.md), [Identity](Done%20work/08-identity-and-data-display.md) and [Mobile](Done%20work/09-mobile-interface.md). See the [database review](Done%20work/10-database.md) and [retest results](Done%20work/11-retest-plan.md) for evidence and outstanding checks.

Start with the eight blockers below. Use the [database review](10-database.md) for the 11 related staging observations and the [retest plan](11-retest-plan.md) for the cross-module checks.

## Release blockers

| Issue | What must be true before release |
| --- | --- |
| [F01](05-laboratory.md#f01) Laboratory verification | A verifier can approve only the exact values reviewed. |
| [F02](04-nursing-and-medication.md#f02) Pending work | Admission and discharge account for every unresolved task and dose. |
| [F03](04-nursing-and-medication.md#f03) Medication corrections | The team can reconcile a corrected outcome without prompting another administration. |
| [F04](05-laboratory.md#f04) Results follow-up | A repeat or follow-up reaches an eligible person and stays visible until resolved. |
| [F05](02-clinical-visits.md#f05) Triage corrections | An invalidated assessment cannot leave an incorrect priority on the queue. |
| [F06](08-identity-and-data-display.md#f06) Patient identity | The same MR shows the latest authorized patient name across screens after refresh. |
| [F29](03-admissions-and-beds.md#f29) Admissions | A patient cannot have two active inpatient stays or occupy two beds at once. |
| [F30](06-notifications.md#f30) Critical notifications | The warning remains visible until acknowledgment, even after all messages are read. |

## Files by workflow

| File | P0 | P1 | P2 | IDs |
| --- | ---: | ---: | ---: | --- |
| [Reception, appointments and the queue](01-reception-and-queue.md) | 0 | 6 | 1 | U07, F07, F08, F09, F12, F28, U13 |
| [Clinical visits, triage and follow-up](02-clinical-visits.md) | 1 | 6 | 0 | F05, F31, U08, F10, F11, F17, F18 |
| [Admissions, beds and ward staffing](03-admissions-and-beds.md) | 1 | 2 | 1 | F29, F14, F15, U11 |
| [Nursing tasks and medication records](04-nursing-and-medication.md) | 2 | 2 | 0 | F02, F03, F13, U10 |
| [Laboratory orders, verification and review](05-laboratory.md) | 2 | 1 | 1 | F01, F04, F19, F20 |
| [Notifications and acknowledgment](06-notifications.md) | 1 | 1 | 0 | F30, F16 |
| [Billing, tariffs and payments](07-billing.md) | 0 | 4 | 4 | F21, F22, F23, F24, F25, F26, F27, U03 |
| [Patient identity, search and technical data](08-identity-and-data-display.md) | 1 | 3 | 1 | F06, U01, U14, U02, U15 |
| [Mobile screens, status and actions](09-mobile-interface.md) | 0 | 1 | 4 | U04, U05, U06, U09, U12 |
| **Total** | **8** | **26** | **12** | **46 findings** |

- **P0** blocks clinical rollout pending correction and retest.
- **P1** needs attention before routine use.
- **P2** covers usability improvements, scope gaps and policy decisions.

The audit uses **F** for workflow findings, **U** for interface findings and **D** for database observations. The database observations overlap with the other files. A policy question, such as which tariff applies, needs a decision before changing application behavior.

## How to use these notes

1. Open the relevant module and select the issue ID. Each entry gives the screen, problem, reproduction, proposed change, acceptance test and source locations.
2. Compare the reproduction with the original evidence. **MR** means medical record number. **OPD** and **IPD** refer to outpatient and inpatient care. Scenario IDs such as Q14 point to the local test results.
3. Record any policy decision, implementation revision and retest evidence against the same issue ID. Keep the audit observation unchanged so it remains comparable after the fix.

## Audit sources and limits

The original files are under `%USERPROFILE%\Documents\HMS Workflow Audit 2026-12-23` on the audit workstation.

| Source | Use |
| --- | --- |
| `Issue register.csv` and `Workflow audit.html` | Finding IDs, priorities, reproduction steps and 58 embedded screenshots. |
| `Page coverage.csv` | 71 role pages across Administrator, Receptionist, Doctor, Nurse, Head Nurse, Laboratory and Billing. |
| `Database report.html` and the aggregate JSON files | Read-only staging observations and coverage limits. |
| `Recheck/Local results.json` and `Recheck/Two sessions.json` | 50 isolated database scenarios and the separate browser checks for changed lab values and patient names. |

The browser checks used 360 × 800 and 1366 × 950 layouts, plus 15 forms at 320 × 640. Physical phones and the installed APK were outside that audit. The browser and command tests used fictional data. Local results do not prove that staging runs identical definitions.

Source links point to the audited Flutter files and migrations. Preserve the migration history. Implement any approved database changes in a new forward migration after checking the target schema.
