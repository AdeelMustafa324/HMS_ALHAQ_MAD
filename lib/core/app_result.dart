// Shared success/failure type for repository operations and user-safe errors.
import 'package:supabase_flutter/supabase_flutter.dart';

sealed class AppResult<T> {
  const AppResult();
}

final class AppSuccess<T> extends AppResult<T> {
  const AppSuccess(this.data);

  final T data;
}

final class AppFailure<T> extends AppResult<T> {
  const AppFailure(this.message, {this.cause});

  final String message;
  final Object? cause;
}

String userFriendlyError(Object error) {
  if (error is PostgrestException) {
    return error.message;
  }
  if (error is AuthException) {
    return error.message;
  }
  return 'Something went wrong. Please try again.';
}

/// Receipt from a committed workflow command. Keep reference keys out of display text.
final class CommandSaved extends AppSuccess<void> {
  const CommandSaved(
    this.id, {
    this.existingTicket = false,
    this.resumedDraft = false,
  }) : super(null);
  final String id;
  final bool existingTicket, resumedDraft;
}

final class IssuedCredentials extends AppSuccess<void> {
  const IssuedCredentials(this.username, this.password) : super(null);
  final String username, password;
}
