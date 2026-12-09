# Apply the HMS schema in a new Supabase test project

This script is for a **new, disposable test project only**. It creates the HMS
tables, indexes, policies, triggers, and summary views. It does not create an
Auth user or seed a password.

1. Create a new Supabase project and open **SQL Editor**.
2. Open `supabase/all_migrations.sql` in this repository and copy its complete
   contents into a new SQL Editor query.
3. Run the query once. Do not also run migrations `001`–`006`; they are the
   source sections already combined into the script.
4. Run `supabase/migrations/007_consultant_encounter_isolation.sql` after the
   base schema to apply consultant ownership policies and clinical records.
5. Run `supabase/migrations/008_laboratory_queue_results.sql` after migration
   007 to enable the shared laboratory queue and database-validated result
   writes.
6. Run `supabase/migrations/009_doctor_account_linking.sql` to enforce
   consultant-to-doctor links and add optional doctor registry fields.
7. Run `supabase/migrations/010_clinical_staff_accounts.sql` to add clinical
   staff account roles, ward/room/department assignments and administrator RLS.
8. Run `supabase/migrations/011_clinical_care_workflows.sql` to add
   assignment-scoped inpatient charting, medication administration records,
   Head Nurse requests, and prescriber review/order creation.
9. Run `supabase/migrations/012_doctor_records_and_weekly_shifts.sql` to add
   private doctor identifiers/licence storage, recurring weekly staff shifts,
   and Medical Officer doctor-account linking.
10. Review the SQL Editor result for errors before using the schema.
11. Run `supabase/migrations/013_ward_capacity_setup.sql` to add the Admin ward
    capacity form, room/bed generation, and per-bed daily fees.
12. Run `supabase/migrations/014_nurse_bed_ranges_and_head_nurse_ward.sql` to
    require inclusive ward-wide bed ranges for active Nurses and enforce one
    active Head Nurse assignment per ward. Resolve duplicate active Head Nurse
    assignments first; the migration does not delete staff assignments.
13. Before applying audit fixes, run the read-only queries in
    `guide/11_DIAGNOSTIC_SQL.txt` on the test project. Review duplicate CNICs,
    admission/visit mismatches and legacy phone/ID formats. Migration 015
    accepts blank, 13-digit or fully dashed CNICs and Pakistani mobile numbers
    beginning with 03, 923 or +923. Resolve other formats with the record owner.
14. Run `supabase/migrations/015_patient_identity_and_admissions.sql`. It
    canonicalizes recognized identifiers, validates admission ownership,
    protects encounter history, and grants reception access to its own prints.
    A validation failure rolls back the entire file.
15. Run `supabase/migrations/016_atomic_patient_registration.sql` before using
    the updated registration form. It saves the patient, encounter and selected
    inpatient bed in one transaction and returns the MR number and OPD token.
16. Run `supabase/migrations/017_lab_writes_and_clinical_audit.sql` before
    using the updated Laboratory alert screen. It closes direct Lab-role writes,
    serializes result submission, and audits changes to clinical and staffing
    tables added after migration 006.
17. Run `018_invoice_settlement.sql` from the migrations folder. Reconcile
    legacy totals, statuses and completed payments first. The cashier records
    refunds as negative ledger entries so net revenue includes reversals.
18. Run `019_reception_queue_and_validation.sql`. Review legacy ward layouts,
    non-finite vitals and closure dates first. Existing cancellation timestamps
    move from discharged_at to cancelled_at. Earlier closure actors are unknown.
19. Run `020_service_invoice_items.sql`. Review historical invoice line sums
    first. Configure active fee schedules for lab tests and procedure checklists
    in Admin. Only new billable events with effective configured prices generate
    charges. Historical services and unpriced events require reconciliation.

Before migration 014, check for duplicate active Head Nurse ward assignments:

```sql
select ward_id, count(*) as active_head_nurse_assignments
from public.clinical_staff_assignments
where assignment_role = 'head_nurse'
  and is_active
group by ward_id
having count(*) > 1;
```

No rows means there are no duplicates. A migration statement that succeeds
without returning rows is also expected; DDL statements do not return data.

The script seeds the role names and the eight lab test names already present in
the app. Lab parameter reference and critical ranges are intentionally unseeded
and require clinical verification.

Migration 010 adds Nurse, Head Nurse and Medical Officer accounts to
`staff_profiles`. Deploy the updated `create-staff` Edge Function before
creating these accounts. Nurse accounts require an active Head Nurse assignment
that covers the nurse's scope; create the Head Nurse and ward assignment first.
Migration 011 requires rooms to be linked to wards; use the Admin Wards and
Rooms pages to configure ward, room, and wing data. Active inpatient records
must have an active admission linked to the encounter. Medical Officers need an
active doctor profile in their assigned department before they can approve
medication or lab requests. Nursing chart entries are append-only. A Head
Nurse's medication-change request is not a prescription until a Consultant or
assigned Medical Officer approves it.
Migration 012 creates the private `doctor-licenses` Storage bucket. It also
requires deploying the updated `create-staff` Edge Function so new clinical
accounts can save recurring shifts. The migration requests a PostgREST schema
cache reload; if Admin still reports missing relationships or functions, run
`NOTIFY pgrst, 'reload schema';` in SQL Editor and refresh the app.

Migration 013 lets an Admin create a General ward with 1–50 beds, or a Room
Ward with 1–10 rooms and one or two beds per room. It stores a daily fee on
each bed and creates the ward, rooms, and beds in one database transaction.
General ward beds are grouped under a system-created capacity room because
the existing admission schema associates beds with rooms. Active staff,
including receptionists and consultants, retain the existing read access to
wards, rooms, and beds; admissions remain restricted by their existing role
policies. An active admission snapshots its selected bed's daily fee. On
discharge, a separate unpaid invoice is created with one item for the
inclusive Asia/Karachi calendar days of the stay (minimum one day). The
Receptionist Billing & Invoice view displays the generated itemized charge.
Migration 014 records ordered bed-range endpoints for Nurse assignments across
rooms in a ward, rejects overlapping active Nurse ranges, and limits each ward
to one active Head Nurse. Update existing active Nurse assignments with a
start/end range in Clinical Staff Management after applying the migration. If
legacy ward-wide Nurse assignments overlap, temporarily deactivate them, set
non-overlapping ranges, then reactivate them. To replace a ward's Head Nurse,
temporarily deactivate its Nurse assignments, deactivate the current Head
Nurse assignment, add the replacement, then reactivate the Nurses with the
replacement selected.

Do not paste any service-role or secret API key into this script. The SQL Editor
executes with database-owner privileges. Verify role-specific RLS using an
authenticated test client with a receptionist account; a SQL Editor query is
not a valid receptionist RLS test.

This project has not been configured or migrated by this repository. Do not run
this script against a production database.
