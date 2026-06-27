import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../models/group_model.dart';
import '../../models/member_model.dart';
import '../remote/supabase_client.dart';

class GroupRepository {
  GroupRepository._();
  static final GroupRepository instance = GroupRepository._();

  SupabaseClient get _client => SupabaseClientProvider.client;
  static const _uuid = Uuid();

  // ── Internal helpers ──────────────────────────────────────────────────────

  String _generateCode() {
    final rng = Random.secure();
    return List.generate(6, (_) => rng.nextInt(10)).join();
  }

  Future<String> _uniqueCode() async {
    for (var i = 0; i < 10; i++) {
      final code = _generateCode();
      try {
        final existing = await _client
            .from('group')
            .select('group_id')
            .eq('group_code', code)
            .maybeSingle();
        if (existing == null) return code;
      } catch (_) {
        return code;
      }
    }
    return _generateCode();
  }

  // ── Load groups ───────────────────────────────────────────────────────────

  Future<List<GroupModel>> loadMyGroups(String userId) async {
    final rows = await _client
        .from('member')
        .select(
            'group:group_id(group_id, group_name, group_code, base_currency, created_by, created_at)')
        .eq('user_id', userId)
        .eq('status', 'active');

    return (rows as List)
        .map((row) => GroupModel.fromMap(
            Map<String, dynamic>.from(row['group'] as Map)))
        .where((g) => g.groupId.isNotEmpty)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  // ── Create group ──────────────────────────────────────────────────────────

  Future<({String groupId, String groupCode})> createGroup({
    required String groupName,
    required String baseCurrency,
    required List<String> memberNames,
    required String createdByUserId,
  }) async {
    final groupId = _uuid.v4();
    final groupCode = await _uniqueCode();
    final createdAt = DateTime.now().toUtc().toIso8601String();

    await _client.from('group').insert({
      'group_id': groupId,
      'group_name': groupName,
      'group_code': groupCode,
      'base_currency': baseCurrency,
      'created_by': createdByUserId.isEmpty ? null : createdByUserId,
      'created_at': createdAt,
    });

    for (var i = 0; i < memberNames.length; i++) {
      final linkedUserId =
          (i == 0 && createdByUserId.isNotEmpty) ? createdByUserId : null;
      await _client.from('member').insert({
        'member_id': _uuid.v4(),
        'user_id': linkedUserId,
        'group_id': groupId,
        'display_name': memberNames[i],
        'status': 'active',
      });
    }

    return (groupId: groupId, groupCode: groupCode);
  }

  // ── Join group ────────────────────────────────────────────────────────────

  Future<({GroupModel group, List<MemberModel> allMembers, List<MemberModel> unclaimedMembers})>
      lookupGroupCode(String code) async {
    final row = await _client
        .from('group')
        .select(
            'group_id, group_name, base_currency, group_code, created_by, created_at')
        .eq('group_code', code.trim())
        .maybeSingle();

    if (row == null) {
      throw Exception(
          'Group not found. Please check the code and try again.');
    }

    final membersRaw = await _client
        .from('member')
        .select('member_id, group_id, display_name, user_id, status')
        .eq('group_id', row['group_id'] as String)
        .eq('status', 'active');

    final allMembers = (membersRaw as List)
        .map((m) => MemberModel.fromMap(Map<String, dynamic>.from(m as Map)))
        .toList();

    final unclaimed = allMembers.where((m) => !m.isClaimed).toList();

    return (
      group: GroupModel.fromMap(Map<String, dynamic>.from(row as Map)),
      allMembers: allMembers,
      unclaimedMembers: unclaimed,
    );
  }

  Future<void> claimMemberSlot({
    required String memberId,
    required String userId,
  }) async {
    await _client
        .from('member')
        .update({'user_id': userId}).eq('member_id', memberId);
  }

  // ── Leave group ───────────────────────────────────────────────────────────

  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    await _client
        .from('member')
        .update({'status': 'left'})
        .eq('group_id', groupId)
        .eq('user_id', userId);
  }
}
