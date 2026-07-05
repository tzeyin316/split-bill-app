import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// GroupLocalDataSource
//
// Plain SQLite CRUD for the group + member tables. No business logic, no
// internet checking, no synchronization logic — GroupRepository decides
// what to write and why (which sync_status, whether to hit Supabase first);
// this class just writes and reads exactly what it's told.
//
// Reads (getGroupsByUser/getMembersByGroup) delegate to LocalDatabase's own
// versions rather than reimplementing them — those stay on LocalDatabase
// because other not-yet-reorganized callers (e.g. group_home_tab.dart) still
// read them directly. GroupRepository going through this class instead of
// LocalDatabase directly is what matters for the layering; how this class
// is implemented underneath is an internal detail.
// ─────────────────────────────────────────────────────────────────────────────

class GroupLocalDataSource {
  GroupLocalDataSource._();
  static final GroupLocalDataSource instance = GroupLocalDataSource._();

  final LocalDatabase _db = LocalDatabase.instance;

  // ── Reads ──────────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getGroupsByUser(String userId) {
    return _db.getGroupsByUser(userId);
  }

  /// Single-group read — see LocalDatabase.getGroup.
  Future<Map<String, dynamic>?> getGroup(String groupId) {
    return _db.getGroup(groupId);
  }

  Future<List<Map<String, dynamic>>> getMembersByGroup(String groupId) {
    return _db.getMembersByGroup(groupId);
  }

  /// Display/lookup use — includes 'left' members. See LocalDatabase.getAllMembersByGroup.
  Future<List<Map<String, dynamic>>> getAllMembersByGroup(String groupId) {
    return _db.getAllMembersByGroup(groupId);
  }

  /// Cross-group — see LocalDatabase.getActiveMemberIdsForUser.
  Future<List<String>> getActiveMemberIdsForUser(String userId) {
    return _db.getActiveMemberIdsForUser(userId);
  }

  // ── Writes ─────────────────────────────────────────────────────────────────
  // Every sync_status/sync_error value below is already decided by
  // GroupRepository — this class just writes what it's given.

  Future<void> upsertGroupSynced(Map<String, dynamic> row) {
    return _db.upsertSynced('group', row);
  }

  Future<void> upsertMemberSynced(Map<String, dynamic> row) {
    return _db.upsertSynced('member', row);
  }

  Future<void> updateGroupName({
    required String groupId,
    required String groupName,
    required int syncStatus,
    String? syncError,
  }) async {
    final db = await _db.database;
    await db.update(
      '"group"',
      {
        'group_name': groupName,
        'sync_status': syncStatus,
        'sync_error': syncError,
      },
      where: 'group_id = ?',
      whereArgs: [groupId],
    );
  }

  /// Updates the CURRENT user's own membership status for [groupId] — looked
  /// up by group_id + user_id, since only the current user's own row keeps
  /// a real user_id locally. Used for leaving a group.
  Future<void> updateMemberStatusByUser({
    required String groupId,
    required String userId,
    required String status,
    required int syncStatus,
    String? syncError,
  }) async {
    final db = await _db.database;
    await db.update(
      'member',
      {
        'status': status,
        'sync_status': syncStatus,
        'sync_error': syncError,
      },
      where: 'group_id = ? AND user_id = ?',
      whereArgs: [groupId, userId],
    );
  }

  /// member_id-keyed variant — used to remove or otherwise change status
  /// for *any* member of the group (not just the current user's own row).
  Future<void> updateMemberStatusById({
    required String memberId,
    required String status,
    required int syncStatus,
    String? syncError,
  }) async {
    final db = await _db.database;
    await db.update(
      'member',
      {
        'status': status,
        'sync_status': syncStatus,
        'sync_error': syncError,
      },
      where: 'member_id = ?',
      whereArgs: [memberId],
    );
  }

  Future<void> updateMemberDisplayName({
    required String memberId,
    required String displayName,
    required int syncStatus,
    String? syncError,
  }) async {
    final db = await _db.database;
    await db.update(
      'member',
      {
        'display_name': displayName,
        'sync_status': syncStatus,
        'sync_error': syncError,
      },
      where: 'member_id = ?',
      whereArgs: [memberId],
    );
  }

  /// Inserts a locally-created member row with sync_status = pending.
  Future<void> insertMemberLocal(Map<String, dynamic> row) {
    return _db.insertLocal('member', row);
  }

  Future<void> markMemberSynced(String memberId) {
    return _db.markSynced('member', memberId);
  }

  Future<void> setMemberSyncError(String memberId, String message) {
    return _db.setSyncError('member', memberId, message);
  }

  // ── Push-side reads (for GroupRepository.pushPendingGroups/Members) ────────

  Future<List<Map<String, dynamic>>> getPendingGroups() {
    return _db.getUnsynced('group');
  }

  Future<List<Map<String, dynamic>>> getPendingMembers() {
    return _db.getUnsynced('member');
  }

  Future<void> markGroupSynced(String groupId) {
    return _db.markSynced('group', groupId);
  }

  Future<void> setGroupSyncError(String groupId, String message) {
    return _db.setSyncError('group', groupId, message);
  }

  // ── Pull-side reconciliation ─────────────────────────────────────────────

  Future<void> pruneStaleMembers(String groupId, List<String> remoteMemberIds) {
    return _db.pruneStaleRows('member', 'group_id', groupId, remoteMemberIds);
  }

  Future<void> pruneStaleGroups(
      List<String> attemptedGroupIds, List<String> remoteGroupIds) {
    return _db.pruneByIds(
        '"group"', 'group_id', attemptedGroupIds, remoteGroupIds);
  }
}
