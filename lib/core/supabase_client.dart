// Exposes the single initialized Supabase client to repositories, not widgets.
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient get supabaseClient => Supabase.instance.client;
