// Authenticates username aliases and resolves the caller's active staff profile.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_result.dart';
import '../supabase_client.dart';
import 'staff_profile.dart';

abstract interface class AuthGateway {
  Future<AppResult<StaffProfile?>> restoreSession();
  Future<AppResult<StaffProfile>> signIn(String username, String password);
  Future<AppResult<void>> changeOwnPassword(String password);
  Future<AppResult<void>> signOut();
}

final class AuthRepository implements AuthGateway {
  const AuthRepository();

  @override
  Future<AppResult<StaffProfile?>> restoreSession() async {
    final user = supabaseClient.auth.currentUser;
    if (user == null) return const AppSuccess(null);

    final profile = await _loadProfile(user.id);
    if (profile is AppFailure<StaffProfile>) {
      await supabaseClient.auth.signOut();
      return AppFailure(profile.message, cause: profile.cause);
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
      final response = await supabaseClient.auth.signInWithPassword(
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

      await supabaseClient.auth.signOut();
      final failure = result as AppFailure<StaffProfile>;
      return AppFailure(failure.message, cause: failure.cause);
    } on AuthException catch (error) {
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
      await supabaseClient.auth.signOut();
      return const AppSuccess(null);
    } on AuthException catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  @override
  Future<AppResult<void>> changeOwnPassword(String password) async {
    try {
      await supabaseClient.functions.invoke(
        'change-own-password',
        body: {'password': password},
      );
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
      final json = await supabaseClient
          .from('staff_profiles')
          .select('id, username, full_name, role, status, must_change_password')
          .eq('id', userId)
          .single();
      return AppSuccess(StaffProfile.fromJson(json));
    } on PostgrestException catch (error) {
      return AppFailure(
        'Unable to load an active staff profile for this account.',
        cause: error,
      );
    } on FormatException catch (error) {
      return AppFailure(error.message, cause: error);
    } on Exception catch (error) {
      return AppFailure(
        'Unable to load an active staff profile for this account.',
        cause: error,
      );
    }
  }
}
