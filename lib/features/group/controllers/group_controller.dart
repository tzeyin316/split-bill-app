import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class GroupResult {
  final bool success;
  final String? errorMessage;
  final dynamic data;

  const GroupResult.ok([this.data])
      : success = true,
        errorMessage = null;
  const GroupResult.fail(this.errorMessage)
      : success = false,
        data = null;
}

class GroupController {
  GroupController._();
  static final GroupController instance = GroupController._();

  SupabaseClient get _client => Supabase.instance.client;
  static const _uuid = Uuid();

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

  // ── Create Group Flow ─────────────────────────────────────────────────────

  Future<GroupResult> createGroup({
    required String groupName,
    required String baseCurrency,
    required List<String> memberNames,
    required String createdByUserId,
  }) async {
    try {
      final groupId = _uuid.v4();
      final groupCode = await _uniqueCode();
      final createdAt = DateTime.now().toUtc().toIso8601String();

      // Insert group into Supabase
      await _client.from('group').insert({
        'group_id': groupId,
        'group_name': groupName,
        'group_code': groupCode,
        'base_currency': baseCurrency,
        'created_by': createdByUserId.isEmpty ? null : createdByUserId,
        'created_at': createdAt,
      });

      // Insert all members into Supabase
      final memberIds = <String>[];
      for (var i = 0; i < memberNames.length; i++) {
        final memberId = _uuid.v4();
        memberIds.add(memberId);
        final linkedUserId =
            (i == 0 && createdByUserId.isNotEmpty) ? createdByUserId : null;
        await _client.from('member').insert({
          'member_id': memberId,
          'user_id': linkedUserId,
          'group_id': groupId,
          'display_name': memberNames[i],
          'status': 'active',
        });
      }

      return GroupResult.ok({'group_id': groupId, 'group_code': groupCode});
    } catch (e) {
      return const GroupResult.fail(
          'Could not create group. Please try again.');
    }
  }

  // ── Join Group Flow ───────────────────────────────────────────────────────

  Future<GroupResult> lookupGroupCode(String code) async {
    if (code.length != 6 || int.tryParse(code) == null) {
      return const GroupResult.fail('Please enter a valid 6-digit group code.');
    }

    try {
      final row = await _client
          .from('group')
          .select(
              'group_id, group_name, base_currency, group_code, created_by, created_at')
          .eq('group_code', code.trim())
          .maybeSingle();

      if (row == null) {
        return const GroupResult.fail(
            'Group not found. Please check the code and try again.');
      }

      final members = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', row['group_id'] as String)
          .eq('status', 'active');

      final unclaimed =
          (members as List).where((m) => m['user_id'] == null).toList();

      return GroupResult.ok({
        'group': row,
        'unclaimed_members': unclaimed,
        'all_members': members,
      });
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('network') ||
          msg.contains('socket') ||
          msg.contains('failed host lookup') ||
          msg.contains('connection refused') ||
          msg.contains('no address associated')) {
        return const GroupResult.fail(
            'No internet connection. Please check your network and try again.');
      }
      return GroupResult.fail('Error: ${e.toString()}');
    }
  }

  Future<GroupResult> claimMemberSlot({
    required String groupId,
    required String memberId,
    required String userId,
    required Map<String, dynamic> groupData,
    required List<dynamic> allMembers,
  }) async {
    try {
      await _client
          .from('member')
          .update({'user_id': userId}).eq('member_id', memberId);

      return const GroupResult.ok();
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('network') ||
          msg.contains('socket') ||
          msg.contains('failed host lookup') ||
          msg.contains('connection refused') ||
          msg.contains('no address associated')) {
        return const GroupResult.fail(
            'No internet connection. Please check your network and try again.');
      }
      return GroupResult.fail('Error: ${e.toString()}');
    }
  }

  // ── Load My Groups (Supabase) ─────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> loadMyGroups(String userId) async {
    try {
      final rows = await _client
          .from('member')
          .select(
              'group:group_id(group_id, group_name, group_code, base_currency, created_at)')
          .eq('user_id', userId)
          .eq('status', 'active');

      return (rows as List)
          .map((row) => Map<String, dynamic>.from(row['group'] as Map))
          .where((g) => g['group_id'] != null)
          .toList()
        ..sort((a, b) => (b['created_at'] as String)
            .compareTo(a['created_at'] as String));
    } catch (e) {
      return [];
    }
  }
}
