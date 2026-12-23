[Done work](README.md) / [Original findings](../08-identity-and-data-display.md)

# 08 · Patient identity, search and technical data

**Ready for retest on local revision 126.** F06 passed the local two-session scenario. Repeat it against the intended deployment before clearing the clinical release blocker.

| Issue | Change | What the local checks established |
| --- | --- | --- |
| [F06](../08-identity-and-data-display.md#f06) | Orders reads the authorized name, MR and visit together. Refresh invalidates pending labels. The form rechecks the selected visit and submits its reviewed identity. | Reception corrected a fictional name during signing. The first confirmation sent no write. The updated name required another confirmation and matched My Patients after refresh. The server also rejected a stale reviewed identity. A delayed old response failed to replace the current label. |
| [U01](../08-identity-and-data-display.md#u01) | Unresolved references show a loading or unavailable label. Actions that need confirmed identity wait for a successful lookup. | A 3.6-second delay, denied lookup and successful retry showed no patient key. The allergy correction action stayed unavailable while waiting. Orders needed no extra encounter lookup. |
| [U14](../08-identity-and-data-display.md#u14) | Authorized search uses named fields with the same filters and sort order as browsing. Older order, note and vital sign search requests use the corresponding views. | The original S1 recheck found the displayed name in all three lists. Searches for an encounter key and the literal field name `registered_by` returned zero matches. Similar names, an unrelated doctor, visit labels, filters and offsets were checked separately. |
| [U02](../08-identity-and-data-display.md#u02) | Staff details use an explicit field list. Document summaries show report title, version, uploader, report release and upload times. Private paths are fetched on open. | Doctor, Nurse and Laboratory copied the details without a storage path or key. Opening retrieved the authorized PDF. An expired link failed and reopening created a working link. Unrelated staff could not retrieve the file. |
| [U15](../08-identity-and-data-display.md#u15) | Room and department forms explain how settings affect setup. Local fallback and suggested defaults have distinct notices. | An administrator saved capacity 3, edited it to 5 and reopened it in a new session. Reception also read 5. Flutter tests covered legacy responses and shared values overriding a fallback. |

## Evidence

[Signing interrupted](Screenshots/order-identity-change.png) · [Refreshed orders](Screenshots/orders-after-refresh.png) · [Loading](Screenshots/loading-identity.png) · [Unavailable and retry](Screenshots/unavailable-identity.png) · [Document details](Screenshots/document-doctor.png) · [Shared room](Screenshots/room-reopened.png)

[Identity migration](../../../supabase/migrations/124_patient_identity.sql) · [Order checks](../../../supabase/migrations/125_doctor_procedures.sql) · [Flutter tests](../../../test/billing_identity_test.dart) · [Database tests](../../../scripts/test_billing_identity.mjs) · [Chrome](../../../scripts/test_billing_web.mjs)
