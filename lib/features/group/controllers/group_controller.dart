import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../data/local/local_database.dart';
import '../../../data/services/sync_service.dart';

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
  LocalDatabase get _db => LocalDatabase.instance;
  static const _uuid = Uuid();

  // ── Group code generation ──────────────────────────────────────────────────

  String _generateCode() {
    final rng = Random.secure();
    return List.generate(6, (_) => rng.nextInt(10)).join();
  }

  /// Tries to find a unique code remotely. Falls back to a locally-generated
  /// code when offline — the UNIQUE(group_code) constraint on Supabase is the
  /// backstop on sync push if a collision ever occurs.
  Future<String> _resolveGroupCode() async {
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
        // Offline — accept this code and let sync validate it.
        return code;
      }
    }
    return _generateCode();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE GROUP — offline-first
  //
  // Writes to local SQLite immediately (synced = 0) so the group appears
  // right away whether online or offline. Attempts an immediate Supabase
  // push; on failure the rows stay queued for SyncService to drain later.
  // ══════════════════════════════════════════════════════════════════════════

  Future<GroupResult> createGroup({
    required String groupName,
    required String baseCurrency,
    required List<String> memberNames,
    required String createdByUserId,
  }) async {
    try {
      final groupId = _uuid.v4();
      final createdAt = DateTime.now().toUtc().toIso8601String();
      final groupCode = await _resolveGroupCode();

      final groupRow = <String, dynamic>{
        'group_id': groupId,
        'group_name': groupName,
        'group_code': groupCode,
        'base_currency': baseCurrency,
        // created_by is stored as null locally because we never cache other
        // users' profiles, so the FK would fail. Still sent to Supabase on push.
        'created_by': null,
        'created_at': createdAt,
      };

      final memberRows = <Map<String, dynamic>>[];
      for (var i = 0; i < memberNames.length; i++) {
        memberRows.add({
          'member_id': _uuid.v4(),
          'user_id':
              (i == 0 && createdByUserId.isNotEmpty) ? createdByUserId : null,
          'group_id': groupId,
          'display_name': memberNames[i],
          'status': 'active',
        });
      }

      // 1) Write locally first (synced = 0) — visible immediately.
      await _db.insertLocal('group', groupRow);
      for (final m in memberRows) {
        await _db.insertLocal('member', m);
      }

      // 2) Best-effort immediate push to Supabase. Pass the real created_by
      //    to Supabase even though we store null locally.
      await _tryPushNewGroup(
        groupRow: {
          ...groupRow,
          'created_by': createdByUserId.isEmpty ? null : createdByUserId
        },
        memberRows: memberRows,
        localGroupId: groupId,
      );

      return GroupResult.ok({'group_id': groupId, 'group_code': groupCode});
    } catch (e) {
      return const GroupResult.fail(
          'Could not create group. Please try again.');
    }
  }

  Future<void> _tryPushNewGroup({
    required Map<String, dynamic> groupRow,
    required List<Map<String, dynamic>> memberRows,
    required String localGroupId,
  }) async {
    try {
      await _client.from('group').insert(groupRow);
      await _db.markSynced('group', localGroupId);

      for (final m in memberRows) {
        await _client.from('member').insert(m);
        await _db.markSynced('member', m['member_id'] as String);
      }
    } catch (e) {
      // Offline or failed — rows stay synced = 0 for SyncService to retry.
      await _db.setSyncError('group', localGroupId, _short(e));
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // JOIN GROUP — online only
  //
  // Looking up a group code and claiming a slot both require the network.
  // After a successful join, SyncService.syncAll() pulls the full group data
  // (expenses, payments, all members) into local SQLite cleanly.
  // No manual SQLite writes here — syncAll() handles everything.
  // ══════════════════════════════════════════════════════════════════════════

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
      return GroupResult.fail(_networkOrGeneric(e));
    }
  }

  /// Claims a member slot in a group. Online only.
  /// Awaits a full pull of the joined group's data before returning so the
  /// caller can show a loading state and navigate away only once everything
  /// — group info, all members, expenses, payments — is in local SQLite.
  ///
  /// Joining is entirely online: if the member-slot update fails OR the
  /// follow-up pull fails (network drop, etc.), the exception is caught
  /// below and returned as GroupResult.fail so join_group_page shows an
  /// error instead of silently navigating away with incomplete local data.
  /// Note: if the update succeeds but the pull fails, the user IS already
  /// joined on Supabase — retrying just re-runs the (idempotent) update and
  /// the pull again, it won't double-claim the slot.

  Future<GroupResult> claimMemberSlot({
    required String groupId,
    required String memberId,
    required String userId,
    required Map<String, dynamic> groupData,
    required List<dynamic> allMembers,
  }) async {
    try {
      final updated = await _client
          .from('member')
          .update({'user_id': userId})
          .eq('member_id', memberId)
          .select();

      if ((updated as List).isEmpty) {
        return const GroupResult.fail('No rows were updated.');
      }

      await SyncService.instance.pullGroup(groupId, userId);

      return const GroupResult.ok();
    } on PostgrestException catch (e) {
      return GroupResult.fail(e.message);
      // Or:
      // return GroupResult.fail('${e.code}: ${e.message}');
    } catch (e) {
      return GroupResult.fail(e.toString());
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LOAD MY GROUPS — local-first
  //
  // Always reads from local SQLite so offline-created and synced groups both
  // appear. The heavy sync (pull from Supabase) is handled by SyncService;
  // this method just returns what's in local cache.
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> loadMyGroups(String userId) async {
    return _db.getGroupsByUser(userId);
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  String _networkOrGeneric(Object e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('network') ||
        msg.contains('socket') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection refused') ||
        msg.contains('no address associated')) {
      return 'No internet connection. Please check your network and try again.';
    }
    return 'Error: ${e.toString()}';
  }

  String _short(Object e) {
    final s = e.toString();
    return s.length <= 200 ? s : s.substring(0, 200);
  }
}
