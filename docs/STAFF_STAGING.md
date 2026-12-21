# Staff onboarding staging checklist

See the [API lifecycle results](itrations/05.md) and [Chrome lifecycle results](itrations/10.md). A full 72-hour wall-clock expiry was not observed. Use separate synthetic fixtures for further resets.

Use synthetic staff and a test project. Record outcomes without credentials, session tokens or clipboard contents.

1. Verify migration 109, the seven exposed schemas and all seven deployed functions. Run bootstrap twice. Confirm only one administrator exists. Sign in as admin with the one-time password shown in the private bootstrap terminal and complete setup. Verify the second invocation produces no password.
2. Create a department. Add a doctor with specialization and unique registration, then a receptionist. Verify each dialog shows both copy actions once. Confirm case-only duplicates fail and a duplicate doctor registration leaves no Auth user or profile.
3. Sign in separately as each new user. Check that the original session cannot read profiles, patients, documents or messages or run commands. Test reserved and taken names, weak passwords and a mismatched confirmation. Complete setup with a different username and password.
4. Confirm sign-out and the account-ready message. Verify old aliases fail and new credentials open only the intended workspaces. Test normal password change and administrator rename.
5. Keep a second browser session open. Reset a user and verify the old session cannot read data or complete setup. Check the new 72-hour expiry and repeat setup. Deactivate an idle account and verify sign-in is refused. Active work and historical deletion guards must still apply.
6. Leave a pending test credential until after its expiry. Check the reset message, verify the setup endpoint refuses it and confirm table access remains blocked. Reset again and verify recovery.
7. Check create, issue, failed setup, completion with both usernames and reset audit events. Confirm no credentials or tokens appear. Verify a non-admin cannot create, reset or rename. Exercise a real Auth rollback using a conflicting doctor registration and inspect both Auth and profile state.
