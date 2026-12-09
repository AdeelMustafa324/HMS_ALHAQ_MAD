AL-HAQ HMS AUDIT GUIDE
=====================
Generated: 2026-12-03
Project ref: ibuohbmfufwgmmzizqax
Audit type: static, read-only repository review plus REST reachability probe

HOW TO READ THIS GUIDE
---------------------
Each finding has one home file and a stable ID. Other files refer to that ID
instead of repeating the finding. Severity is CRITICAL, HIGH, MEDIUM, or LOW.
Paths are relative to the project root. Evidence describes repository content,
not an assumed deployed state.

SCOPE REVIEWED
--------------
Read end-to-end: all 64 Dart files under lib/, all four test files, and
scripts/bootstrap_admin.mjs. Reviewed all 14 numbered migrations, the combined
001-006 migration script, all Supabase Edge Functions, config.toml, and the
SQL Editor deployment notes.

Also read README.md, README_ADMIN_MODULE.md, PROJECT_REFERENCE.txt,
instructions.txt, pubspec.yaml, package.json, and analysis_options.yaml.
The lib/, test/, scripts/, and Supabase file inventories were enumerated.
Generated build output, dependency caches, and platform-generated files were
not treated as application source.

HOW THE AUDIT WAS DONE
----------------------
Workflows were traced from Flutter screens through repositories and database
objects, including RLS policies and RPCs defined in migrations. Migration
001-014 is treated as the intended schema. Code and policy findings cite the
relevant paths and lines; migration-only claims are not presented as live facts.

A REST API schema request was attempted using the configured public key and
the configured secret key without printing either value. Both requests returned
HTTP 401. Therefore no live table existence, row counts, column presence,
constraints, indexes, policies, triggers, or function grants were verified.
Ready-to-run, read-only SQL checks are in 11_DIAGNOSTIC_SQL.txt.

WHAT COULD NOT BE VERIFIED
-------------------------
The deployed migration state, live RLS/catalog state, production data quality,
Edge Function deployment and secrets, and real role-specific persistence are
UNVERIFIED because the REST endpoint rejected both keys. The SQL Editor was not
accessed. No migration, SQL statement, test suite, or deployment command was run.
Findings requiring deployed-state confirmation say so explicitly.

No secret values, passwords, bearer tokens, or API keys are included in this
guide. Only configuration variable names may be mentioned.
