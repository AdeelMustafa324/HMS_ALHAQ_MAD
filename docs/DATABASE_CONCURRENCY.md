# Manual concurrent PostgreSQL and service acceptance

The [21 December verification](VERIFICATION_2026-12-21.md) records the later hosted race tests and isolated local restore. The procedure below describes the original acceptance plan. Load testing, hosted backup recovery and a live Karachi midnight rollover still need separate evidence.

The original local review used disposable PGlite only. No local `psql`, `postgres` or Docker command was available on PATH; no real concurrent PostgreSQL sessions or hosted Supabase project were used. Run the following yourself on a disposable PostgreSQL/staging copy containing only synthetic fixtures after reviewing migrations 100-108. Do not run against production patient data.

## One supported lock order

All application command gateways, staff provisioning/status/deletion RPCs, the yearly MR allocator and critical escalation acquire transaction advisory lock `(724131,1)` via `security.command_lock()` **before** request-specific advisory locks or row locks. Nested dispatchers share the same transaction. They have no authenticated EXECUTE grant. Owner/import writers must explicitly acquire this mutex before row access; never take a row lock and then enter a command. Storage uploads use their separate immutable object policy.

The global mutex serializes writers; inner row-lock ordering cannot deadlock two supported writers because only one holds the mutex at a time. It does not prove acceptable throughput or protect unsynchronized owner SQL. Keep transactions short. Set a test lock_timeout/statement_timeout, retain request IDs on retries, and measure queueing under expected load. On a timeout or deadlock roll back the entire transaction before retrying with the same request ID; reuse it only for the identical payload.

## Two-session procedure

Prepare active synthetic receptionist, billing, doctor and nurse profiles with cleared password-change flags, two patients/visits, two approved child IPD encounters in one department, an available bed, and an issued invoice with an unpaid balance. Use fresh UUIDs/request IDs for each scenario. Replace every `<...>` placeholder below before execution. Keep all transactions open only for the duration of the test.

Session A establishes the caller and takes the command lock:

```sql
begin;
set local lock_timeout = '20s';
set local statement_timeout = '30s';
select security.command_lock(); -- owner harness only, before SET ROLE
set local role authenticated;
select set_config('request.jwt.claim.sub','<receptionist-uuid>',true);
select patient.hms_command('create_encounter',jsonb_build_object(
  'request_id','race-token-A','patient_id','<patient-A-uuid>',
  'department_id','<department-uuid>','doctor_id','<doctor-uuid>',
  'type','opd','priority','routine'));
-- Leave this transaction open while starting session B.
```

Session B uses the same transaction/session setup except it does **not** take the owner lock explicitly; its gateway acquires it. Use patient B and request_id `race-token-B`. It must wait until A commits. Commit A promptly, then let B return and commit B. Read both results as owner: tokens must be distinct for that doctor/Karachi date. Repeat using identical caller/request/payload in both sessions: there must be one visit and both results must identify it. Changing a saved request's payload must fail.

Repeat the sequence for these races, starting with A holding the lock and B entering a command while A remains uncommitted:

| Race | A / B command payloads | Expected outcome |
|---|---|---|
| Same bed | `patient.hms_command('allocate_bed', ...)` with different admitted encounter_id values but the same bed_id | A succeeds; after A commits B fails with an unavailable/already-allocated error. Exactly one active allocation references that bed. Roll back B after its expected error. |
| Same encounter/two beds | Same allocation command, same encounter_id, two different bed_id values | Exactly one active allocation survives. |
| Payment balance | `finance.hms_command('record_payment', ...)` for the same patient_id with distinct request IDs and amounts exceeding the remaining balance together | Receipts remain exact; aggregate allocations never exceed invoice total or any receipt. Excess cash remains patient advance under the supported settlement workflow. |
| Competing explicit allocations | `finance.hms_command('allocate_payment', ...)` with id = one receipt UUID, invoice_id = a same-patient issued invoice and distinct request IDs; amounts exceed available receipt/balance together | One succeeds; the other rejects over-allocation. Repeat with two receipt IDs competing for the last invoice balance. |
| Source claim | `finance.hms_command('add_charge', ...)` using one unbilled charge id and two different draft invoice_id values for that encounter | One succeeds; the other fails as no longer unbilled/already claimed. Void the unpaid issued claimant and repeat: exactly one replacement claim succeeds. |
| Yearly MR | Two `patient.hms_command('register_patient', ...)` calls with distinct full_name/request_id values | Two unique MR-year-six-digit identifiers; counter increments twice. A duplicate request increments it only once. |
| Staff status vs care | Service-role `security.set_staff_status(...)` racing with a new patient/task assignment | The second serialized action sees the first: deactivation blocks for active obligations, or later assignment rejects the inactive clinician. |
| Critical release/ack/job | Release a verified critical result while another session runs `common.escalate_critical_results()`; then acknowledge while another escalation runs | No duplicate escalation copies; doctor acknowledgment leaves no unresolved copies for the result. |

Read-only checks after each race:

```sql
select doctor_id,queue_date,token_number,count(*)
from patient.encounters where token_number is not null
group by doctor_id,queue_date,token_number having count(*)>1;
select bed_id,count(*) from patient.bed_allocations
where end_at is null and status in ('reserved','occupied')
group by bed_id having count(*)>1;
select encounter_id,count(*) from patient.bed_allocations
where end_at is null and status in ('reserved','occupied')
group by encounter_id having count(*)>1;
select claim_key,count(*) from finance.invoice_items where active_claim
group by claim_key having count(*)>1;
select p.id from finance.payments p join finance.payment_allocations a on a.payment_id=p.id
group by p.id,p.amount having sum(a.amount)>p.amount;
select id,total,paid from finance.invoice_dues where paid>total;
```

All six queries must return zero rows. Also verify expected success/error counts and that the successful IDs refer to the intended patients; absence of duplicates alone does not prove the workflow succeeded.

## Service acceptance after owner deployment

- Auth/PostgREST: test all seven real roles and both approved role pairs; deny unsupported role combinations, inactive/password-gated sessions and direct mutation/internal dispatcher access. Test actual per-schema RPC resolution and parameter names.
- Storage: with actual signed-in lab and clinician sessions, upload a lab-report object, finalize matching metadata, obtain a short-lived URL, and verify assignment-scoped reads. Reject unrelated encounters, generic lab uploads, mismatched order/result links, missing objects and overwrite/delete. Reconcile an upload whose metadata call failed before retrying.
- Critical results: ordering doctor inactive, multiple active doctors in the department, each able to see the report; release with no eligible doctor must fail clearly. Run [the cron SQL](../supabase/CRITICAL_ESCALATION_CRON.sql) separately. Inspect job_run_details over several minutes; read is not acknowledgment, and acknowledgment resolves escalation copies.
- Bed days: verify near 00:00 Karachi, occupied vs reserved, higher/lower transfer rates, discharge date and same-day readmission. Charges finalize only after the calendar day ends; confirm billing operators understand that discharge-day settlement is available the next day.
- Load: use representative synthetic row counts and `EXPLAIN (ANALYZE, BUFFERS)` on RLS queue/history/charge/search paths. Record mutex wait times, slow transactions and query plans. No load or latency claim is made by the local suite.
- Validate backup/restore and rollback notes before production.
