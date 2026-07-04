// lib/data/services/sync_service.dart

import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../local/local_database.dart';

/// Orchestrates push (local → Supabase) and pull (Supabase → local SQLite).
///
/// PUSH  — drains synced=0 rows in FK dependency order before every pull.
/// PULL  — re-fetches the user's data scoped to their groups only.
///         Prunes stale rows among synced=1 only, never synced=0.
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
  static const _uuid = Uuid();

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
    await _pullGroups([groupId], throwOnError: true);
    await _pullMembers([groupId], userId, throwOnError: true);
    await _pullExpenses([groupId], throwOnError: true);
    await _pullExpenseChildren([groupId], throwOnError: true);
    await _pullPayments([groupId], throwOnError: true);
    debugPrint('[SyncService] group pull complete: $groupId');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PUSH
  // FK order: group → member → expense → split/item/tax → assignment → receipt
  // payment is independent.
  // Uses upsert so retries after partial failure don't duplicate rows.
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _push() async {
    await _pushProfile();
    await _pushGroups();
    await _pushMembers();
    await _pushExpensesWithChildren();
    await _pushPayments();
  }

  Future<void> _pushProfile() async {
    final rows = await _db.getUnsynced('profile');
    for (final row in rows) {
      final id = row['user_id'] as String;
      try {
        // Only username is user-editable; email/created_at are never pushed.
        await _client
            .from('profile')
            .update({'username': row['username']}).eq('user_id', id);
        await _db.markSynced('profile', id);
      } catch (e) {
        await _db.setSyncError('profile', id, _short(e));
        debugPrint('[SyncService] profile push failed ($id): $e');
      }
    }
  }

  Future<void> _pushGroups() async {
    final rows = await _db.getUnsynced('group');
    for (final row in rows) {
      final id = row['group_id'] as String;
      try {
        await _client.from('group').upsert(_stripSync(row));
        await _db.markSynced('group', id);
      } catch (e) {
        await _db.setSyncError('group', id, _short(e));
        debugPrint('[SyncService] group push failed ($id): $e');
      }
    }
  }

  Future<void> _pushMembers() async {
    final rows = await _db.getUnsynced('member');
    for (final row in rows) {
      final id = row['member_id'] as String;
      try {
        await _client.from('member').upsert(_stripSync(row));
        await _db.markSynced('member', id);
      } catch (e) {
        await _db.setSyncError('member', id, _short(e));
        debugPrint('[SyncService] member push failed ($id): $e');
      }
    }
  }

  Future<void> _pushExpensesWithChildren() async {
    final rows = await _db.getUnsynced('expense');
    for (final row in rows) {
      final expenseId = row['expense_id'] as String;
      try {
        await _client.from('expense').upsert(_stripSync(row));
        await _db.markSynced('expense', expenseId);
        await _pushChildRows('split', 'split_id', expenseId);
        await _pushItemsWithAssignments(expenseId);
        await _pushChildRows('tax', 'tax_id', expenseId);
        await _pushReceipts(expenseId);
      } catch (e) {
        await _db.setSyncError('expense', expenseId, _short(e));
        debugPrint('[SyncService] expense push failed ($expenseId): $e');
      }
    }
  }

  Future<void> _pushChildRows(
      String table, String pkCol, String expenseId) async {
    final rows = await _db.getUnsyncedByExpense(table, expenseId);
    for (final row in rows) {
      final id = row[pkCol] as String;
      try {
        await _client.from(table).upsert(_stripSync(row));
        await _db.markSynced(table, id);
      } catch (e) {
        await _db.setSyncError(table, id, _short(e));
      }
    }
  }

  Future<void> _pushItemsWithAssignments(String expenseId) async {
    final rows = await _db.getUnsyncedByExpense('item', expenseId);
    for (final row in rows) {
      final itemId = row['item_id'] as String;
      try {
        await _client.from('item').upsert(_stripSync(row));
        await _db.markSynced('item', itemId);
        final db = await _db.database;
        final assignments = await db.query(
          'item_assignment',
          where: 'synced = 0 AND item_id = ?',
          whereArgs: [itemId],
        );
        for (final a in assignments) {
          final memberId = a['member_id'] as String;
          try {
            await _client
                .from('item_assignment')
                .upsert(_stripSync(Map<String, dynamic>.from(a)));
            await _db.markAssignmentSynced(itemId, memberId);
          } catch (e) {
            await _db.setAssignmentSyncError(itemId, memberId, _short(e));
          }
        }
      } catch (e) {
        await _db.setSyncError('item', itemId, _short(e));
      }
    }
  }

  Future<void> _pushReceipts(String expenseId) async {
    final rows = await _db.getUnsyncedByExpense('receipt', expenseId);
    for (final row in rows) {
      final receiptId = row['receipt_id'] as String;
      try {
        String? onlinePath = row['online_path'] as String?;
        final localPath = row['local_path'] as String?;
        if (localPath != null && (onlinePath == null || onlinePath.isEmpty)) {
          final bytes = await File(localPath).readAsBytes();
          final key = 'receipts/$expenseId/${_uuid.v4()}.jpg';
          await _client.storage.from('receipts').uploadBinary(
                key,
                bytes,
                fileOptions: const FileOptions(contentType: 'image/jpeg'),
              );
          onlinePath = _client.storage.from('receipts').getPublicUrl(key);
        }
        await _client
            .from('receipt')
            .upsert({..._stripSync(row), 'online_path': onlinePath});
        final db = await _db.database;
        await db.update(
          'receipt',
          {'online_path': onlinePath, 'synced': 1, 'sync_error': null},
          where: 'receipt_id = ?',
          whereArgs: [receiptId],
        );
      } catch (e) {
        await _db.setSyncError('receipt', receiptId, _short(e));
        debugPrint('[SyncService] receipt push failed ($receiptId): $e');
      }
    }
  }

  Future<void> _pushPayments() async {
    final rows = await _db.getUnsynced('payment');
    for (final row in rows) {
      final id = row['payment_id'] as String;
      try {
        await _client.from('payment').upsert(_stripSync(row));
        await _db.markSynced('payment', id);
      } catch (e) {
        await _db.setSyncError('payment', id, _short(e));
        debugPrint('[SyncService] payment push failed ($id): $e');
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PULL (all user groups)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _pull(String userId) async {
    List<dynamic> memberRows;
    try {
      memberRows = await _client
          .from('member')
          .select('member_id, group_id, status')
          .eq('user_id', userId)
          .eq('status', 'active');
    } catch (e) {
      debugPrint('[SyncService] pull aborted — cannot resolve memberships: $e');
      return;
    }

    if (memberRows.isEmpty) {
      await _pullProfile(userId);
      return;
    }

    final groupIds =
        memberRows.map((r) => r['group_id'] as String).toSet().toList();

    await _pullProfile(userId);
    await _pullGroups(groupIds);
    await _pullMembers(groupIds, userId);
    await _pullExpenses(groupIds);
    await _pullExpenseChildren(groupIds);
    await _pullPayments(groupIds);
  }

  // ── Profile ────────────────────────────────────────────────────────────────

  Future<void> _pullProfile(String userId) async {
    try {
      final row = await _client
          .from('profile')
          .select('user_id, username, email, created_at')
          .eq('user_id', userId)
          .maybeSingle();
      if (row != null) {
        await _db.upsertSynced('profile', Map<String, dynamic>.from(row));
      }
    } catch (e) {
      debugPrint('[SyncService] profile pull failed: $e');
    }
  }

  // ── Groups ─────────────────────────────────────────────────────────────────

  Future<void> _pullGroups(List<String> groupIds,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _client
          .from('group')
          .select(
              'group_id, group_name, group_code, base_currency, created_by, created_at')
          .inFilter('group_id', groupIds);

      final remoteIds = <String>[];
      for (final row in rows as List) {
        final r = Map<String, dynamic>.from(row);
        remoteIds.add(r['group_id'] as String);
        // Null created_by — we only cache the current user's profile locally,
        // so other users' profile rows don't exist and the FK would fail.
        r['created_by'] = null;
        await _db.upsertSynced('group', r);
      }
      await _pruneByIds('"group"', 'group_id', groupIds, remoteIds);
    } catch (e) {
      debugPrint('[SyncService] groups pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  // ── Members ────────────────────────────────────────────────────────────────

  /// Pulls all members of the user's groups.
  /// Privacy: user_id is stored as null for every member except the current user.
  Future<void> _pullMembers(List<String> groupIds, String currentUserId,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _client
          .from('member')
          .select('member_id, user_id, group_id, display_name, status')
          .inFilter('group_id', groupIds);

      final remoteIdsByGroup = <String, List<String>>{};
      for (final row in rows as List) {
        final r = Map<String, dynamic>.from(row);
        final gid = r['group_id'] as String;
        final mid = r['member_id'] as String;
        remoteIdsByGroup.putIfAbsent(gid, () => []).add(mid);
        if (r['user_id'] != currentUserId) r['user_id'] = null;
        await _db.upsertSynced('member', r);
      }
      for (final gid in groupIds) {
        await _db.pruneStaleRows(
            'member', 'group_id', gid, remoteIdsByGroup[gid] ?? []);
      }
    } catch (e) {
      debugPrint('[SyncService] members pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  // ── Expenses ───────────────────────────────────────────────────────────────

  Future<void> _pullExpenses(List<String> groupIds,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _client
          .from('expense')
          .select(
              'expense_id, group_id, date, category, total_amount, currency, '
              'converted_amount, split_method, paid_by, income_tax_member_id, '
              'income_tax_category, exchange_rate, discount, rounding, '
              'myr_amount, description, created_at')
          .inFilter('group_id', groupIds);

      final remoteIdsByGroup = <String, List<String>>{};
      for (final row in rows as List) {
        final r = Map<String, dynamic>.from(row);
        final gid = r['group_id'] as String;
        remoteIdsByGroup
            .putIfAbsent(gid, () => [])
            .add(r['expense_id'] as String);
        await _db.upsertSynced('expense', r);
      }
      for (final gid in groupIds) {
        await _db.pruneStaleRows(
            'expense', 'group_id', gid, remoteIdsByGroup[gid] ?? []);
      }
    } catch (e) {
      debugPrint('[SyncService] expenses pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  // ── Expense children ───────────────────────────────────────────────────────

  Future<void> _pullExpenseChildren(List<String> groupIds,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    final db = await _db.database;
    final ph = groupIds.map((_) => '?').join(',');
    final expRows = await db.query(
      'expense',
      columns: ['expense_id'],
      where: 'group_id IN ($ph)',
      whereArgs: groupIds,
    );
    if (expRows.isEmpty) return;
    final expIds = expRows.map((r) => r['expense_id'] as String).toList();

    await _pullChildTable('split', 'split_id', 'expense_id', expIds,
        cols: 'split_id, expense_id, debtor_id, creditor_id, '
            'amount_owed, converted_amt_owed',
        throwOnError: throwOnError);
    await _pullItemsWithAssignments(expIds, throwOnError: throwOnError);
    await _pullChildTable('tax', 'tax_id', 'expense_id', expIds,
        cols: 'tax_id, expense_id, tax_name, tax_rate, '
            'tax_amount, converted_tax_amt',
        throwOnError: throwOnError);
    await _pullChildTable('receipt', 'receipt_id', 'expense_id', expIds,
        cols: 'receipt_id, expense_id, local_path, online_path',
        throwOnError: throwOnError);
  }

  Future<void> _pullChildTable(
    String table,
    String pkCol,
    String fkCol,
    List<String> fkValues, {
    required String cols,
    bool throwOnError = false,
  }) async {
    if (fkValues.isEmpty) return;
    try {
      final rows =
          await _client.from(table).select(cols).inFilter(fkCol, fkValues);

      final remoteIdsByParent = <String, List<String>>{};
      for (final row in rows as List) {
        final r = Map<String, dynamic>.from(row);
        final fkVal = r[fkCol] as String;
        remoteIdsByParent.putIfAbsent(fkVal, () => []).add(r[pkCol] as String);
        await _db.upsertSynced(table, r);
      }
      for (final fkVal in fkValues) {
        await _db.pruneStaleRows(
            table, fkCol, fkVal, remoteIdsByParent[fkVal] ?? []);
      }
    } catch (e) {
      debugPrint('[SyncService] $table pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  Future<void> _pullItemsWithAssignments(List<String> expenseIds,
      {bool throwOnError = false}) async {
    if (expenseIds.isEmpty) return;
    try {
      final rows = await _client
          .from('item')
          .select(
              'item_id, expense_id, item_name, quantity, unit_price, converted_price')
          .inFilter('expense_id', expenseIds);

      final remoteIdsByExpense = <String, List<String>>{};
      final allItemIds = <String>[];
      for (final row in rows as List) {
        final r = Map<String, dynamic>.from(row);
        final eid = r['expense_id'] as String;
        final iid = r['item_id'] as String;
        remoteIdsByExpense.putIfAbsent(eid, () => []).add(iid);
        allItemIds.add(iid);
        await _db.upsertSynced('item', r);
      }
      for (final eid in expenseIds) {
        await _db.pruneStaleRows(
            'item', 'expense_id', eid, remoteIdsByExpense[eid] ?? []);
      }
      if (allItemIds.isNotEmpty) {
        await _pullAssignments(allItemIds, throwOnError: throwOnError);
      }
    } catch (e) {
      debugPrint('[SyncService] items pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  Future<void> _pullAssignments(List<String> itemIds,
      {bool throwOnError = false}) async {
    if (itemIds.isEmpty) return;
    try {
      final rows = await _client
          .from('item_assignment')
          .select('item_id, member_id, quantity_assigned')
          .inFilter('item_id', itemIds);

      final remoteByItem = <String, List<String>>{};
      for (final row in rows as List) {
        final r = Map<String, dynamic>.from(row);
        final iid = r['item_id'] as String;
        remoteByItem.putIfAbsent(iid, () => []).add(r['member_id'] as String);
        await _db.upsertAssignmentSynced(r);
      }

      final db = await _db.database;
      for (final itemId in itemIds) {
        final remote = remoteByItem[itemId] ?? [];
        if (remote.isEmpty) {
          await db.delete('item_assignment',
              where: 'synced = 1 AND item_id = ?', whereArgs: [itemId]);
        } else {
          final ph = List.filled(remote.length, '?').join(',');
          await db.delete(
            'item_assignment',
            where: 'synced = 1 AND item_id = ? AND member_id NOT IN ($ph)',
            whereArgs: [itemId, ...remote],
          );
        }
      }
    } catch (e) {
      debugPrint('[SyncService] assignments pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  // ── Payments ───────────────────────────────────────────────────────────────

  Future<void> _pullPayments(List<String> groupIds,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _client
          .from('payment')
          .select('payment_id, from_member_id, to_member_id, group_id, '
              'description, ori_amount, converted_amount, currency, '
              'exchange_rate, payment_date')
          .inFilter('group_id', groupIds);

      final remoteIdsByGroup = <String, List<String>>{};
      for (final row in rows as List) {
        final r = Map<String, dynamic>.from(row);
        final gid = r['group_id'] as String;
        remoteIdsByGroup
            .putIfAbsent(gid, () => [])
            .add(r['payment_id'] as String);
        await _db.upsertSynced('payment', r);
      }
      for (final gid in groupIds) {
        await _db.pruneStaleRows(
            'payment', 'group_id', gid, remoteIdsByGroup[gid] ?? []);
      }
    } catch (e) {
      debugPrint('[SyncService] payments pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Helpers
  // ══════════════════════════════════════════════════════════════════════════

  Map<String, dynamic> _stripSync(Map<String, dynamic> row) {
    final copy = Map<String, dynamic>.from(row);
    copy.remove('synced');
    copy.remove('sync_error');
    return copy;
  }

  /// Deletes local rows in [table] (synced = 1 only) that were part of this
  /// sync's [attemptedIds] but did not come back in [remoteIds].
  ///
  /// CRITICAL: scoped to [attemptedIds] — never touches rows outside the set
  /// this pull actually queried. A thin/partial/empty remote response (e.g.
  /// an RLS policy gap, transient error) can therefore only affect the ids
  /// we intended to sync, not the entire table. This mirrors the safety
  /// guarantee pruneStaleRows gives every other table via its groupColumn
  /// scoping — "group" needed its own version since it has no parent
  /// groupColumn to scope by.
  Future<void> _pruneByIds(String table, String pkCol,
      List<String> attemptedIds, List<String> remoteIds) async {
    if (attemptedIds.isEmpty) return;
    final db = await _db.database;
    final phAttempted = List.filled(attemptedIds.length, '?').join(',');

    if (remoteIds.isEmpty) {
      await db.delete(
        table,
        where: 'synced = 1 AND $pkCol IN ($phAttempted)',
        whereArgs: attemptedIds,
      );
      return;
    }

    final phRemote = List.filled(remoteIds.length, '?').join(',');
    await db.delete(
      table,
      where:
          'synced = 1 AND $pkCol IN ($phAttempted) AND $pkCol NOT IN ($phRemote)',
      whereArgs: [...attemptedIds, ...remoteIds],
    );
  }

  String _short(Object e) {
    final s = e.toString();
    return s.length <= 200 ? s : s.substring(0, 200);
  }
}
