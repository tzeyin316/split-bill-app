import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../data/local/local_database.dart';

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

      // SQLite Local Group Cache
      await LocalDatabase.instance.insertGroup(
        groupId: groupId,
        groupName: groupName,
        groupCode: groupCode,
        baseCurrency: baseCurrency,
        createdBy: createdByUserId,
        createdAt: createdAt,
      );

      // SQLite — Member List Allocation
      final memberIds = <String>[];
      for (var i = 0; i < memberNames.length; i++) {
        final memberId = _uuid.v4();
        memberIds.add(memberId);

        final linkedUserId =
            (i == 0 && createdByUserId.isNotEmpty) ? createdByUserId : null;

        await LocalDatabase.instance.insertMember(
          memberId: memberId,
          groupId: groupId,
          displayName: memberNames[i],
          userId: linkedUserId,
        );
      }

      // Remote Sync — Cloud Table Insert
      try {
        final groupPayload = {
          'group_id': groupId,
          'group_name': groupName,
          'group_code': groupCode,
          'base_currency': baseCurrency,
          'created_by': createdByUserId.isEmpty ? null : createdByUserId,
          'created_at': createdAt,
        };
        print('[Supabase] inserting group: $groupPayload');
        await _client.from('group').insert(groupPayload);
        await LocalDatabase.instance.markGroupSynced(groupId);
        print('[Supabase] group insert SUCCESS');
      } catch (e) {
        print('[Supabase] group insert FAILED: $e');
      }

      // Remote Sync — Bulk Member Insertion
      for (var i = 0; i < memberNames.length; i++) {
        final linkedUserId =
            (i == 0 && createdByUserId.isNotEmpty) ? createdByUserId : null;
        try {
          final memberPayload = {
            'member_id': memberIds[i],
            'user_id': linkedUserId,
            'group_id': groupId,
            'display_name': memberNames[i],
            'status': 'active',
          };
          print('[Supabase] inserting member[$i]: $memberPayload');
          await _client.from('member').insert(memberPayload);
          await LocalDatabase.instance.markMemberSynced(memberIds[i]);
          print('[Supabase] member[$i] insert SUCCESS');
        } catch (e) {
          print('[Supabase] member[$i] insert FAILED: $e');
        }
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
      print('[Supabase] lookupGroupCode FAILED: $e');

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
      print('[Supabase] claimMemberSlot: memberId=$memberId userId=$userId');
      await _client
          .from('member')
          .update({'user_id': userId}).eq('member_id', memberId);
      print('[Supabase] claimMemberSlot UPDATE SUCCESS');

      await LocalDatabase.instance.insertGroupSynced(
        groupId: groupData['group_id'] as String,
        groupName: groupData['group_name'] as String,
        groupCode: groupData['group_code'] as String,
        baseCurrency: groupData['base_currency'] as String,
        createdBy: groupData['created_by'] as String?,
        createdAt: groupData['created_at'] as String,
      );

      for (final m in allMembers) {
        final mId = m['member_id'] as String;
        final claimedUserId =
            mId == memberId ? userId : (m['user_id'] as String?);
        await LocalDatabase.instance.insertMemberSynced(
          memberId: mId,
          groupId: groupId,
          displayName: m['display_name'] as String? ?? '',
          userId: claimedUserId,
        );
      }

      return const GroupResult.ok();
    } catch (e) {
      print('[Supabase] claimMemberSlot FAILED: $e');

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
          .select('group:group_id(group_id, group_name, group_code, base_currency, created_at)')
          .eq('user_id', userId)
          .eq('status', 'active');

      return (rows as List)
          .map((row) => Map<String, dynamic>.from(row['group'] as Map))
          .where((g) => g['group_id'] != null)
          .toList()
        ..sort((a, b) => (b['created_at'] as String)
            .compareTo(a['created_at'] as String));
    } catch (e) {
      print('[Supabase] loadMyGroups FAILED: $e');
      return [];
    }
  }
}