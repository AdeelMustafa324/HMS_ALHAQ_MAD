# HMS room and column review

24 December 2026 | Synthetic Supabase staging and the connected web app | Revision 127

The source CSV checked 27 columns. Twenty matched, two needed more precision, and five referenced fields outside the tables named in the CSV. The room number issue came from the accompanying message.

## Changes on staging

| Field | Previous storage | Current rule |
| --- | --- | --- |
| `hospital.rooms.room_number` | Text permitting labels such as A and QA-2 | Required integer from 1 through 9999, unique within a ward |
| `clinical.clinical_order_items.quantity` | numeric(10,2) | numeric(14,4) |
| `finance.invoice_items.quantity` | numeric(10,2) | numeric(14,4) |

The four-digit limit follows the former numeric room format. The add and edit forms and the save command reject signs, spaces, leading zeros, letters and decimal room numbers. Bed labels still allow letters. Older clients may send a canonical digit string. The database stores an integer.

The two labels in inactive DEMO Ward A changed from QA-1 to 1 and QA-2 to 2. The staging transaction checked the exact two IDs and old labels before conversion. The ward stayed inactive. All 22 room IDs and ward links, 57 bed links and 15 allocation links were preserved. No duplicate or out-of-range room numbers remain.

The order form and command reject excess precision. For example, 0.3333 units at PKR 500 cost PKR 166.65. Currency totals still round to two decimal places. All 41 order item quantities and 30 invoice line quantities, prices, discounts and taxes matched their pre-migration values. Precision already lost before this change cannot be reconstructed.

## Five entries marked missing

| CSV field | Finding |
| --- | --- |
| profiles.specialization | Doctor specialties are in `security.doctors.specialization`, joined to profiles by ID. All doctor rows have a specialty. |
| refunds.amount | Posted refunds use `finance.approvals.amount` with `kind = 'refund'` and `status = 'approved'`. No approval rows were present during the check. |
| expenses.amount | The current hospital schema has no expense ledger. |
| surgeries.team | The current procedure workflow has no surgical team roster. |
| surgeries.checklist | The current procedure workflow has no surgical checklist. |

Expenses and surgical theatre management were outside the existing database design. Adding empty tables would leave approval, permissions and record ownership unresolved.

## Handwritten findings

| Observation | Staging evidence and interpretation |
| --- | --- |
| Service configuration, audit changes and diagnoses | All three columns are JSONB. Configurations contain test components, audit changes store structured details and diagnoses use a list. All lab services had a configuration. The configuration and diagnosis shape checks found no unexpected types. |
| Missing audit users | 702 row events had no user ID, including 609 inserts, 90 updates and 3 deletes. Zero command events lacked a user ID. Direct database operations can lack an authenticated user. The rows alone do not establish who performed them. Keep this as an attribution gap. |
| Staff contact details | All 25 profile phone fields were empty. The column is text and validates supplied mobile numbers. Populate it only from verified contact details. |
| Directory roles | `security.staff_directory.roles` and `security.profiles.roles` are text arrays supporting combined roles. |
| Clinical note recipient and acceptance | Both handovers had a recipient. One signed handover had no recorded acceptance. Review that handover with the receiving team. Consultation and discharge notes do not require a receiving nurse. |
| Service IDs | All 24 lab items had service IDs. The 17 items without a service were 5 medication and 12 nursing task items. These can be entered without a billable service. |
| Order assignments and reviewers | All 41 item assignees and all 41 order reviewers were empty. These optional fields do not establish who performed or reviewed work. Define when an individual assignment or review is required before enforcing it. |
| MR number in dose review | `clinical.dose_review_board.mr_number` is a text identifier such as MR-2026-000001. The patient record uses the same type and preserves leading zeros. |

No staff identity, phone number, assignment, reviewer or acceptance time was inferred.

## Verification

The [read-only SQL](ROOM_AND_TYPE_CHECK.sql) checks 34 current schema fields, including replacements for two incorrect table references and additional fields from the notes. All 34 types matched. This is a type check only. The three unavailable expense and surgery fields are documented above.

- Staging passed 119 relationship checks and 11 billing reconciliation checks. All 17 rebuilt views retained their original owners, access grants and invoker settings.
- All seven staff roles passed 114 endpoint list and search checks across 82 pages. A signed-in administrator's API calls rejected seven invalid room inputs. A separate rolled-back database test covered creation, editing, zero and duplicate rejection.
- Chrome tested the compiled administrator form with simulated responses. Flutter analysis passed and all 101 tests passed. Local database tests covered migration, rollback, restore, 21 care groups, 13 laboratory and alert groups, and 12 billing and identity groups.

The connected web build is available at [Al-Haq HMS](http://127.0.0.1:5237/). The Android APK and standalone practice build were outside this deployment.
