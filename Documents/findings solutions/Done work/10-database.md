[Done work](README.md) / [Original database observations](../10-database.md)

# 10 · Database review

**Local revision 126.** The [read-only review](../../../docs/FINDINGS_RECHECK.sql) calculates 19 counts for D01–D11 in one statement. Its output contains issue numbers, categories, metric names and counts. It was exercised on a disposable database. The counts from the 23 December staging audit remain historical.

Run the review on a restored copy at 126 as the database owner. Inventory rows describe activity. Review rows direct a person to inspect a workflow. A zero count may mean no eligible cases existed. Counts can overlap and should not be added together.

| Observations | Evidence and interpretation | Follow-up |
| --- | --- | --- |
| [D01](../10-database.md#d01) | Short reference checks and [billing reconciliation](../../../docs/BILLING_RECONCILIATION.sql) cover format and alias collisions. The populated upgrade retained original invoice and receipt numbers. | Compare actual printed references, amounts and original allocations after upgrade. |
| [D02](../10-database.md#d02), [D03](../10-database.md#d03) | The list excludes private path columns. A test inserted a file uploaded 24 hours after report release with no separate document release. Doctor and Laboratory saw the correct dates and version. An unrelated doctor could not see it. | Keep the private object metadata. Do not infer document release times. |
| [D04](../10-database.md#d04), [D05](../10-database.md#d05) | The query separates signed treating notes from recorded exceptions and checks for linked follow-up requests. An unrelated later appointment does not count. | Clinical staff must review the two historical visits without notes and eight earlier follow-up dispositions identified in the original audit. No retroactive notes or bookings were created. |
| [D06](../10-database.md#d06), [D07](../10-database.md#d07) | Count distinct admissions awaiting placement separately from placed or ended stays with unread messages. Separate reserved and occupied cases without active nurse membership. | Review the receiving ward roster and assignment timing. Keep each recipient’s personal read status. |
| [D08](../10-database.md#d08) | The missing-text count cannot assess the clinical applicability of numeric limits. Historical report definitions remain attached to their versions. | The laboratory owner should review definitions, units and applicability. No ranges were inferred. |
| [D09](../10-database.md#d09) | Active procedure definitions and completed items awaiting billing are counted separately. The billing tests cover authorization, cancellation and duplicate completion. | Confirm the intended department, performer and price of each procedure. |
| [D10](../10-database.md#d10) | The check covers both a positive flag without details and active details without a positive flag. | Confirm missing details clinically and keep the warning until resolved. |
| [D11](../10-database.md#d11) | Compare scheduled end times with the database clock. The reception workflow tests cover expired slots and recovery. | Reception records the outcome. Elapsed time alone cannot establish attendance. |

[Care scenarios](../../../scripts/test_care_transitions.mjs) · [Laboratory date and access test](../../../scripts/test_results.mjs) · [Billing, identity and report tests](../../../scripts/test_billing_identity.mjs) · [Upgrade instructions](../../../supabase/RUN_ORDER.md)
