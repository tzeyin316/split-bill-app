import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/repositories/group_repository.dart';
import '../../onboarding/controllers/demo_data_controller.dart';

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

// ─────────────────────────────────────────────────────────────────────────────
// GroupController
//
// Manages UI-facing state, validates input, calls GroupRepository — never
// touches SQLite or Supabase directly. Every method wraps the repository
// call in a GroupResult so pages don't need to know whether something threw
// or just returned; join_group_page/create_group_page/group_list_page all
// keep working against the same contract they always have.
// ─────────────────────────────────────────────────────────────────────────────

class GroupController {
  GroupController._();
  static final GroupController instance = GroupController._();

  final GroupRepository _repository = GroupRepository.instance;

  // ── Create group ──────────────────────────────────────────────────────────

  Future<GroupResult> createGroup({
    required String groupName,
    required String baseCurrency,
    required List<String> memberNames,
    required String createdByUserId,
  }) async {
    if (createdByUserId.isEmpty) {
      return const GroupResult.fail(
          'Could not create group. Please try again.');
    }

    try {
      final data = await _repository.createGroup(
        groupName: groupName,
        baseCurrency: baseCurrency,
        createdByUserId: createdByUserId,
        memberNames: memberNames,
      );
      return GroupResult.ok(data);
    } catch (e) {
      return GroupResult.fail(_networkOrGeneric(e,
          fallback: 'Could not create group. Please try again.'));
    }
  }

  // ── Join group ────────────────────────────────────────────────────────────

  Future<GroupResult> lookupGroupCode(String code) async {
    final trimmed = code.trim();
    if (trimmed.length != 6 || int.tryParse(trimmed) == null) {
      return const GroupResult.fail('Please enter a valid 6-digit group code.');
    }

    try {
      final data = await _repository.lookupGroupCode(trimmed);
      return GroupResult.ok(data);
    } catch (e) {
      return GroupResult.fail(_networkOrGeneric(e,
          fallback: "Couldn't find that group. Please try again."));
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
      await _repository.claimMemberSlot(
        groupId: groupId,
        memberId: memberId,
        userId: userId,
      );
      return const GroupResult.ok();
    } on PostgrestException catch (e) {
      final groupName = groupData['group_name'] as String? ?? 'this group';
      // 23505 = unique_violation. join_group_page already checks for an
      // existing membership before letting someone pick a member slot, so
      // this only fires on a race (e.g. joined from another device between
      // lookup and claim) — same friendly message either way, never the
      // raw Postgres error.
      if (e.code == '23505') {
        return GroupResult.fail("You're already in this group, $groupName.");
      }
      return const GroupResult.fail(
          "Couldn't join the group. Please try again.");
    } catch (e) {
      return const GroupResult.fail(
          "Couldn't join the group. Please try again.");
    }
  }

  // ── Leave group ───────────────────────────────────────────────────────────

  /// Never fails from the caller's point of view — GroupRepository already
  /// falls back to a local-only pending write if the remote update fails,
  /// so leaving always takes effect immediately either way.
  Future<GroupResult> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    await _repository.leaveGroup(groupId: groupId, userId: userId);
    return const GroupResult.ok();
  }

  // ── Edit group ────────────────────────────────────────────────────────────

  Future<GroupResult> updateGroupName({
    required String groupId,
    required String groupName,
  }) async {
    final trimmed = groupName.trim();
    if (trimmed.isEmpty) {
      return const GroupResult.fail('Please enter a group title.');
    }
    await _repository.updateGroupName(groupId: groupId, groupName: trimmed);
    return const GroupResult.ok();
  }

  Future<GroupResult> renameMember({
    required String memberId,
    required String displayName,
  }) async {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) {
      return const GroupResult.fail('Name cannot be empty.');
    }
    await _repository.renameMember(memberId: memberId, displayName: trimmed);
    return const GroupResult.ok();
  }

  Future<GroupResult> removeMember(String memberId) async {
    await _repository.removeMember(memberId);
    return const GroupResult.ok();
  }

  Future<GroupResult> addMember({
    required String groupId,
    required String displayName,
  }) async {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) {
      return const GroupResult.fail('Name cannot be empty.');
    }
    await _repository.addMember(groupId: groupId, displayName: trimmed);
    return const GroupResult.ok();
  }

  Future<List<Map<String, dynamic>>> getMembersByGroup(String groupId) {
    return _repository.getMembersByGroup(groupId);
  }

  /// Display/lookup use — includes 'left' members, unlike getMembersByGroup.
  /// Use this for resolving member_id → display_name in balances, activity
  /// feeds, and history; use getMembersByGroup for pickers where a departed
  /// member shouldn't be selectable for a new expense or payment.
  Future<List<Map<String, dynamic>>> getAllMembersByGroup(String groupId) {
    if (groupId == DemoDataController.demoGroupId) {
      final userId = Supabase.instance.client.auth.currentUser?.id ?? '';
      return Future.value(DemoDataController.instance.demoMembers(userId));
    }
    return _repository.getAllMembersByGroup(groupId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LOAD MY GROUPS — local-first
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> loadMyGroups(String userId) async {
    return _repository.loadMyGroups(userId);
  }

  /// Single-group read — e.g. for the invite dialog's group_code lookup.
  Future<Map<String, dynamic>?> getGroup(String groupId) {
    return _repository.getGroup(groupId);
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  String _networkOrGeneric(Object e, {required String fallback}) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('network') ||
        msg.contains('socket') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection refused') ||
        msg.contains('no address associated')) {
      return 'No internet connection. Please check your network and try again.';
    }
    return fallback;
  }
}
