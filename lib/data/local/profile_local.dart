import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ProfileLocalDataSource
//
// Plain SQLite CRUD for the profile table. No business logic, no internet
// checking, no synchronization logic — ProfileRepository decides what to
// write and why (which sync_status, whether to hit Supabase first); this
// class just writes and reads exactly what it's told.
// ─────────────────────────────────────────────────────────────────────────────

class ProfileLocalDataSource {
  ProfileLocalDataSource._();
  static final ProfileLocalDataSource instance = ProfileLocalDataSource._();

  final LocalDatabase _db = LocalDatabase.instance;

  /// Reads the cached profile row for [userId], or null if not cached yet
  /// (e.g. first launch before the initial sync has completed).
  Future<Map<String, dynamic>?> getProfile(String userId) {
    return _db.getProfile(userId);
  }

  /// Writes/overwrites the full row as already synced with Supabase
  /// (sync_status = synced). Used by the pull path.
  Future<void> upsertSynced(Map<String, dynamic> row) {
    return _db.upsertSynced('profile', row);
  }

  /// Writes the full row as sync_status = pending — used when a remote
  /// write attempt fails, so the next push retries it.
  Future<void> insertLocal(Map<String, dynamic> row) {
    return _db.insertLocal('profile', row);
  }

  /// Updates just the username, writing whatever [syncStatus]/[syncError]
  /// the repository decided on. Used for both the "remote update succeeded"
  /// and "remote update failed, stays pending" cases.
  Future<void> updateUsername({
    required String userId,
    required String username,
    required int syncStatus,
    String? syncError,
  }) async {
    final db = await _db.database;
    await db.update(
      'profile',
      {
        'username': username,
        'sync_status': syncStatus,
        'sync_error': syncError,
      },
      where: 'user_id = ?',
      whereArgs: [userId],
    );
  }

  /// Rows still pending push (sync_status = pending).
  Future<List<Map<String, dynamic>>> getPending() {
    return _db.getUnsynced('profile');
  }

  Future<void> markSynced(String userId) {
    return _db.markSynced('profile', userId);
  }

  Future<void> setSyncError(String userId, String message) {
    return _db.setSyncError('profile', userId, message);
  }
}
