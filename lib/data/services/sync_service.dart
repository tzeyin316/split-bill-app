// lib/data/services/sync_service.dart

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../local/local_database.dart';
import '../repositories/profile_repository.dart';
import '../repositories/group_repository.dart';
import '../repositories/expense_repository.dart';
import '../repositories/payment_repository.dart';

/// Orchestrates push (local → Supabase) and pull (Supabase → local SQLite).
///
/// PUSH  — drains sync_status = pending rows in FK dependency order before
///         every pull, then sync_status = delete_pending rows (see
///         _pushDeletes).
/// PULL  — re-fetches the user's data scoped to their groups only.
///         Prunes stale rows among sync_status = synced only, never pending.
///
/// Profile, group/member, expense (+ children), and payment are all split
/// into their own Repository/Local/Remote layer (see
/// lib/data/repositories/, lib/data/local/, lib/data/remote/). This service
/// is now a pure orchestrator — it delegates every domain's push/pull to its
/// repository and no longer owns any table-specific logic itself, other
/// than the generic cross-table delete-push cascade below.
///
/// Privacy: other members' user_id is stored as null locally.
///
/// Triggers:
///   • App open with session  — app_router._redirect
///   • After sign in/sign up  — auth_controller
///   • Pull-to-refresh        — group_list_page
///   • Connectivity restored  — connectivity_plus stream
///   • After joining a group  — group_controller.claimMemberSlot (pullGroup)
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  final _db = LocalDatabase.instance;
  SupabaseClient get _client => Supabase.instance.client;

  // Shared by any concurrent caller instead of a bare bool guard — a bool
  // would let a second caller's `await syncAll()` resolve instantly as a
  // false "success" while the real sync (e.g. the router's background
  // fire-and-forget one on login) is still running. Sharing the Future lets
  // that second caller genuinely wait for the same sync to finish.
  Future<void>? _inFlightSync;

  // ── Init ───────────────────────────────────────────────────────────────────

  /// Call once from main() after Supabase.initialize and LocalDatabase warm-up.
  /// Registers the connectivity listener. Does NOT call syncAll() — the router
  /// triggers that once the session is confirmed restored.
  Future<void> init() async {
    Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online) {
        debugPrint('[SyncService] connectivity restored — syncing');
        syncAll();
      }
    });
  }

  // ── Public: full sync ──────────────────────────────────────────────────────

  /// Push all pending local rows then pull fresh data for all user groups.
  /// Concurrent calls are collapsed — only one sync runs at a time.
  Future<void> syncAll() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return Future.value();

    final existing = _inFlightSync;
    if (existing != null) return existing;

    final future = _runSyncAll(userId);
    _inFlightSync = future;
    future.whenComplete(() => _inFlightSync = null);
    return future;
  }

  Future<void> _runSyncAll(String userId) async {
    // One cheap, local check instead of letting every push/pull call inside
    // _push()/_pull() attempt the network and individually fail — offline,
    // that's a dozen-plus sequential socket timeouts before syncAll() even
    // returns. This is the same "online" signal already used by the
    // connectivity-restored listener below, just checked once up front.
    final results = await Connectivity().checkConnectivity();
    final online = results.any((r) => r != ConnectivityResult.none);
    if (!online) {
      debugPrint('[SyncService] sync skipped — offline');
      return;
    }

    try {
      debugPrint('[SyncService] ── sync start ──');
      await _push();
      await _pull(userId);
      debugPrint('[SyncService] ── sync complete ──');
    } catch (e) {
      debugPrint('[SyncService] sync error: $e');
    }
  }

  // ── Public: single-group pull (after join) ─────────────────────────────────

  /// Pulls all data for one group into local SQLite and awaits completion.
  /// Used by claimMemberSlot so the join page shows a loading indicator
  /// and navigates away only once everything is ready.
  ///
  /// Unlike the background _pull() used by syncAll(), every step here is run
  /// with throwOnError: true — joining is an online-only action, so if any
  /// part of the pull fails, the exception bubbles up to claimMemberSlot()
  /// which surfaces it to the user as an error instead of silently leaving
  /// local data incomplete.
  Future<void> pullGroup(String groupId, String userId) async {
    debugPrint('[SyncService] pulling group: $groupId');
    await GroupRepository.instance
        .pullGroups([groupId], throwOnError: true);
    await GroupRepository.instance
        .pullMembers([groupId], userId, throwOnError: true);
    await ExpenseRepository.instance
        .pullExpenses([groupId], throwOnError: true);
    final expenseIds =
        await ExpenseRepository.instance.getExpenseIdsForGroups([groupId]);
    await ExpenseRepository.instance
        .pullExpenseChildren(expenseIds, throwOnError: true);
    await PaymentRepository.instance
        .pullPayments([groupId], throwOnError: true);
    debugPrint('[SyncService] group pull complete: $groupId');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PUSH
  // FK order: group → member → expense → split/item/tax → assignment → receipt
  // payment is independent.
  // Uses upsert so retries after partial failure don't duplicate rows.
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _push() async {
    await _pushDeletes();
    await ProfileRepository.instance.pushPending();
    await GroupRepository.instance.pushPendingGroups();
    await GroupRepository.instance.pushPendingMembers();
    await ExpenseRepository.instance.pushPendingExpenses();
    await PaymentRepository.instance.pushPendingPayments();
  }

  // ── Delete push ──────────────────────────────────────────────────────────
  //
  // Mirrors the create/update push above but in reverse dependency order —
  // children must be deleted on Supabase before their parents, or the FK
  // constraints that protect against orphaned rows would reject the parent
  // delete. item_assignment → item/tax/receipt/split → expense. payment has
  // no local children and can go in any order. member is excluded entirely —
  // a membership row is never deleted, only its status changes (e.g. to
  // 'left'), handled separately by the normal create/update push above.
  //
  // A delete matching zero remote rows (already gone — deleted by another
  // device, or a retry of an already-successful push) is not an error; it's
  // treated the same as a successful delete.

  Future<void> _pushDeletes() async {
    await _pushAssignmentDeletes();
    await _pushTableDeletes('item');
    await _pushTableDeletes('tax');
    await _pushTableDeletes('receipt');
    await _pushTableDeletes('split');
    await _pushTableDeletes('expense');
    await _pushTableDeletes('payment');
  }

  Future<void> _pushTableDeletes(String table) async {
    final pk = _db.pkColumnFor(table);
    if (pk == null) return;

    final rows = await _db.getPendingDeletes(table);
    for (final row in rows) {
      final id = row[pk] as String;
      try {
        await _client.from(table).delete().eq(pk, id);
        await _db.hardDelete(table, id);
      } catch (e) {
        await _db.setSyncError(table, id, _short(e));
        debugPrint('[SyncService] $table delete push failed ($id): $e');
      }
    }
  }

  Future<void> _pushAssignmentDeletes() async {
    final rows = await ExpenseRepository.instance.getPendingDeleteAssignments();
    for (final row in rows) {
      final itemId = row['item_id'] as String;
      final memberId = row['member_id'] as String;
      try {
        await _client
            .from('item_assignment')
            .delete()
            .eq('item_id', itemId)
            .eq('member_id', memberId);
        await ExpenseRepository.instance.hardDeleteAssignment(itemId, memberId);
      } catch (e) {
        await ExpenseRepository.instance
            .setAssignmentSyncError(itemId, memberId, _short(e));
        debugPrint(
            '[SyncService] item_assignment delete push failed ($itemId, $memberId): $e');
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PULL (all user groups)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _pull(String userId) async {
    List<String> groupIds;
    try {
      groupIds = await GroupRepository.instance.getUserGroupIds(userId);
    } catch (e) {
      debugPrint('[SyncService] pull aborted — cannot resolve memberships: $e');
      return;
    }

    if (groupIds.isEmpty) {
      await ProfileRepository.instance.pull(userId);
      return;
    }

    await ProfileRepository.instance.pull(userId);
    await GroupRepository.instance.pullGroups(groupIds);
    await GroupRepository.instance.pullMembers(groupIds, userId);
    await ExpenseRepository.instance.pullExpenses(groupIds);
    final expenseIds =
        await ExpenseRepository.instance.getExpenseIdsForGroups(groupIds);
    await ExpenseRepository.instance.pullExpenseChildren(expenseIds);
    await PaymentRepository.instance.pullPayments(groupIds);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Helpers
  // ══════════════════════════════════════════════════════════════════════════

  String _short(Object e) {
    final s = e.toString();
    return s.length <= 200 ? s : s.substring(0, 200);
  }
}