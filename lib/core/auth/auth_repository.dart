// Authenticates username aliases and resolves the caller's active staff profile.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_result.dart';
import '../supabase_client.dart';
import 'staff_profile.dart';

abstract interface class AuthGateway {
  Future<AppResult<StaffProfile?>> restoreSession();
  Future<AppResult<StaffProfile>> signIn(String username, String password);
  Future<AppResult<void>> completeFirstLogin(String username, String password);
  Future<AppResult<void>> changeOwnPassword(String password);
  Future<AppResult<void>> signOut();
}

final class AuthRepository implements AuthGateway {
  const AuthRepository({this._auth});
  final GoTrueClient? _auth;
  GoTrueClient get auth => _auth ?? supabaseClient.auth;

  Future<AppFailure<T>> _clearFailedSession<T>(
    AppFailure<StaffProfile> failure,
  ) async {
    final cleanup = await signOut();
    if (cleanup is AppFailure<void>) {
      return AppFailure(
        '${failure.message} ${cleanup.message}',
        cause: cleanup.cause,
      );
    }
    return AppFailure(failure.message, cause: failure.cause);
  }

  @override
  Future<AppResult<StaffProfile?>> restoreSession() async {
    final user = auth.currentUser;
    if (user == null) return const AppSuccess(null);

    final profile = await _loadProfile(user.id);
    if (profile is AppFailure<StaffProfile>) {
      return _clearFailedSession<StaffProfile?>(profile);
    }
    return AppSuccess((profile as AppSuccess<StaffProfile>).data);
  }

  @override
  Future<AppResult<StaffProfile>> signIn(
    String username,
    String password,
  ) async {
    try {
      final normalizedUsername = username.trim().toLowerCase();
      final response = await auth.signInWithPassword(
        email: '$normalizedUsername@hms.local',
        password: password,
      );
      final user = response.user;
      if (user == null) {
        return const AppFailure('Sign-in failed. Check your credentials.');
      }

      final result = await _loadProfile(user.id);
      if (result case AppSuccess<StaffProfile>(:final data)) {
        return AppSuccess(data);
      }

      return await _clearFailedSession<StaffProfile>(
        result as AppFailure<StaffProfile>,
      );
    } on AuthException catch (error) {
      if (error.code == 'user_banned') {
        return const AppFailure(
          'This account is inactive. Contact your administrator.',
        );
      }
      return AppFailure(
        'Unable to sign in. Check your username and password.',
        cause: error,
      );
    } on Exception catch (error) {
      return AppFailure(
        'Unable to reach the authentication service. Check your connection.',
        cause: error,
      );
    }
  }

  @override
  Future<AppResult<void>> signOut() async {
    try {
      await auth.signOut();
      return const AppSuccess(null);
    } on Exception catch (error) {
      return AppFailure(
        'Sign-out could not be confirmed. Check the connection and retry. Keep this device secure until signed out.',
        cause: error,
      );
    }
  }

  @override
  Future<AppResult<void>> completeFirstLogin(
    String username,
    String password,
  ) async {
    try {
      await supabaseClient.functions.invoke(
        'complete-first-login',
        body: {'username': username, 'password': password},
      );
      return const AppSuccess(null);
    } on FunctionException catch (e) {
      return AppFailure(
        e.details is Map
            ? (e.details as Map)['error']?.toString() ?? 'Setup failed.'
            : 'Setup failed. Sign in again.',
      );
    } on Exception {
      return const AppFailure(
        'Setup could not be confirmed. Sign in again to check.',
      );
    }
  }

  @override
  Future<AppResult<void>> changeOwnPassword(String password) async {
    try {
      await supabaseClient.functions.invoke(
        'change-own-password',
        body: {'password': password},
      );
      // The workspace immediately ends the session after a successful change.
      return const AppSuccess(null);
    } on FunctionException catch (error) {
      return AppFailure(
        'Unable to change password. Please try again.',
        cause: error,
      );
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<StaffProfile>> _loadProfile(String userId) async {
    try {
      final user = (await auth.getUser()).user;
      if (user == null || user.id != userId) {
        return const AppFailure('Sign in again.');
      }
      final metadata = user.appMetadata;
      final expiry = DateTime.tryParse(
        metadata['one_time_password_expires_at']?.toString() ?? '',
      );
      final setup = metadata['must_change_password'] == true;
      if ((setup && expiry == null) ||
          (expiry != null && !expiry.isAfter(DateTime.now()))) {
        return const AppFailure(
          'One-time password expired. Ask the administrator to reset it.',
        );
      }
      // Pending users cannot read even their own profile under migration 109.
      if (setup) {
        return AppSuccess(
          StaffProfile(
            id: userId,
            username: user.email?.split('@').first ?? '',
            fullName: '',
            roles: const [],
            mustChangePassword: true,
          ),
        );
      }
      final json = await supabaseClient
          .schema('security')
          .from('profiles')
          .select(
            'id, username, full_name, roles, status, department_id, designation',
          )
          .eq('id', userId)
          .single();
      return AppSuccess(StaffProfile.fromJson(json, appMetadata: metadata));
    } on PostgrestException catch (error) {
      return AppFailure(
        'Account inactive or unavailable. Contact your administrator.',
        cause: error,
      );
    } on FormatException catch (error) {
      return AppFailure(error.message, cause: error);
    } on Exception catch (error) {
      return AppFailure(
        'Account inactive or unavailable. Contact your administrator.',
        cause: error,
      );
    }
  }
}
