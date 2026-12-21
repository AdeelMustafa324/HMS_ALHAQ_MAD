bool validUsername(String input, {bool existingAccount = false}) {
  final name = input.trim().toLowerCase();
  return RegExp(r'^[a-z0-9._-]{3,30}$').hasMatch(name) &&
      (existingAccount ||
          (RegExp(r'[a-z0-9]').hasMatch(name) &&
              !name.startsWith('.') &&
              !name.endsWith('.') &&
              !name.contains('..') &&
              !const ['admin', 'root', 'system', 'support'].contains(name)));
}

String? newPasswordError(String password, Iterable<String> usernames) {
  if (password.trim().isEmpty || password.length < 8 || password.length > 128) {
    return 'Use 8 to 128 characters';
  }
  final lower = password.toLowerCase();
  if (password.startsWith('Hms1!') ||
      usernames.any(
        (name) =>
            lower == name.toLowerCase() || lower == '${name.toLowerCase()}123',
      )) {
    return 'Choose a different password';
  }
  return null;
}
