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
  /// (sync_status = synced). Used by recordNewProfile/ensureProfileExists,
  /// where the row is either brand new (sign-up) or being created for the
  /// first time locally — no FK children can exist yet, so the underlying
  /// INSERT OR REPLACE is safe there.
  Future<void> upsertSynced(Map<String, dynamic> row) {
    return _db.upsertSynced('profile', row);
  }

  /// Pull-path write for an *existing* local profile. Unlike [upsertSynced],
  /// this never uses INSERT OR REPLACE: that statement deletes the old row
  /// before reinserting it, which trips member.user_id's
  /// ON DELETE CASCADE (and whatever references member in turn) — the
  /// SQLITE_CONSTRAINT_TRIGGER failure seen on every sync pull once a
  /// profile has group memberships. Only username can actually change
  /// server-side (email/created_at are fixed at sign-up), so this compares
  /// it and does a plain UPDATE — no delete, no cascade — and only when it
  /// actually differs.
  Future<void> pullUpsert(Map<String, dynamic> row) async {
    final db = await _db.database;
    final userId = row['user_id'] as String;

    final existing = await db.query(
      'profile',
      columns: ['username'],
      where: 'user_id = ?',
      whereArgs: [userId],
      limit: 1,
    );

    if (existing.isEmpty) {
      // Nothing local yet — plain insert, no children can reference this
      // user_id yet so there's no cascade risk.
      await db.insert(
        'profile',
        {
          ...row,
          'sync_status': LocalDatabase.statusSynced,
          'sync_error': null,
        },
      );
      return;
    }

    if (existing.first['username'] == row['username']) {
      return;
    }

    await db.update(
      'profile',
      {
        'username': row['username'],
        'sync_status': LocalDatabase.statusSynced,
        'sync_error': null,
      },
      where: 'user_id = ?',
      whereArgs: [userId],
    );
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
