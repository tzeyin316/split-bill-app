import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ProfileLocal
//
// Plain SQLite CRUD for the profile table. No business logic, no internet
// checking, no synchronization logic — ProfileRepository decides what to
// write and why (which sync_status, whether to hit Supabase first); this
// class just writes and reads exactly what it's told.
//
// Named queries (getProfile) are written directly against LocalDatabase's
// shared `database` connection, the same way ProfileRemote writes directly
// against `_client` — LocalDatabase itself only holds the connection/schema
// and the generic sync-state primitives (insertLocal, upsertSynced,
// markSynced, setSyncError, getUnsynced, ...) that every domain reuses
// as-is below, parameterized by table name.
// ─────────────────────────────────────────────────────────────────────────────

class ProfileLocal {
  ProfileLocal._();
  static final ProfileLocal instance = ProfileLocal._();

  final LocalDatabase _db = LocalDatabase.instance;

  /// Reads the cached profile row for [userId], or null if not cached yet
  /// (e.g. first launch before the initial sync has completed).
  Future<Map<String, dynamic>?> getProfile(String userId) async {
    final db = await _db.database;
    final rows = await db.query(
      'profile',
      where: 'user_id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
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
