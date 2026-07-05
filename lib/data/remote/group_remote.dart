import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_client.dart';

// ─────────────────────────────────────────────────────────────────────────────
// GroupRemoteDataSource
//
// Plain Supabase CRUD for the group + member tables. No business logic, no
// SQLite access, no synchronization logic — every method just makes the
// call and lets exceptions propagate. GroupRepository decides what to do if
// any of these throw.
// ─────────────────────────────────────────────────────────────────────────────

class GroupRemoteDataSource {
  GroupRemoteDataSource._();
  static final GroupRemoteDataSource instance = GroupRemoteDataSource._();

  SupabaseClient get _client => SupabaseClientProvider.client;

  // ── Create (online-only, atomic RPC) ────────────────────────────────────────

  /// Calls the create_group_with_members Postgres function (see the SQL
  /// editor snippet) — creates the group with a guaranteed-unique 6-digit
  /// code, plus its initial member rows, in a single round trip.
  Future<Map<String, dynamic>> createGroupWithMembers({
    required String groupName,
    required String baseCurrency,
    required String createdByUserId,
    required List<String> memberNames,
  }) async {
    final result = await _client.rpc('create_group_with_members', params: {
      'p_group_name': groupName,
      'p_base_currency': baseCurrency,
      'p_created_by': createdByUserId,
      'p_member_names': memberNames,
    });
    return result as Map<String, dynamic>;
  }

  // ── Join ─────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>?> fetchGroupByCode(String code) async {
    final row = await _client
        .from('group')
        .select(
            'group_id, group_name, base_currency, group_code, created_by, created_at')
        .eq('group_code', code)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  /// All non-departed members of [groupId] (active + pending) — excludes
  /// only 'left', so unclaimed placeholders still show up to be claimed.
  Future<List<Map<String, dynamic>>> fetchJoinableMembers(
      String groupId) async {
    final rows = await _client
        .from('member')
        .select('member_id, display_name, user_id')
        .eq('group_id', groupId)
        .neq('status', 'left');
    return (rows as List)
        .map((m) => Map<String, dynamic>.from(m as Map))
        .toList();
  }

  /// Claims a member slot: sets user_id and flips status to active in one
  /// write. Returns the updated rows — an empty list means no row matched
  /// (already claimed, wrong id, etc).
  Future<List<Map<String, dynamic>>> claimMemberSlot({
    required String memberId,
    required String userId,
  }) async {
    final updated = await _client
        .from('member')
        .update({'user_id': userId, 'status': 'active'})
        .eq('member_id', memberId)
        .select();
    return (updated as List)
        .map((m) => Map<String, dynamic>.from(m as Map))
        .toList();
  }

  // ── Group/member updates (online-first, called by Repository) ──────────────

  Future<void> updateGroupName(String groupId, String groupName) {
    return _client
        .from('group')
        .update({'group_name': groupName}).eq('group_id', groupId);
  }

  /// Updates the CURRENT user's own membership status for [groupId] — used
  /// for leaving a group.
  Future<void> updateMemberStatusByUser({
    required String groupId,
    required String userId,
    required String status,
  }) {
    return _client
        .from('member')
        .update({'status': status})
        .eq('group_id', groupId)
        .eq('user_id', userId);
  }

  /// member_id-keyed variant — used to remove or otherwise change status for
  /// *any* member of the group.
  Future<void> updateMemberStatusById(String memberId, String status) {
    return _client
        .from('member')
        .update({'status': status}).eq('member_id', memberId);
  }

  Future<void> updateMemberDisplayName(String memberId, String displayName) {
    return _client
        .from('member')
        .update({'display_name': displayName}).eq('member_id', memberId);
  }

  Future<void> insertMember(Map<String, dynamic> row) {
    return _client.from('member').insert(row);
  }

  Future<void> upsertGroup(Map<String, dynamic> row) {
    return _client.from('group').upsert(row);
  }

  Future<void> upsertMember(Map<String, dynamic> row) {
    return _client.from('member').upsert(row);
  }

  // ── Pull ─────────────────────────────────────────────────────────────────

  /// Group_ids the user is an active member of — used to scope the rest of
  /// a background pull (expenses/payments/etc. all key off this).
  Future<List<String>> fetchUserGroupIds(String userId) async {
    final rows = await _client
        .from('member')
        .select('group_id')
        .eq('user_id', userId)
        .eq('status', 'active');
    return (rows as List)
        .map((r) => r['group_id'] as String)
        .toSet()
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchGroupsByIds(
      List<String> groupIds) async {
    final rows = await _client
        .from('group')
        .select(
            'group_id, group_name, group_code, base_currency, created_by, created_at')
        .inFilter('group_id', groupIds);
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchMembersByGroupIds(
      List<String> groupIds) async {
    final rows = await _client
        .from('member')
        .select('member_id, user_id, group_id, display_name, status')
        .inFilter('group_id', groupIds);
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }
}
