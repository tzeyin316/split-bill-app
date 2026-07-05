import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/repositories/profile_repository.dart';
import '../../auth/controllers/auth_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ProfileController
//
// Owns UI state for ProfilePage. Manages state, validates input, calls
// ProfileRepository — never touches SQLite or Supabase directly (the one
// exception is reading Supabase's already-authenticated current user, which
// isn't a data call, just asking "who's signed in right now").
//   • loadProfile()         — read from ProfileRepository (local SQLite,
//                             offline-first; kept fresh by SyncService's
//                             profile pull elsewhere)
//   • updateUsername()      — validates input, delegates the online-first/
//                             local-fallback decision to ProfileRepository
//   • signOut()             — delegate to AuthController
//   • deleteAccount()       — delegate to ProfileRepository, then sign out
//   • friendlyMessage()     — convert raw errors to user-facing strings
// ─────────────────────────────────────────────────────────────────────────────

class ProfileController {
  ProfileController._();
  static final ProfileController instance = ProfileController._();

  final ProfileRepository _repository = ProfileRepository.instance;

  String? get _userId => Supabase.instance.client.auth.currentUser?.id;
  String? get _authEmail => Supabase.instance.client.auth.currentUser?.email;

  // ── Exposed state ─────────────────────────────────────────────────────────

  final ValueNotifier<String?> username = ValueNotifier(null);
  final ValueNotifier<String?> email = ValueNotifier(null);
  final ValueNotifier<bool> loading = ValueNotifier(true);
  final ValueNotifier<bool> saving = ValueNotifier(false);
  final ValueNotifier<bool> signingOut = ValueNotifier(false);
  final ValueNotifier<bool> deletingAccount = ValueNotifier(false);

  // ── Load profile ──────────────────────────────────────────────────────────

  /// Reads from local SQLite only (via ProfileRepository) — no network call.
  /// The row is kept fresh by SyncService's profile pull (app open, sign in,
  /// connectivity restore), so by the time someone reaches ProfilePage it's
  /// normally already cached.
  Future<void> loadProfile() async {
    final userId = _userId;
    if (userId == null) {
      loading.value = false;
      return;
    }

    loading.value = true;
    try {
      final row = await _repository.loadProfile(userId);
      if (row != null) {
        username.value = row['username'] as String?;
        email.value = row['email'] as String? ?? _authEmail;
      } else {
        // Not cached yet (e.g. very first launch before the initial sync
        // has completed). Fall back to what auth already knows.
        email.value = _authEmail;
      }
    } finally {
      loading.value = false;
    }
  }

  // ── Update username ───────────────────────────────────────────────────────

  /// Validates input here (Controller's job); the online-first-with-
  /// fallback decision is ProfileRepository's. Returns null on success
  /// (remote or local), or a non-technical error string if it can't even
  /// attempt the save (e.g. not signed in).
  Future<String?> updateUsername(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return 'Username cannot be empty.';

    final userId = _userId;
    if (userId == null) return 'Couldn\'t update username. Please try again.';

    saving.value = true;
    try {
      await _repository.updateUsername(userId: userId, newName: trimmed);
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
    final userId = _userId;
    if (userId == null) return null;

    deletingAccount.value = true;
    try {
      await _repository.deleteAccount(userId);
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
