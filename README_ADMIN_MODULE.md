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
- The Wards page manages wards; the Rooms page links rooms to a ward and records
  optional wing/area names used by clinical staff assignment checks.
- Clinical Staff Management creates and assigns Nurse, Head Nurse, and Medical
  Officer accounts. Medical Officer assignments require an active doctor
  profile for prescriber review.
- `lib/admin/pages/admin_records_page.dart` provides loading, error/retry,
  empty, search, create, update, and delete UI.

Run the app with the Supabase URL and publishable key supplied using the
`SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` Dart defines documented in `README.md`.
