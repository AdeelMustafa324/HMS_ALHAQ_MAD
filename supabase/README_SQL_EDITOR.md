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
7. Review the SQL Editor result for errors before using the schema.

The script seeds the role names and the eight lab test names already present in
the app. Lab parameter reference and critical ranges are intentionally unseeded
and require clinical verification.

Do not paste any service-role or secret API key into this script. The SQL Editor
executes with database-owner privileges. Verify role-specific RLS using an
authenticated test client with a receptionist account; a SQL Editor query is
not a valid receptionist RLS test.

This project has not been configured or migrated by this repository. Do not run
this script against a production database.
