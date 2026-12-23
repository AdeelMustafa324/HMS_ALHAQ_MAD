[Done work](README.md) / [Original retest plan](../11-retest-plan.md)

# 11 · Cross-module retest record

**23 December 2026 · Ready for deployment rehearsal.** These results apply to the local working tree based on `fe09799` with migrations 100–126 and fictional records. No hosted writes, saved practice changes, APK replacement or physical device tests were performed. The [earlier deployment evidence](Deployment.md) remains specific to revision 123.

The [local evidence file](Local-evidence-126.json) records the migration and web build hashes, database and Chrome results, 15 PostgreSQL concurrency checks and the 16 early stops in the original audit. The care browser run finished with a doctor signing the pending note and sending a dated follow-up to Reception, which opened the matching booking form.

## Eight original release blockers

| ID | Local evidence | Result |
| --- | --- | --- |
| F01 | Laboratory author and verifier changed a reviewed component from 246 to 81. | The stale review failed. The refreshed value and override required explicit confirmation. A concurrent edit could not change the verified report. |
| F02 | Doctor and nurse attempted closure, admission and discharge with unresolved orders, including a future dose. | Rejected transitions preserved work. Explicit stops allowed eligible transitions. |
| F03 | Nurse corrected a dose and the responsible doctor reconciled it. Two sessions competed to decide it. | One effective outcome survived with the original history. The medication round offered no duplicate dose. |
| F04 | Doctor tried an ineligible owner, assigned follow-up, and linked a repeat. | Invalid choices preserved work. A valid owner received the request. Stopping the linked repeat reopened it. |
| F05 | Nurse corrected the latest and earlier assessments in different orders. | The remaining valid triage determined the priority. The original Q15 case retained emergency priority for a remaining red assessment. |
| F06 | Reception corrected a name while the doctor reviewed an order. | The old identity could not be signed. Refreshed orders, notes, observations and My Patients showed the corrected identity. Late and denied reads were checked separately. |
| F29 | Two PostgreSQL sessions competed for an admission and bed. | One stay and bed claim survived. The rejected admission left the other consultation open. |
| F30 | Doctor read all notices, navigated, retried a failed refresh and acknowledged the critical alert. | Zero unread still left one critical warning. Acknowledgment cleared the warning while the report still needed a clinical review. |

## Replay of the original audit

An unchanged copy of the workstation’s `Recheck.mjs` ran against the disposable local schema. **34 scenarios reached their final observation and 16 stopped early.** The legacy runner exited with a failure code. It records observations and predates the new preconditions. The 34 completed cases are not a pass count.

| Stopped cases | Where the old sequence stopped | Current coverage |
| --- | --- | --- |
| Q1, Q2, Q12 | Check-in outside the booked Karachi day | Date boundary, reassignment and recall in the [care suite](../../../scripts/test_care_transitions.mjs) |
| Q4, M2, M3, B3 | Missing signed note or unresolved medication and nursing work | Documentation exceptions, closure guards and a separate bed-day fixture in the [billing suite](../../../scripts/test_billing_identity.mjs) |
| H7 | Placement category mismatch without an explanation | Refusal and reasoned placement in the care suite |
| L1, L2, L6 | The seeded version had already been reviewed | Fresh report, owner and repeat cases in the [laboratory suite](../../../scripts/test_results.mjs) |
| L4, L8 | Verification lacked the reviewed revision | Version checks, self-verification denial, release, escalation and acknowledgment in the laboratory suite |
| B1, B2, A2 | Issue lacked the draft revision and reviewed total | Exclusive fees, approved correction and a PKR 1,700 receipt settling PKR 1,500 with PKR 200 left as advance |

The original S1 case exposed a remaining mismatch on the older order search route. After the correction, all three legacy names found one authorized record by name and zero by encounter key. The literal field name returned zero. B4 still changes the unbilled estimate under the proposed pricing rule. B5 reports an accepted command, and the updated test checks that the existing draft ID is returned. B6 rejected issue after a discount change. H1, H6 and M7 retained handover access changes, valid transfer coverage and the stale task guard.

## Repeat locally

Use the project root and stop any temporary server on port 5244 first. The scripts use an isolated schema, simulated role sessions and local Chrome. The two-session test needs the [Windows PostgreSQL test dependencies](../../../scripts/test_care_concurrency.mjs). The print comparison uses Poppler `pdftotext` on PATH or the path in `PDFTOTEXT`.

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
npm run test:db
npm run test:restore
npm run test:care:concurrency
npm run test:edge
npm run test:care:forms
npm run care:build
npm run test:workflows:web
npm run test:billing:print
```

Static analysis found no issues and all 96 Flutter tests passed. The current database checks passed 21 care groups, 13 laboratory and notification groups and 12 billing and identity groups, including the additional date, payment and database-report checks. The restore rehearsal compared 43 table counts, 80 policies and 19 catalog checks. The separate PostgreSQL concurrency checks and eight staff function tests passed.

The isolated form run opened 69 pages across six non-administrator roles and passed 117 checks. A separate disposable hospital supplied 82 populated role pages, signed report downloads and ten successful sign-in and sign-out checks. Chrome workflows covered the administrator’s shared room setting, a corrected patient name, a denied lookup and retry, an expired document URL, a stale invoice review and a two-person refund. The [print check](../../../scripts/test_billing_print.mjs) reconciled the resulting invoice and receipt. The laboratory run also confirmed a stale result rejection, a critical warning with zero unread messages and a handover cancelled before acceptance.

Two initial browser runs checked for content while the list was still loading. The billing test now waits for the matching search response and for the draft review dialog. The full rerun checked the resumed invoice number and MR and passed. Stale draft, stale result and occupied bed errors in the test logs are intentional conflict scenarios.

## Remaining acceptance

Repeat the blocker scenarios with the intended client and database together. Check the [database exceptions](10-database.md) on a restored copy, collect finance and clinical sign-off, and repeat the [mobile checks](09-mobile-interface.md) on physical devices. No clinical or finance reviewer approval is recorded here.
