import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_client.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ProfileRemoteDataSource
//
// Plain Supabase CRUD for the profile feature. No business logic, no
// SQLite access, no synchronization logic — every method just makes the
// call and lets exceptions propagate. ProfileRepository decides what to do
// if any of these throw (fall back to a local pending write, etc).
// ─────────────────────────────────────────────────────────────────────────────

class ProfileRemoteDataSource {
  ProfileRemoteDataSource._();
  static final ProfileRemoteDataSource instance = ProfileRemoteDataSource._();

  SupabaseClient get _client => SupabaseClientProvider.client;

  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    final row = await _client
        .from('profile')
        .select('user_id, username, email, created_at')
        .eq('user_id', userId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  /// Only username is user-editable; email/created_at are never pushed.
  Future<void> updateUsername(String userId, String username) {
    return _client
        .from('profile')
        .update({'username': username}).eq('user_id', userId);
  }

  /// Creates or replaces the full profile row remotely. Used only for the
  /// rare fallback case in ProfileRepository.ensureProfileExists, where a
  /// profile is found missing on sign-in (e.g. a legacy account) and needs
  /// creating — normal sign-up never calls this, since Supabase's own DB
  /// trigger already creates the row from the signUp metadata.
  Future<void> upsertProfile(Map<String, dynamic> row) {
    return _client.from('profile').upsert(row);
  }

  /// Marks every group membership 'left' for [userId] — part of account
  /// deletion. Touches the member table, not profile; kept here rather than
  /// a separate MemberRemoteDataSource because "delete my account" is a
  /// single profile-feature action end to end, not really a member-domain
  /// concern. Worth revisiting once member gets its own Repository/
  /// DataSource split.
  Future<void> markAllMembershipsLeft(String userId) {
    return _client
        .from('member')
        .update({'status': 'left'}).eq('user_id', userId);
  }

  Future<void> invokeDeleteUserFunction() {
    return _client.functions.invoke('delete-user');
  }
}
