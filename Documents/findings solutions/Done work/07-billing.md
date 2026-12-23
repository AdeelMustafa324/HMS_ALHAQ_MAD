[Done work](README.md) / [Original findings](../07-billing.md)

# 07 · Billing, tariffs and payments

**Ready for retest on local revision 126.** The 23 December staging deployment covered files 01–06. All transactions described below used fictional records in disposable databases.

| Issue | Change | What the local checks established |
| --- | --- | --- |
| [F21](../07-billing.md#f21) | Issue checks the draft revision and recalculates the total under lock before applying advances. | A PKR 100 discount invalidated the PKR 1,500 review. The PKR 500 advance stayed available until staff confirmed PKR 1,400. Replacing a line at the same price also invalidated review. A retry posted once. |
| [F22](../07-billing.md#f22) | Unbilled work is an estimate. Adding it to a draft binds the current tariff version, event time and unit price. | A completed procedure repriced to PKR 933 before addition kept that amount after another change. Reissuing a voided charge kept the posted rate. Historical prices with no known event retain that distinction. |
| [F23](../07-billing.md#f23) | Request a correction under **Applied Payments**. A different Billing user decides under **Billing Approvals**. | A PKR 200 refund against PKR 500 left PKR 300 applied and PKR 1,100 due. Partial credit, reapplication, reversal, overcorrection, self-approval, stale requests and replay were checked. The original allocation still prevents voiding. |
| [F24](../07-billing.md#f24) | New invoice offers the earliest open draft and shows outstanding charges. Open a particular draft from Invoices. A split needs independent approval. | Resuming reused the draft. Abandonment required a reason, kept the lines, released that draft’s claims and blocked issue. Competing issue and abandonment were tested in both orders. |
| [F25](../07-billing.md#f25) | Staff see the booking, existing fee and proposed fee. One consultation or follow-up charge is allowed across active invoices for the visit. | Duplicate, mixed and simultaneous fee attempts were rejected. A conflicting historical draft could only issue after resolving the duplicate. |
| [F26](../07-billing.md#f26) | Checkout labels today’s occupied day provisional. Billing opens the admission from **Bed Reconciliation** after Karachi midnight. | Reservation alone produced no line. Transfer used the highest occupied rate for the patient and day. A prior-day fixture produced one final charge. |
| [F27](../07-billing.md#f27) | The assigned doctor orders an active procedure from the visit department, signs it and records completion in **Procedures**. | Wrong department, inactive service, unauthorized user and repeated completion failed. Cancellation produced no charge. Concurrent completion and billing produced one unit. |
| [U03](../07-billing.md#u03) | The server assigns short INV and RCPT numbers. Staff can search original printed references. | Concurrent numbers were unique. The populated upgrade preserved old aliases and totals. The printed invoice and receipt matched the name, MR, short references, refund, remaining allocation and due amount. |

## Decisions for finance and service leads

Confirm pricing at draft addition, one visit fee without exceptions, the assigned doctor as procedure performer, and Billing as owner of next-day bed settlement. Removing an unposted line releases its estimate. An approved credit restores available advance. A reversal corrects money recorded in error. A refund records an actual payout. All three corrections and split bills require a second Billing user. The app records the decision and relies on staff to handle physical cash.

## Evidence

[Revised invoice](Screenshots/reconfirm-invoice.png) · [Request a refund](Screenshots/request-refund.png) · [Independent approval](Screenshots/approve-refund.png) · [Split draft](Screenshots/separate-draft.png) · [Bed day](Screenshots/bed-day.png) · [Procedure charge](Screenshots/procedure-charge.png) · [Invoice print](Screenshots/invoice-preview.png) · [Receipt print](Screenshots/receipt-preview.png)

[Upgrade and database tests](../../../scripts/test_billing_identity.mjs) · [Two-session tests](../../../scripts/billing_concurrency.mjs) · [Chrome](../../../scripts/test_billing_web.mjs) · [Print comparison](../../../scripts/test_billing_print.mjs) · [Upgrade instructions](../../../supabase/RUN_ORDER.md)
