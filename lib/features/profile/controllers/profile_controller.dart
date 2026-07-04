import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/local/local_database.dart';
import '../../../data/local/session_manager.dart';
import '../../auth/controllers/auth_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ProfileController
//
// Owns all data and business logic for ProfilePage:
//   • loadProfile()         — read username + email from local SQLite (offline-first;
//                             kept fresh by SyncService's profile pull elsewhere)
//   • updateUsername()      — update Supabase first; on failure, save locally only
//                             with synced = 0 so the next SyncService push retries it
//   • signOut()             — delegate to AuthController
//   • deleteAccount()       — mark memberships left, invoke Edge Function, sign out
//   • friendlyMessage()     — convert raw errors to user-facing strings
// ─────────────────────────────────────────────────────────────────────────────

class ProfileController {
  ProfileController._();
  static final ProfileController instance = ProfileController._();

  SupabaseClient get _client => Supabase.instance.client;
  final LocalDatabase _db = LocalDatabase.instance;

  // ── Exposed state ─────────────────────────────────────────────────────────

  final ValueNotifier<String?> username = ValueNotifier(null);
  final ValueNotifier<String?> email = ValueNotifier(null);
  final ValueNotifier<bool> loading = ValueNotifier(true);
  final ValueNotifier<bool> saving = ValueNotifier(false);
  final ValueNotifier<bool> signingOut = ValueNotifier(false);
  final ValueNotifier<bool> deletingAccount = ValueNotifier(false);

  // ── Load profile ──────────────────────────────────────────────────────────

  /// Reads from local SQLite only — no network call. The row is kept fresh
  /// by SyncService's profile pull (app open, sign in, connectivity restore),
  /// so by the time someone reaches ProfilePage it's normally already cached.
  Future<void> loadProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      loading.value = false;
      return;
    }

    loading.value = true;
    try {
      final row = await _db.getProfile(user.id);
      if (row != null) {
        username.value = row['username'] as String?;
        email.value = row['email'] as String? ?? user.email;
      } else {
        // Not cached yet (e.g. very first launch before the initial sync
        // has completed). Fall back to what auth already knows.
        email.value = user.email;
      }
    } finally {
      loading.value = false;
    }
  }

  // ── Update username ───────────────────────────────────────────────────────

  /// Tries Supabase first. If that fails (offline or server error), saves
  /// the new username to SQLite only, leaving synced = 0 so SyncService's
  /// next push retries it automatically — the user isn't blocked either way.
  /// Returns null on success (remote or local), or a non-technical error
  /// string if even the local save can't go ahead (e.g. not signed in).
  Future<String?> updateUsername(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return 'Username cannot be empty.';

    final user = _client.auth.currentUser;
    if (user == null) return 'Couldn\'t update username. Please try again.';

    saving.value = true;
    try {
      try {
        await _client
            .from('profile')
            .update({'username': trimmed}).eq('user_id', user.id);

        await _db.updateProfileUsernameSynced(
          userId: user.id,
          username: trimmed,
        );
      } catch (e) {
        debugPrint('[ProfileController] remote username update failed: $e');
        await _db.updateProfileUsernameLocalOnly(
          userId: user.id,
          username: trimmed,
          errorMessage: _shortError(e),
        );
      }

      username.value = trimmed;
      return null;
    } finally {
      saving.value = false;
    }
  }

  // ── Sign out ──────────────────────────────────────────────────────────────

  /// Signs out locally. Safe to call offline — AuthController handles the
  /// best-effort server-side token revoke.
  Future<void> signOut() async {
    if (signingOut.value) return;
    signingOut.value = true;
    try {
      await AuthController.instance.signOut();
    } finally {
      signingOut.value = false;
    }
  }

  // ── Delete account ────────────────────────────────────────────────────────

  /// Returns null on success, or a non-technical error string on failure.
  Future<String?> deleteAccount() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    deletingAccount.value = true;
    try {
      // 1. Mark all group memberships as 'left'
      await _client
          .from('member')
          .update({'status': 'left'}).eq('user_id', user.id);

      // 2. Call Edge Function to delete the auth user via admin API
      await _client.functions.invoke('delete-user');

      // 3. Sign out locally
      await AuthController.instance.signOut();

      return null;
    } on PostgrestException catch (e) {
      return friendlyMessage(e,
          fallback: 'Couldn\'t delete your account. Please try again.');
    } on FunctionException catch (e) {
      return friendlyMessage(e,
          fallback: 'Couldn\'t delete your account. Please try again.');
    } catch (e) {
      return friendlyMessage(e,
          fallback: 'Couldn\'t delete your account. Please try again.');
    } finally {
      deletingAccount.value = false;
    }
  }

  // ── Error helper ──────────────────────────────────────────────────────────

  /// Short raw error text for the local sync_error column (debugging only,
  /// never shown to the user). Mirrors SyncService's own truncation.
  String _shortError(Object error) {
    final s = error.toString();
    return s.length <= 200 ? s : s.substring(0, 200);
  }

  String friendlyMessage(Object error, {required String fallback}) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('network') ||
        msg.contains('socket') ||
        msg.contains('host lookup') ||
        msg.contains('connection') ||
        msg.contains('failed host')) {
      return 'No internet connection. Please check your network and try again.';
    }
    return fallback;
  }
}
