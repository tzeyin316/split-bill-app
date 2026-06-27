import 'package:supabase_flutter/supabase_flutter.dart';

/// Thin wrapper giving repositories a single import point for the
/// Supabase client, rather than calling Supabase.instance.client directly
/// throughout the codebase.
class SupabaseClientProvider {
  SupabaseClientProvider._();

  static SupabaseClient get client => Supabase.instance.client;
}
