# Documentation index

Start with the [build log](itrations/00.md), [current web verification](VERIFICATION_2026-12-21.md) and [demo guide](../DEMO.md). Findings dated 15 to 18 December and the earlier 21 December preview describe earlier states of the project.

[Live demo recovery guide](LIVE_TEST_SOLUTIONS.md) covers the confirmed CLI and app project mismatch, all seven function routes and the verification sequence.

See [21 December verification](VERIFICATION_2026-12-21.md) for the current status. The earlier reviews below describe past findings.

| Document | Purpose |
|---|---|
| [WEB_STAGING_CHECK.sql](WEB_STAGING_CHECK.sql) | Read-only checks for the installed web release, including private storage, role grants and escalation scheduling. |
| [STAFF_STAGING.md](STAFF_STAGING.md) | Manual acceptance for migration 109 and the seven staff functions. |
| [LIVE_SUPABASE_VERIFICATION.md](LIVE_SUPABASE_VERIFICATION.md) | Earlier HTTP observations and recovery steps. |
| [PROJECT_REVIEW.md](PROJECT_REVIEW.md) | Earlier whole-project review. |
| [FOREIGN_KEY_REVIEW.sql](FOREIGN_KEY_REVIEW.sql) | Read-only comparison of excess, changed or missing foreign keys against the local reference. |
| [POST_MIGRATION_CHECK.sql](POST_MIGRATION_CHECK.sql) | Read-only summary checks for the installed database. |
| [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) | Delivered scope and remaining acceptance work. |
| [FEATURE_WORKFLOWS.md](FEATURE_WORKFLOWS.md) | Existing UI workflows and distinction from backend-only capabilities. |
| [DATABASE_FIXES.md](DATABASE_FIXES.md) | F01-F22 database repairs and regression mapping. |
| [DATABASE_AUDIT.md](DATABASE_AUDIT.md) | Historical pre-fix findings; not the current readiness report. |
| [DATABASE_AUDIT_EVIDENCE.json](DATABASE_AUDIT_EVIDENCE.json) | Regenerated local database regression results. |
| [schema_contract.json](schema_contract.json), [SCHEMA_CONSTRAINTS.json](SCHEMA_CONSTRAINTS.json) | Locally generated 33-table, 89-FK schema reference. |
| [DATABASE_CATALOG_REVIEW.sql](DATABASE_CATALOG_REVIEW.sql) | Detailed read-only installed columns, policies, grants, constraints and triggers. |
| [DATABASE_ORPHAN_CHECK.sql](DATABASE_ORPHAN_CHECK.sql) | Read-only orphan diagnostics; does not authorize cleanup. |
| [DATABASE_CONCURRENCY.md](DATABASE_CONCURRENCY.md) | Real-session, service, load and recovery acceptance procedures. |

[Migration run order](../supabase/RUN_ORDER.md) remains reference material for fresh installations. The recorded migration-100 failure involved a pre-existing empty invoice table missing `created_by`; compare installed definitions before making further schema changes.
