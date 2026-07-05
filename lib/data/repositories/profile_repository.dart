import 'package:flutter/foundation.dart';
import '../local/local_database.dart';
import '../local/profile_local.dart';
import '../remote/profile_remote.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ProfileRepository
//
// Business logic for the profile feature: decides whether to hit Supabase
// or fall back to a local-only pending write, and coordinates the
// SyncService push/pull for this domain. ProfileController never talks to
// ProfileLocalDataSource/ProfileRemoteDataSource directly — only through
// here.
// ─────────────────────────────────────────────────────────────────────────────

class ProfileRepository {
  ProfileRepository._();
  static final ProfileRepository instance = ProfileRepository._();

  final ProfileLocalDataSource _local = ProfileLocalDataSource.instance;
  final ProfileRemoteDataSource _remote = ProfileRemoteDataSource.instance;

  /// Local-only read — no network call. Kept fresh by pull() below, run at
  /// app open/sign-in/connectivity-restore via SyncService.
  Future<Map<String, dynamic>?> loadProfile(String userId) {
    return _local.getProfile(userId);
  }

  /// Tries Supabase first. If that fails (offline or server error), saves
  /// the new username locally only (sync_status = pending) so the next
  /// SyncService push retries it automatically. Never throws — either path
  /// is a success from the caller's point of view. [newName] is assumed
  /// already validated (non-empty, trimmed) by the controller.
  Future<void> updateUsername({
    required String userId,
    required String newName,
  }) async {
    try {
      await _remote.updateUsername(userId, newName);
      await _local.updateUsername(
        userId: userId,
        username: newName,
        syncStatus: LocalDatabase.statusSynced,
      );
    } catch (e) {
      debugPrint('[ProfileRepository] remote username update failed: $e');
      await _local.updateUsername(
        userId: userId,
        username: newName,
        syncStatus: LocalDatabase.statusPending,
        syncError: _shortError(e),
      );
    }
  }

  /// Marks every group membership 'left' and invokes the account-deletion
  /// Edge Function. Signing out locally afterward is the controller's job
  /// (a session/UI concern, not a data one) — this method only does the two
  /// remote data operations and lets exceptions propagate for the
  /// controller to translate into a user-facing message.
  Future<void> deleteAccount(String userId) async {
    await _remote.markAllMembershipsLeft(userId);
    await _remote.invokeDeleteUserFunction();
  }

  // ── Auth-triggered profile handling ───────────────────────────────────────

  /// Called right after a successful sign-up. Supabase's own DB trigger
  /// already created the remote profile row from the signUp metadata, so
  /// there's nothing to write remotely here — just mirror the same values
  /// into local SQLite, marked as already synced.
  Future<void> recordNewProfile({
    required String userId,
    required String username,
    required String email,
    required String createdAt,
  }) async {
    await _local.upsertSynced({
      'user_id': userId,
      'username': username,
      'email': email,
      'created_at': createdAt,
    });
  }

  /// Called right after a successful sign-in, and awaited before the caller
  /// proceeds — the profile should be settled before the home screen shows.
  ///
  /// Normal case: the profile already exists remotely (created at sign-up),
  /// so this just fetches it and caches it locally — same as pull() below,
  /// this method IS that pull for the single-user sign-in case.
  ///
  /// Fallback case: a profile genuinely missing remotely (e.g. a legacy
  /// account from before this table existed). Creates one using
  /// [defaultUsername]/[defaultEmail], offline-first: the local row is only
  /// marked synced if the remote write actually succeeds. On failure it's
  /// written as pending instead, with the error recorded, so the next
  /// SyncService push retries it automatically — never silently marked
  /// synced when it wasn't, which was the bug in the old implementation.
  ///
  /// If the initial fetch itself fails (e.g. connectivity dropped between
  /// auth succeeding and this running), this deliberately does nothing
  /// further — a network error doesn't tell us whether the profile is
  /// actually missing, so guessing and creating a fallback row here could
  /// create a duplicate. The next successful sync will pull the real state.
  Future<void> ensureProfileExists({
    required String userId,
    required String defaultUsername,
    required String defaultEmail,
  }) async {
    Map<String, dynamic>? remoteRow;
    try {
      remoteRow = await _remote.fetchProfile(userId);
    } catch (e) {
      debugPrint('[ProfileRepository] ensureProfileExists fetch failed: $e');
      return;
    }

    if (remoteRow != null) {
      await _local.upsertSynced(remoteRow);
      return;
    }

    // Fetch succeeded and found nothing — genuinely missing, not just
    // unreachable. Create the fallback row.
    final row = {
      'user_id': userId,
      'username': defaultUsername,
      'email': defaultEmail,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };

    try {
      await _remote.upsertProfile(row);
      await _local.upsertSynced(row);
    } catch (e) {
      debugPrint('[ProfileRepository] ensureProfileExists create failed: $e');
      await _local.insertLocal(row);
      await _local.setSyncError(userId, _shortError(e));
    }
  }

  // ── Sync coordination (called by SyncService) ────────────────────────────

  /// Pushes any locally pending username change.
  Future<void> pushPending() async {
    final rows = await _local.getPending();
    for (final row in rows) {
      final userId = row['user_id'] as String;
      try {
        await _remote.updateUsername(userId, row['username'] as String);
        await _local.markSynced(userId);
      } catch (e) {
        await _local.setSyncError(userId, _shortError(e));
        debugPrint('[ProfileRepository] push failed ($userId): $e');
      }
    }
  }

  /// Pulls the latest profile row from Supabase into local SQLite.
  Future<void> pull(String userId) async {
    try {
      final row = await _remote.fetchProfile(userId);
      if (row != null) {
        await _local.upsertSynced(row);
      }
    } catch (e) {
      debugPrint('[ProfileRepository] pull failed: $e');
    }
  }

  String _shortError(Object e) {
    final s = e.toString();
    return s.length <= 200 ? s : s.substring(0, 200);
  }
}
