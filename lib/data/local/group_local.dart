import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// GroupLocal
//
// Plain SQLite CRUD for the group + member tables. No business logic, no
// internet checking, no synchronization logic — GroupRepository decides
// what to write and why (which sync_status, whether to hit Supabase first);
// this class just writes and reads exactly what it's told.
//
// Named queries are written directly against LocalDatabase's shared
// `database` connection, the same way GroupRemote writes directly against
// `_client`. LocalDatabase itself only holds the connection/schema and the
// generic sync-state primitives (insertLocal, upsertSynced, markSynced,
// setSyncError, getUnsynced, pruneStaleRows, pruneByIds, ...) that every
// domain reuses as-is below, parameterized by table name.
// ─────────────────────────────────────────────────────────────────────────────

class GroupLocal {
  GroupLocal._();
  static final GroupLocal instance = GroupLocal._();

  final LocalDatabase _db = LocalDatabase.instance;

  // ── Reads ──────────────────────────────────────────────────────────────────

  /// Returns all groups the user is an active member of, sorted newest first.
  /// Includes sync_status = pending rows too — group creation is online-only,
  /// but an existing group's name/currency can still be edited offline
  /// elsewhere and stay pending until the next sync.
  Future<List<Map<String, dynamic>>> getGroupsByUser(String userId) async {
    final db = await _db.database;
    // JOIN member → group to resolve only groups this user belongs to,
    // filtering to active membership. Returns group columns + member_id for
    // the caller's convenience (mirrors what group_list_page needs).
    final rows = await db.rawQuery('''
      SELECT g.group_id, g.group_name, g.group_code,
             g.base_currency, g.created_by, g.created_at,
             g.sync_status, g.sync_error
      FROM   "group" g
      INNER JOIN member m ON m.group_id = g.group_id
      WHERE  m.user_id  = ?
        AND  m.status   = 'active'
      ORDER  BY g.created_at DESC
    ''', [userId]);
    return rows;
  }

  /// Single-group read — e.g. for the invite dialog's group_code lookup.
  Future<Map<String, dynamic>?> getGroup(String groupId) async {
    final db = await _db.database;
    final rows = await db.query(
      '"group"',
      where: 'group_id = ? AND sync_status != 2',
      whereArgs: [groupId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Returns all non-departed members for a group (active + pending),
  /// sorted by display_name. Used by payment/expense sheets to populate
  /// pickers offline — an unclaimed (pending) member is still someone you
  /// can split an expense with, so only 'left' members are excluded.
  Future<List<Map<String, dynamic>>> getMembersByGroup(String groupId) async {
    final db = await _db.database;
    return db.query(
      'member',
      where: 'group_id = ? AND status != ?',
      whereArgs: [groupId, 'left'],
      orderBy: 'display_name ASC',
    );
  }

  /// Every member of the group regardless of status, including 'left' —
  /// for display/lookup purposes (resolving a member_id to a display_name
  /// in balances, activity feeds, expense/payment history), as opposed to
  /// getMembersByGroup above, which is for pickers where a departed member
  /// shouldn't be selectable for a *new* expense or payment. A member who
  /// left still keeps their historical involvement and their name should
  /// keep resolving correctly — only new participation is blocked.
  Future<List<Map<String, dynamic>>> getAllMembersByGroup(
      String groupId) async {
    final db = await _db.database;
    return db.query(
      'member',
      where: 'group_id = ?',
      whereArgs: [groupId],
      orderBy: 'display_name ASC',
    );
  }

  /// Active member_ids for [userId] across every group they belong to —
  /// cross-group, unlike getMembersByGroup. Safe to query the local member
  /// table directly for this: only the current user's own row keeps a real
  /// user_id locally (everyone else's is null), so this can never
  /// accidentally match someone else's membership.
  Future<List<String>> getActiveMemberIdsForUser(String userId) async {
    final db = await _db.database;
    final rows = await db.query(
      'member',
      columns: ['member_id'],
      where: 'user_id = ? AND status = ?',
      whereArgs: [userId, 'active'],
    );
    return rows.map((r) => r['member_id'] as String).toList();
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
