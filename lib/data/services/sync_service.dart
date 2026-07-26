// lib/data/services/sync_service.dart

import 'dart:async';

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

  // Router gate. False until the initial full syncAll() driven by
  // SyncingPage completes once this session — see syncing_page.dart and
  // app_router._redirect. While false, the router routes EVERY logged-in
  // entry (cold start, sign in, sign up) through SyncingPage so local
  // SQLite is guaranteed populated before HomePage's IndexedStack — and the
  // one-shot initState reads inside it — ever build. Reset on sign-out
  // (auth_controller.signOut) and on session-expiry logout (app_router)
  // because clearAllLocalData wipes local data, so the next user on this
  // device must be gated and repopulated again rather than landing on an
  // empty DB with the gate stuck open.
  bool _initialSyncDone = false;
  bool get initialSyncDone => _initialSyncDone;
  void markInitialSyncDone() => _initialSyncDone = true;
  void resetInitialSync() => _initialSyncDone = false;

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
      await Future(() async {
        await _push();
        await _pull(userId);
      }).timeout(const Duration(seconds: 8));
      debugPrint('[SyncService] ── sync complete ──');
    } on TimeoutException {
      debugPrint(
          '[SyncService] sync timed out after 8s — continuing with local data');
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
    await GroupRepository.instance.pullGroups([groupId], throwOnError: true);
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

  // ── Public: activity-feed sync (pull-to-refresh on the activity tab) ───────

  /// Push pending expense-domain rows (expense + split/item/tax/receipt/
  /// item_assignment) and payment rows, then pull fresh expense + payment
  /// data for one group.
  ///
  /// Narrower than [syncAll] on purpose — the activity tab's pull-to-refresh
  /// only needs the expense/payment feed to be current, not profile/group/
  /// member. Concurrent calls aren't collapsed the way [syncAll] is; this
  /// is a short, user-initiated, single-group action rather than a
  /// background one, so overlapping calls are expected to just both run.
  Future<void> syncActivity(String groupId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return;

    final results = await Connectivity().checkConnectivity();
    final online = results.any((r) => r != ConnectivityResult.none);
    if (!online) {
      debugPrint('[SyncService] activity sync skipped — offline');
      return;
    }

    try {
      debugPrint('[SyncService] ── activity sync start ($groupId) ──');
      await _pushActivityDeletes();
      await ExpenseRepository.instance.pushPendingExpenses();
      await PaymentRepository.instance.pushPendingPayments();
      await ExpenseRepository.instance.pullExpenses([groupId]);
      final expenseIds =
          await ExpenseRepository.instance.getExpenseIdsForGroups([groupId]);
      await ExpenseRepository.instance.pullExpenseChildren(expenseIds);
      await PaymentRepository.instance.pullPayments([groupId]);
      debugPrint('[SyncService] ── activity sync complete ($groupId) ──');
    } catch (e) {
      debugPrint('[SyncService] activity sync error: $e');
    }
  }

  // ── Public: group-list sync (pull-to-refresh on the group list page) ───────

  /// Push pending group/member rows, then pull fresh group + member data for
  /// every group the user belongs to.
  ///
  /// Narrower than [syncAll] on purpose, same reasoning as [syncActivity]:
  /// the group list's pull-to-refresh only needs group/member data to be
  /// current, not each group's full expense/payment history. No delete push
  /// here — groups aren't hard-deleted (see _pushDeletes' table list) and
  /// member rows are never deleted either, only status-changed, which the
  /// normal pushPendingMembers() above already covers.
  Future<void> syncGroups() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return;

    final results = await Connectivity().checkConnectivity();
    final online = results.any((r) => r != ConnectivityResult.none);
    if (!online) {
      debugPrint('[SyncService] group sync skipped — offline');
      return;
    }

    try {
      debugPrint('[SyncService] ── group sync start ──');
      await GroupRepository.instance.pushPendingGroups();
      await GroupRepository.instance.pushPendingMembers();

      List<String> groupIds;
      try {
        groupIds = await GroupRepository.instance.getUserGroupIds(userId);
      } catch (e) {
        debugPrint(
            '[SyncService] group sync aborted — cannot resolve memberships: $e');
        return;
      }

      if (groupIds.isEmpty) {
        debugPrint('[SyncService] ── group sync complete (no groups) ──');
        return;
      }

      await GroupRepository.instance.pullGroups(groupIds);
      await GroupRepository.instance.pullMembers(groupIds, userId);
      debugPrint('[SyncService] ── group sync complete ──');
    } catch (e) {
      debugPrint('[SyncService] group sync error: $e');
    }
  }

  /// Same subset of [_pushDeletes] that applies to the activity feed —
  /// item_assignment → item/tax/receipt/split → expense, plus payment.
  /// No group/member deletes, matching [syncActivity]'s narrower scope.
  Future<void> _pushActivityDeletes() async {
    await _pushAssignmentDeletes();
    await _pushTableDeletes('item');
    await _pushTableDeletes('tax');
    await _pushTableDeletes('receipt');
    await _pushTableDeletes('split');
    await _pushTableDeletes('expense');
    await _pushTableDeletes('payment');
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
