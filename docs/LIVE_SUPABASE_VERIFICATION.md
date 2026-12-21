# Live Supabase verification

Checked 16 December 2026 (Asia/Karachi), using the project configured in the local `.env` and public-only `.env.flutter`. Their project URLs and public keys match; the Flutter schema marker is `staff_v2`. The exact non-secret project hostname is recorded in [the evidence JSON](LIVE_SUPABASE_VERIFICATION.json).

**Result: the live project is reachable, but application integration is blocked.** These are current HTTP observations, not local mock results. No remote configuration, database records, staff identities or files were changed. No patient rows, stored file contents or Auth user records were fetched. Keys are not included in this evidence.

## Observed results

| Check | Live result | Meaning |
|---|---|---|
| Auth health with configured server key | HTTP 200 | Auth endpoint is reachable. |
| Auth settings with configured publishable key | HTTP 200 | Publishable key is accepted for this Auth endpoint; this is not a user login test. |
| Default REST metadata | HTTP 200; only `/` advertised | Default API metadata exposes no application routes. |
| `security` | HTTP 406, `PGRST106`, `Invalid schema: security` | Schema is not accepted by the Data API. |
| `hospital` | HTTP 406, `PGRST106` | Schema is not accepted by the Data API. |
| `patient` | HTTP 406, `PGRST106` | Schema is not accepted by the Data API. |
| `clinical` | HTTP 406, `PGRST106` | Schema is not accepted by the Data API. |
| `laboratory` | HTTP 406, `PGRST106` | Schema is not accepted by the Data API. |
| `finance` | HTTP 406, `PGRST106` | Schema is not accepted by the Data API. |
| `common` | HTTP 406, `PGRST106` | Schema is not accepted by the Data API. |
| `create-staff`, `reset-password`, `set-staff-status`, `delete-staff`, `change-own-password` | Each GET returns HTTP 404, `NOT_FOUND` | Required function routes were not found on the configured project. A deployed version of these handlers should reject GET with HTTP 405. |
| `patient-documents` bucket configuration | HTTP 200; private; 10,485,760-byte limit; PDF/JPEG/PNG MIME types | Bucket configuration matches migration 105. Object policies and signed-URL access are not established by this check. |

## SQL Editor results supplied by the owner

On 16 December the owner supplied all 18 summary rows: **16 passed, two failed**. This is owner-supplied catalog evidence, separate from the agent's HTTP probes.

- All 33 application tables exist with RLS enabled; all checked views use security-invoker behavior.
- All seven gateways exist and are executable by authenticated users, not anon; the checked internal/staff functions have the intended execute restrictions.
- `finance.invoices.created_by` is a required UUID with the expected profile FK. The prior column error is resolved.
- All installed foreign keys are validated; the two hardening tables and private bucket configuration pass.
- There are **153 foreign keys instead of 89** (64 excess), and **13 have a delete action other than RESTRICT**. The aggregate results do not identify the constraints or their exact actions and do not prove that every expected relationship matches.

Pre-existing constraints may have remained alongside those created by the migrations. Additional count alone does not establish that all extras are redundant; non-RESTRICT is not synonymous with CASCADE. Run [FOREIGN_KEY_REVIEW.sql](FOREIGN_KEY_REVIEW.sql) to list additional, changed or missing named constraints, actual delete/update actions, definitions and duplicate relationship counts. No constraint removal is proposed until those definitions are available. RLS being enabled alone does not prove each installed policy is correct.

## Required setup and verification

1. The owner supplied the summary SQL results above. In the same project, run [FOREIGN_KEY_REVIEW.sql](FOREIGN_KEY_REVIEW.sql) and retain its result rows so the excess/different foreign keys can be assessed. The configured API credentials cannot execute arbitrary SQL and no direct database or management credential is available locally.
2. In Supabase API settings, add `security`, `hospital`, `patient`, `clinical`, `laboratory`, `finance`, and `common` to **Exposed schemas**, preserving any other intentionally exposed schemas. Schema creation and Data API exposure are separate steps. Keep this project's existing least-privilege grants; the generic documentation's broad sample grants are not the HMS permission contract. See [Supabase custom-schema documentation](https://supabase.com/docs/guides/api/using-custom-schemas).
3. Deploy the five existing functions from `supabase/functions/` to the same project, including their shared helper. Preserve the repository's function configuration and configure the server-only `HMS_SUPABASE_SECRET_KEY` in the deployed function environment. The repository disables the platform JWT check because the handler verifies the caller explicitly. No function secret configuration could be verified while the routes return 404. See [Supabase function deployment documentation](https://supabase.com/docs/guides/functions/deploy).
4. Recheck metadata and function guards, then verify real staff login, password change, per-schema RPCs, role restrictions and private documents with synthetic fixtures. Do not infer access correctness from server-key success; service credentials bypass ordinary user RLS.
5. Verify the separately configured critical escalation job and its execution history. SQL migrations alone do not establish a running schedule. Complete the remaining [service/concurrency acceptance](DATABASE_CONCURRENCY.md).

Do not replay migrations 100-108 to resolve these API/deployment errors. They do not establish missing database tables; the detailed constraint and policy comparison remains pending. No remote repair or deployment was performed during verification.

## Relationship to the local review

The [15 December project review](PROJECT_REVIEW.md) remains the evidence for passing local tests and the six open application findings. This live check adds confirmed integration blockers; it does not change those local test results or close the pending catalog, RLS, service, printing, device or backup checks.
