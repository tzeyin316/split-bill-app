import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../local/local_database.dart';
import '../local/group_local.dart';
import '../remote/group_remote.dart';
import '../services/sync_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// GroupRepository
//
// Business logic for the group + member feature: decides whether to hit
// Supabase or fall back to a local-only pending write, and coordinates the
// SyncService push/pull for this domain. GroupController never talks to
// GroupLocalDataSource/GroupRemoteDataSource directly — only through here.
//
// Online-only:      createGroup, lookupGroupCode, claimMemberSlot
// Online-first/fallback: leaveGroup, updateGroupName, renameMember, removeMember
// Offline-first create:  addMember
// Local-first read:  loadMyGroups, getMembersByGroup
// ─────────────────────────────────────────────────────────────────────────────

class GroupRepository {
  GroupRepository._();
  static final GroupRepository instance = GroupRepository._();

  final GroupLocalDataSource _local = GroupLocalDataSource.instance;
  final GroupRemoteDataSource _remote = GroupRemoteDataSource.instance;
  static const _uuid = Uuid();

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE GROUP — online only
  //
  // group_code must be globally unique and is only useful once shared with
  // someone to join, so there's no real offline case to serve here. The
  // group + its member rows are created atomically by a single Postgres
  // function, which also closes the race a client-side check-then-insert
  // code generation would have. On success, the already-committed rows are
  // written to SQLite as already synced — no push needed afterwards.
  // ══════════════════════════════════════════════════════════════════════════

  /// Returns {'group_id': ..., 'group_code': ...}. Throws on failure —
  /// GroupController catches and translates into a GroupResult.
  Future<Map<String, dynamic>> createGroup({
    required String groupName,
    required String baseCurrency,
    required String createdByUserId,
    required List<String> memberNames,
  }) async {
    final result = await _remote.createGroupWithMembers(
      groupName: groupName,
      baseCurrency: baseCurrency,
      createdByUserId: createdByUserId,
      memberNames: memberNames,
    );

    final groupRow = Map<String, dynamic>.from(result['group'] as Map);
    final memberRows = (result['members'] as List)
        .map((m) => Map<String, dynamic>.from(m as Map))
        .toList();

    await _local.upsertGroupSynced(groupRow);
    for (final m in memberRows) {
      await _local.upsertMemberSynced(m);
    }

    return {
      'group_id': groupRow['group_id'],
      'group_code': groupRow['group_code'],
    };
  }

  // ══════════════════════════════════════════════════════════════════════════
  // JOIN GROUP — online only
  //
  // Looking up a group code and claiming a slot both require the network.
  // After a successful join, SyncService.pullGroup() pulls the full group
  // data (expenses, payments, all members) into local SQLite cleanly. No
  // manual SQLite writes here beyond that — the pull handles everything.
  // ══════════════════════════════════════════════════════════════════════════

  /// Returns {'group': ..., 'unclaimed_members': ..., 'all_members': ...}.
  /// Throws on failure (including "not found") — GroupController translates.
  Future<Map<String, dynamic>> lookupGroupCode(String code) async {
    final group = await _remote.fetchGroupByCode(code);
    if (group == null) {
      throw Exception('Group not found. Please check the code and try again.');
    }

    final members =
        await _remote.fetchJoinableMembers(group['group_id'] as String);
    final unclaimed = members.where((m) => m['user_id'] == null).toList();

    return {
      'group': group,
      'unclaimed_members': unclaimed,
      'all_members': members,
    };
  }

  /// Claims a member slot, then awaits a full pull of the joined group's
  /// data before returning, so the caller can show a loading state and
  /// navigate away only once everything is in local SQLite.
  ///
  /// Throws on failure — including if the update matched zero rows, or if
  /// the follow-up pull fails. Note: if the update succeeds but the pull
  /// fails, the user IS already joined on Supabase — retrying just re-runs
  /// the (idempotent) update and the pull again, it won't double-claim.
  Future<void> claimMemberSlot({
    required String groupId,
    required String memberId,
    required String userId,
  }) async {
    final updated =
        await _remote.claimMemberSlot(memberId: memberId, userId: userId);
    if (updated.isEmpty) {
      throw Exception('No rows were updated.');
    }

    await SyncService.instance.pullGroup(groupId, userId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LEAVE GROUP — online-first, local fallback
  // ══════════════════════════════════════════════════════════════════════════

  /// Tries Supabase first. On failure, records the leave locally only
  /// (sync_status = pending) so it takes effect immediately (this group
  /// drops out of the user's own list right away) and gets retried by the
  /// next SyncService push. Never throws.
  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    try {
      await _remote.updateMemberStatusByUser(
          groupId: groupId, userId: userId, status: 'left');
      await _local.updateMemberStatusByUser(
        groupId: groupId,
        userId: userId,
        status: 'left',
        syncStatus: LocalDatabase.statusSynced,
      );
    } catch (e) {
      debugPrint('[GroupRepository] leaveGroup remote update failed: $e');
      await _local.updateMemberStatusByUser(
        groupId: groupId,
        userId: userId,
        status: 'left',
        syncStatus: LocalDatabase.statusPending,
        syncError: _shortError(e),
      );
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // EDIT GROUP — online-first with local fallback (name, rename, remove),
  // offline-first create (add member)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> updateGroupName({
    required String groupId,
    required String groupName,
  }) async {
    try {
      await _remote.updateGroupName(groupId, groupName);
      await _local.updateGroupName(
        groupId: groupId,
        groupName: groupName,
        syncStatus: LocalDatabase.statusSynced,
      );
    } catch (e) {
      await _local.updateGroupName(
        groupId: groupId,
        groupName: groupName,
        syncStatus: LocalDatabase.statusPending,
        syncError: _shortError(e),
      );
    }
  }

  Future<void> renameMember({
    required String memberId,
    required String displayName,
  }) async {
    try {
      await _remote.updateMemberDisplayName(memberId, displayName);
      await _local.updateMemberDisplayName(
        memberId: memberId,
        displayName: displayName,
        syncStatus: LocalDatabase.statusSynced,
      );
    } catch (e) {
      await _local.updateMemberDisplayName(
        memberId: memberId,
        displayName: displayName,
        syncStatus: LocalDatabase.statusPending,
        syncError: _shortError(e),
      );
    }
  }

  Future<void> removeMember(String memberId) async {
    try {
      await _remote.updateMemberStatusById(memberId, 'left');
      await _local.updateMemberStatusById(
        memberId: memberId,
        status: 'left',
        syncStatus: LocalDatabase.statusSynced,
      );
    } catch (e) {
      await _local.updateMemberStatusById(
        memberId: memberId,
        status: 'left',
        syncStatus: LocalDatabase.statusPending,
        syncError: _shortError(e),
      );
    }
  }

  /// Adds a new unclaimed (pending) placeholder member to an existing group.
  /// Offline-first: writes locally immediately, then best-effort push.
  Future<void> addMember({
    required String groupId,
    required String displayName,
  }) async {
    final memberId = _uuid.v4();
    final row = <String, dynamic>{
      'member_id': memberId,
      'group_id': groupId,
      'display_name': displayName,
      'user_id': null,
      'status': 'pending',
    };

    await _local.insertMemberLocal(row);
    try {
      await _remote.insertMember(row);
      await _local.markMemberSynced(memberId);
    } catch (e) {
      await _local.setMemberSyncError(memberId, _shortError(e));
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LOCAL-FIRST READS
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> loadMyGroups(String userId) {
    return _local.getGroupsByUser(userId);
  }

  /// Single-group read — e.g. for the invite dialog's group_code lookup.
  Future<Map<String, dynamic>?> getGroup(String groupId) {
    return _local.getGroup(groupId);
  }

  Future<List<Map<String, dynamic>>> getMembersByGroup(String groupId) {
    return _local.getMembersByGroup(groupId);
  }

  /// Display/lookup use — includes 'left' members, unlike getMembersByGroup.
  Future<List<Map<String, dynamic>>> getAllMembersByGroup(String groupId) {
    return _local.getAllMembersByGroup(groupId);
  }

  /// Cross-group — every group the user belongs to, not just one. Used by
  /// TaxRepository, which aggregates tax-tagged expenses across every group
  /// a user is in.
  Future<List<String>> getActiveMemberIdsForUser(String userId) {
    return _local.getActiveMemberIdsForUser(userId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Sync coordination (called by SyncService)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> pushPendingGroups() async {
    final rows = await _local.getPendingGroups();
    for (final row in rows) {
      final id = row['group_id'] as String;
      try {
        await _remote.upsertGroup(_stripSync(row));
        await _local.markGroupSynced(id);
      } catch (e) {
        await _local.setGroupSyncError(id, _shortError(e));
        debugPrint('[GroupRepository] group push failed ($id): $e');
      }
    }
  }

  Future<void> pushPendingMembers() async {
    final rows = await _local.getPendingMembers();
    for (final row in rows) {
      final id = row['member_id'] as String;
      try {
        await _remote.upsertMember(_stripSync(row));
        await _local.markMemberSynced(id);
      } catch (e) {
        await _local.setMemberSyncError(id, _shortError(e));
        debugPrint('[GroupRepository] member push failed ($id): $e');
      }
    }
  }

  /// Group_ids the user is an active member of — used by SyncService to
  /// scope the rest of a background pull.
  Future<List<String>> getUserGroupIds(String userId) {
    return _remote.fetchUserGroupIds(userId);
  }

  Future<void> pullGroups(List<String> groupIds,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _remote.fetchGroupsByIds(groupIds);

      final remoteIds = <String>[];
      for (final r in rows) {
        remoteIds.add(r['group_id'] as String);
        // Null created_by — we only cache the current user's profile locally,
        // so other users' profile rows don't exist and the FK would fail.
        r['created_by'] = null;
        await _local.upsertGroupSynced(r);
      }
      await _local.pruneStaleGroups(groupIds, remoteIds);
    } catch (e) {
      debugPrint('[GroupRepository] groups pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  /// Privacy: user_id is stored as null for every member except the current
  /// user.
  Future<void> pullMembers(List<String> groupIds, String currentUserId,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _remote.fetchMembersByGroupIds(groupIds);

      final remoteIdsByGroup = <String, List<String>>{};
      for (final r in rows) {
        final gid = r['group_id'] as String;
        final mid = r['member_id'] as String;
        remoteIdsByGroup.putIfAbsent(gid, () => []).add(mid);
        if (r['user_id'] != currentUserId) r['user_id'] = null;
        await _local.upsertMemberSynced(r);
      }
      for (final gid in groupIds) {
        await _local.pruneStaleMembers(gid, remoteIdsByGroup[gid] ?? []);
      }
    } catch (e) {
      debugPrint('[GroupRepository] members pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  Map<String, dynamic> _stripSync(Map<String, dynamic> row) {
    final copy = Map<String, dynamic>.from(row);
    copy.remove('sync_status');
    copy.remove('sync_error');
    return copy;
  }

  String _shortError(Object e) {
    final s = e.toString();
    return s.length <= 200 ? s : s.substring(0, 200);
  }
}
