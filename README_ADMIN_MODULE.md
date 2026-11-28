# Al-Haq HMS Admin Module

The root Flutter Admin module uses Supabase-backed repositories for dashboard,
staff, doctors, rooms, insurance providers, and other administrative records.

## Data flow

- `lib/admin/admin_module.dart` maps Admin routes to record definitions.
- `lib/admin/controllers/admin_records_controller.dart` manages loading and CRUD
  state for the generic Admin records screens.
- `lib/core/repositories/admin_repository.dart` is the Supabase data boundary.
  Doctor, room, and insurance searches are executed against their database
  tables; create and update operations use the same repository.
- `lib/admin/pages/admin_records_page.dart` provides loading, error/retry,
  empty, search, create, update, and delete UI.

Run the app with the Supabase URL and publishable key supplied using the
`SUPABASE_URL` and `SUPABASE_KEY` Dart defines documented in `README.md`.
