// Shared typed PostgREST operations used by module repositories.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_result.dart';
import '../supabase_client.dart';

abstract base class RepositoryBase {
  const RepositoryBase();

  Future<AppResult<List<Map<String, dynamic>>>> selectRows(
    String table, {
    String? orderBy,
    bool ascending = true,
  }) async {
    try {
      final query = supabaseClient.from(table).select();
      final rows = orderBy == null
          ? await query
          : await query.order(orderBy, ascending: ascending);
      return AppSuccess(rows);
    } on PostgrestException catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>>> insertRow(
    String table,
    Map<String, dynamic> values,
  ) async {
    try {
      final row = await supabaseClient.from(table).insert(values).select().single();
      return AppSuccess(row);
    } on PostgrestException catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<Map<String, dynamic>>> updateRow(
    String table,
    String id,
    Map<String, dynamic> values,
  ) async {
    try {
      final row = await supabaseClient
          .from(table)
          .update(values)
          .eq('id', id)
          .select()
          .single();
      return AppSuccess(row);
    } on PostgrestException catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }

  Future<AppResult<void>> deleteRow(String table, String id) async {
    try {
      await supabaseClient.from(table).delete().eq('id', id);
      return const AppSuccess(null);
    } on PostgrestException catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    } on Exception catch (error) {
      return AppFailure(userFriendlyError(error), cause: error);
    }
  }
}
