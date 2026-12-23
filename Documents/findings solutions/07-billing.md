[All findings](README.md) / [Retest plan](11-retest-plan.md)

# Billing, tariffs and payments

Make every amount traceable from the service or stay to the invoice and receipt. Preserve posted history, keep care independent of payment and surface charges that are still provisional.

| ID | Priority | Finding |
| --- | --- | --- |
| [F21](#f21) | P1 | Invoice issuance can use a different total from the one reviewed |
| [F22](#f22) | P1 | Changing the tariff also changes already performed unbilled work |
| [F23](#f23) | P1 | Correction stops once money has been allocated |
| [F24](#f24) | P2 | Unused invoice drafts accumulate |
| [F25](#f25) | P2 | One visit can receive consultation and follow-up fees together |
| [F26](#f26) | P2 | Discharge-day charges are unavailable at checkout |
| [F27](#f27) | P2 | Configured procedures have no standard order-to-charge route |
| [U03](#u03) | P1 | Invoice and receipt numbers are database keys in disguise |

## F21

**Invoice issuance can use a different total from the one reviewed**

**P1** · Record integrity · Billing → Invoices → Issue invoice, Invoice Lines → Set discount

**Issue**

The line read as PKR 1,500. A PKR 100 discount was entered before issue. Issue succeeded for PKR 1,400 without a new confirmation. This was a sequential command test.

**Reproduce**

Read the draft lines as one billing session would. Change a discount before issuing the invoice using its original ID.

**Proposed solution**

Return a draft revision with the reviewed invoice lines and total. Change it on additions, removals, price edits, discounts and tax changes. Require that revision at issue time and compare it under the invoice lock. Recalculate the payable amount on the server. If it changed, reopen review before posting or applying any advance.

**Acceptance test**

Read PKR 1,500, change a discount in another session and issue from the old dialog. Expect no issue or allocation. Review PKR 1,400 and issue exactly once. Also replace one line with a different line of the same price to prove the check covers more than the total.

**Evidence** · Local scenarios **B6**

**Source** · [workflow_form.dart L293–325](../../lib/workspace/workflow_form.dart#L293-L325), [workflow_form.dart L491–536](../../lib/workspace/workflow_form.dart#L491-L536), [workflow_form.dart L1263–1287](../../lib/workspace/workflow_form.dart#L1263-L1287) · [102_workflow_commands.sql L353–374](../../supabase/migrations/102_workflow_commands.sql#L353-L374)

## F22

**Changing the tariff also changes already performed unbilled work**

**P1** · Pricing policy · Administrator → Services and Prices → Billing → Unbilled Charges

**Issue**

The unbilled price increased by PKR 333. The query reads the current price. A line already added to an invoice has its own snapshot. Which date determines the charge needs an explicit decision.

**Reproduce**

Find a completed unbilled lab item. Change its service price, then read the same item again.

**Proposed solution**

Have finance select the binding tariff event, such as order, performance or billing. Keep effective-dated prices and retain the chosen version, event time and unit price with the billable source. Use the same price in the unbilled view and invoice command. Keep historical totals intact.

**Acceptance test**

Change a price before and after the approved event. Verify the displayed and invoiced amounts follow the selected policy, including work done before a price update and a reissued invoice.

**Evidence** · Local scenarios **B4**

**Source** · [108_database_hardening.sql L206–211](../../supabase/migrations/108_database_hardening.sql#L206-L211) · [102_workflow_commands.sql L348–352](../../supabase/migrations/102_workflow_commands.sql#L348-L352)

## F23

**Correction stops once money has been allocated**

**P1** · Missing workflow · Billing → Invoices → Void invoice and Collect Payment

**Issue**

The paid invoice cannot be voided. The command explicitly defers reversals and refunds. This is a deliberate guard with no compensating workflow in the current app.

**Reproduce**

Issue an invoice and apply PKR 500, then try to reverse an incorrect entry through the available actions.

**Proposed solution**

Agree who may request and approve reversals, credits and cash refunds. Add a separate transaction linked to the original receipt, affected allocations and reason. Enforce the remaining reversible amount, prevent duplicate posting and reconcile outstanding balances, patient advances and cash movement. Keep the paid-invoice void guard.

**Acceptance test**

Apply PKR 500, then process partial and remaining corrections through the approved route. Verify unauthorized and excessive reversals fail. Retries must produce one adjustment, a consistent balance and an intact original receipt.

**Evidence** · Local scenarios **B2**

**Source** · [catalog.dart L435–473](../../lib/workspace/catalog.dart#L435-L473), [catalog.dart L1922–1969](../../lib/workspace/catalog.dart#L1922-L1969) · [workspace_shell.dart L958–966](../../lib/workspace/workspace_shell.dart#L958-L966) · [102_workflow_commands.sql L357–365](../../supabase/migrations/102_workflow_commands.sql#L357-L365)

## F24

**Unused invoice drafts accumulate**

**P2** · Missing workflow · Billing → Invoices → New invoice

**Issue**

A second draft was accepted. Void applies only to issued invoices. Removing a line leaves the draft. An empty draft can be left behind. No empty draft was found on staging.

**Reproduce**

Create a draft for an open visit, try to discard the mistaken draft and create another for the same visit.

**Proposed solution**

When a visit already has drafts, show the outstanding charges and offer Resume. Allow a separate draft for an approved split bill. Add a reasoned Abandon draft command that locks the draft, releases only its own claims, preserves the history and blocks subsequent issue.

**Acceptance test**

Create two drafts and assign a charge to one. Abandon it and verify its source is available once, the other draft is unchanged and the abandoned draft cannot be posted. Race an issue attempt against abandonment.

**Evidence** · Local scenarios **B5**

**Source** · [catalog.dart L1922–1997](../../lib/workspace/catalog.dart#L1922-L1997) · [102_workflow_commands.sql L345–365](../../supabase/migrations/102_workflow_commands.sql#L345-L365)

## F25

**One visit can receive consultation and follow-up fees together**

**P2** · Pricing policy · Billing → Invoices → Add consultation charge

**Issue**

The exact duplicate failed. Two distinct consultation codes were accepted and issued for PKR 2,400. No such combination was found on staging. This needs a tariff policy decision.

**Reproduce**

Add a consultation, try the same service twice, then add the department’s separate follow-up service to the same visit.

**Proposed solution**

Ask finance which fee classes are mutually exclusive and what exceptions require approval. Show booking, existing consultation charges and proposed service together. At addition and issue, check the approved combination across non-void invoices for the encounter. Keep the existing exact-duplicate guard.

**Acceptance test**

Try the same consultation code twice, then a consultation and a follow-up code on one visit and on separate drafts. The first duplicate must fail. Every distinct combination must follow the documented tariff rule, including authorized exceptions.

**Evidence** · Local scenarios **B1**

**Source** · [106_completion_workflows.sql L201–209](../../supabase/migrations/106_completion_workflows.sql#L201-L209) · [catalog.dart L1933–1943](../../lib/workspace/catalog.dart#L1933-L1943)

## F26

**Discharge-day charges are unavailable at checkout**

**P2** · Pricing policy · Doctor → Discharge → Receptionist → Release bed → Billing → Unbilled Charges

**Issue**

Zero bed-day lines were available. The documented highest-daily-rate rule finalizes after local midnight. The checkout screen gives no indication that another line may arrive.

**Reproduce**

Occupy and release a bed on the same Karachi calendar day. Inspect available bed charges immediately.

**Proposed solution**

Keep the existing highest-rate-per-patient-per-Karachi-day rule unless finance changes it. Label the current day provisional at discharge. Put unresolved days on a next-day reconciliation list and link the final line back to the admission. Show who will settle an outstanding balance. Do not present an estimate as an issued charge.

**Acceptance test**

Discharge on the occupied date. Expect a visible provisional entry. After local midnight expect exactly one final charge for that patient and day, including a higher-rate transfer. A reservation without occupancy must produce no bed charge.

**Evidence** · Local scenarios **B3**

**Source** · [108_database_hardening.sql L212–224](../../supabase/migrations/108_database_hardening.sql#L212-L224) · [FEATURE_WORKFLOWS.md L64](../../docs/FEATURE_WORKFLOWS.md#L64)

## F27

**Configured procedures have no standard order-to-charge route**

**P2** · Missing workflow · Administrator → Services and Prices → Doctor → Order Items → Billing

**Issue**

There were four active procedure definitions on staging. The form offers lab, medication and nursing task orders. Only lab items expose the service picker. The billed lines sampled contained no procedures. This is a catalog gap.

**Reproduce**

Create or inspect a procedure service, then check order types, item service choices and invoice actions.

**Proposed solution**

Confirm whether procedures are in scope. If enabled, define an authorized request, performer, completion event, cancellation and charge mapping before exposing the service. Extend the allowed order types and role-specific worklist together. Create one billable source on completion. Otherwise mark the catalog entries unavailable for ordering.

**Acceptance test**

Try one active and one inactive procedure. Only supported eligible services are selectable. Confirm cancellation creates no claim and duplicate completion cannot produce two charges. Check ordinary lab and nursing orders are unchanged.

**Evidence** · Source and catalog review · Database [D09](10-database.md#d09)

**Source** · [catalog.dart L655–671](../../lib/workspace/catalog.dart#L655-L671), [catalog.dart L729–759](../../lib/workspace/catalog.dart#L729-L759), [catalog.dart L1147–1163](../../lib/workspace/catalog.dart#L1147-L1163) · [workflow_form.dart L692–700](../../lib/workspace/workflow_form.dart#L692-L700), [workflow_form.dart L1271–1276](../../lib/workspace/workflow_form.dart#L1271-L1276) · [108_database_hardening.sql L206–211](../../supabase/migrations/108_database_hardening.sql#L206-L211)

## U03

**Invoice and receipt numbers are database keys in disguise**

**P1** · Technical data · Billing → Invoices, Invoice Lines, Dues and Collect Payment, Receptionist → Collect Payment

**Issue**

All 30 invoices and 23 receipts matched. The 36- or 37-character reference wraps and repeats. Invoice Lines shows the code without a patient name. All five role pages showed long tokens at both widths.

**Reproduce**

Inspect the first card on each page. Compare the reference with its row ID after removing hyphens and adding the prefix.

**Proposed solution**

Generate unique human-facing invoice and receipt references on the server using a controlled sequence and distinct prefixes. Preserve internal UUIDs and historical printed references. Resolve legacy aliases during search. Show MR, patient, amount in PKR and the short reference on lines, receipts, dues and printouts.

**Acceptance test**

Create simultaneous invoices and receipts. Verify uniqueness and search by both current and historical reference. Match each printed total to its record. On narrow screens confirm the reference appears once and does not push patient context off screen.

**Evidence** · Screen review · Database [D01](10-database.md#d01)

**Source** · [102_workflow_commands.sql L320–325](../../supabase/migrations/102_workflow_commands.sql#L320-L325), [102_workflow_commands.sql L345–347](../../supabase/migrations/102_workflow_commands.sql#L345-L347) · [catalog.dart L435–447](../../lib/workspace/catalog.dart#L435-L447), [catalog.dart L1922–2006](../../lib/workspace/catalog.dart#L1922-L2006) · [schema_repository.dart L12–31](../../lib/core/repositories/schema_repository.dart#L12-L31)

[Back to the index](README.md)
