// Server-only credentials. The reserved prefix prevents reuse during setup.
export function oneTimePassword() {
  const bytes = crypto.getRandomValues(new Uint8Array(18));
  return 'Hms1!' + Array.from(bytes, value => value.toString(16).padStart(2, '0')).join('');
}
