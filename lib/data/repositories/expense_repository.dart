import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../local/local_database.dart';
import '../local/expense_local.dart';
import '../remote/expense_remote.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ExpenseRepository
//
// Business logic for expense + item + tax + split + receipt +
// item_assignment. Offline-first throughout: every write lands in SQLite
// immediately (so the UI never blocks on connectivity), then a best-effort
// push happens right away — on failure the row(s) just stay pending and get
// retried by the next SyncService sync.
//
// createExpense / updateExpense:  offline-first (write local, push now)
// deleteExpense:                  single-call cascade delete (see below)
// getExpenseDetail / getExpensesByGroup: local-first reads
// pushPendingExpenses / pullExpenses / pullExpenseChildren: for SyncService
//
// ── Why deleteExpense only ever touches the expense row ──────────────────
// item/tax/split/receipt → expense and item_assignment → item are ON DELETE
// CASCADE on Supabase, so deleting the expense row remotely removes every
// child automatically — no separate remote calls needed for them. Locally,
// since a "delete" is really an UPDATE to a tombstone (not a real DELETE)
// until it's actually pushed, SQLite's own cascade never gets a chance to
// fire for the children that way — so they're hard-deleted immediately and
// unconditionally instead (see ExpenseLocalDataSource.hardDeleteExpenseChildren).
// They're never independently tracked as pending deletes; only the parent
// expense's delete is ever pushed.
//
// This is different from the *edit-time* wipe-and-reinsert case (replacing
// an expense's children while the expense itself stays alive) — there, the
// parent isn't going away, so each old child genuinely needs its own
// tombstone-or-hard-delete decision and its own push, same as any other
// table's delete.
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseRepository {
  ExpenseRepository._();
  static final ExpenseRepository instance = ExpenseRepository._();

  final ExpenseLocalDataSource _local = ExpenseLocalDataSource.instance;
  final ExpenseRemoteDataSource _remote = ExpenseRemoteDataSource.instance;
  static const _uuid = Uuid();

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE — offline-first
  // ══════════════════════════════════════════════════════════════════════════

  /// [expenseRow] must already include 'expense_id'. [receiptLocalPath], if
  /// given, is the picked/scanned receipt image's local file path — the
  /// receipt row is created with online_path = null and gets uploaded on
  /// push.
  Future<void> createExpense({
    required Map<String, dynamic> expenseRow,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> taxes,
    required List<Map<String, dynamic>> splits,
    required List<Map<String, dynamic>> assignments,
    String? receiptLocalPath,
  }) async {
    final expenseId = expenseRow['expense_id'] as String;

    // 1. Write everything locally first — visible immediately, online or
    //    offline.
    await _local.insertExpenseLocal(expenseRow);
    for (final item in items) {
      await _local.insertItemLocal(item);
    }
    for (final tax in taxes) {
      await _local.insertTaxLocal(tax);
    }
    for (final split in splits) {
      await _local.insertSplitLocal(split);
    }
    for (final a in assignments) {
      await _local.insertAssignmentLocal(a);
    }
    if (receiptLocalPath != null) {
      await _local.insertReceiptLocal({
        'receipt_id': _uuid.v4(),
        'expense_id': expenseId,
        'local_path': receiptLocalPath,
        'online_path': null,
      });
    }

    // 2. Best-effort immediate push. On failure everything stays pending
    //    for SyncService to retry.
    await _pushExpense(expenseId, expenseRow);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // UPDATE — offline-first, wipe-and-reinsert children
  // ══════════════════════════════════════════════════════════════════════════

  /// [expenseFields] should NOT include expense_id or any sync_* columns.
  /// Replaces every existing item/tax/split/receipt/item_assignment row
  /// with the freshly-provided sets — same "wipe and reinsert" shape the
  /// expense form already used online-only, just offline-first now.
  Future<void> updateExpense({
    required String expenseId,
    required Map<String, dynamic> expenseFields,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> taxes,
    required List<Map<String, dynamic>> splits,
    required List<Map<String, dynamic>> assignments,
    String? newReceiptLocalPath,
  }) async {
    // 1. Update the parent expense row locally.
    await _local.updateExpenseFields(
      expenseId: expenseId,
      fields: expenseFields,
      syncStatus: LocalDatabase.statusPending,
    );

    // 2. Wipe existing children — each one gets its own tombstone-or-
    //    hard-delete decision (the parent expense isn't being deleted here,
    //    so there's no cascade to lean on the way deleteExpense does).
    await _wipeChildrenForEdit(expenseId);

    // 3. Insert the fresh set.
    for (final item in items) {
      await _local.insertItemLocal(item);
    }
    for (final tax in taxes) {
      await _local.insertTaxLocal(tax);
    }
    for (final split in splits) {
      await _local.insertSplitLocal(split);
    }
    for (final a in assignments) {
      await _local.insertAssignmentLocal(a);
    }
    if (newReceiptLocalPath != null) {
      await _local.insertReceiptLocal({
        'receipt_id': _uuid.v4(),
        'expense_id': expenseId,
        'local_path': newReceiptLocalPath,
        'online_path': null,
      });
    }

    // 4. Best-effort immediate push of the parent + freshly-inserted
    //    children. The old children's deletes are picked up by the next
    //    scheduled sync's delete-push phase, same as any other tombstone —
    //    editing isn't the primary "delete" action, so there's no need to
    //    rush that part specifically.
    final row = await _local.getExpense(expenseId);
    if (row != null) {
      await _pushExpense(expenseId, row);
    }
  }

  Future<void> _wipeChildrenForEdit(String expenseId) async {
    final items = await _local.getItemsByExpense(expenseId);
    for (final item in items) {
      final itemId = item['item_id'] as String;
      final assignments = await _local.getAssignmentsByItems([itemId]);
      for (final a in assignments) {
        await _local.deleteOrMarkPendingAssignment(
            itemId, a['member_id'] as String);
      }
      await _local.deleteOrMarkPendingChild('item', itemId);
    }

    final taxes = await _local.getTaxesByExpense(expenseId);
    for (final t in taxes) {
      await _local.deleteOrMarkPendingChild('tax', t['tax_id'] as String);
    }

    final splits = await _local.getSplitsByExpense(expenseId);
    for (final s in splits) {
      await _local.deleteOrMarkPendingChild('split', s['split_id'] as String);
    }

    final receipts = await _local.getReceiptByExpense(expenseId);
    for (final r in receipts) {
      await _local.deleteOrMarkPendingChild(
          'receipt', r['receipt_id'] as String);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DELETE — single-call cascade
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> deleteExpense(String expenseId) async {
    // Children never get their own tombstone here — see the class doc
    // comment for why. Remove them from local SQLite immediately.
    await _local.hardDeleteExpenseChildren(expenseId);

    // The expense itself follows the normal tombstone-or-hard-delete rule.
    await _local.deleteOrMarkExpensePending(expenseId);

    // Best-effort immediate push: a single DELETE, relying on Supabase's
    // real FK cascade for the children.
    try {
      await _remote.deleteExpense(expenseId);
      await _local.hardDeleteExpense(expenseId);
    } catch (e) {
      debugPrint(
          '[ExpenseRepository] deleteExpense push failed ($expenseId): $e');
      // Offline or failed — the expense stays tombstoned (if it was already
      // synced) for the next sync's delete-push phase to retry.
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LOCAL-FIRST READS
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> getExpensesByGroup(String groupId) {
    return _local.getExpensesByGroup(groupId);
  }

  /// Cross-group — every tax-tagged expense for the given member_ids,
  /// regardless of which group each expense belongs to. Used by
  /// TaxRepository, which aggregates across every group a user is in.
  Future<List<Map<String, dynamic>>> getExpensesByTaxMember(
    List<String> memberIds, {
    DateTime? start,
    DateTime? end,
  }) {
    return _local.getExpensesByTaxMember(memberIds, start: start, end: end);
  }

  Future<List<Map<String, dynamic>>> getReceiptsByExpenseIds(
      List<String> expenseIds) {
    return _local.getReceiptsByExpenseIds(expenseIds);
  }

  /// Returns the full detail for one expense: header + items + taxes +
  /// splits + receipt + item_assignments (keyed item_id → member_id →
  /// quantity).
  Future<Map<String, dynamic>> getExpenseDetail(String expenseId) async {
    final expense = await _local.getExpense(expenseId);
    final items = await _local.getItemsByExpense(expenseId);
    final taxes = await _local.getTaxesByExpense(expenseId);
    final splits = await _local.getSplitsByExpense(expenseId);
    final receipts = await _local.getReceiptByExpense(expenseId);

    final itemIds = items.map((i) => i['item_id'] as String).toList();
    final assignmentRows = await _local.getAssignmentsByItems(itemIds);
    final assignments = <String, Map<String, double>>{};
    for (final row in assignmentRows) {
      final itemId = row['item_id'] as String;
      final memberId = row['member_id'] as String;
      final qty = (row['quantity_assigned'] as num).toDouble();
      assignments.putIfAbsent(itemId, () => {})[memberId] = qty;
    }

    return {
      'expense': expense,
      'items': items,
      'taxes': taxes,
      'splits': splits,
      'receipt': receipts.isEmpty ? null : receipts.first,
      'item_assignments': assignments,
    };
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Sync coordination (called by SyncService)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> pushPendingExpenses() async {
    final rows = await _local.getPendingExpenses();
    for (final row in rows) {
      await _pushExpense(row['expense_id'] as String, row);
    }
  }

  Future<void> _pushExpense(
      String expenseId, Map<String, dynamic> expenseRow) async {
    try {
      await _remote.upsertExpense(_stripSync(expenseRow));
      await _local.markSynced('expense', expenseId);
    } catch (e) {
      await _local.setSyncError('expense', expenseId, _shortError(e));
      debugPrint('[ExpenseRepository] expense push failed ($expenseId): $e');
      return;
    }

    await _pushChildRows('split', 'split_id', expenseId);
    await _pushItemsWithAssignments(expenseId);
    await _pushChildRows('tax', 'tax_id', expenseId);
    await _pushReceipts(expenseId);
  }

  Future<void> _pushChildRows(
      String table, String pkCol, String expenseId) async {
    final rows = await _local.getPendingChildren(table, expenseId);
    for (final row in rows) {
      final id = row[pkCol] as String;
      try {
        await _remote.upsertChildRow(table, _stripSync(row));
        await _local.markSynced(table, id);
      } catch (e) {
        await _local.setSyncError(table, id, _shortError(e));
      }
    }
  }

  Future<void> _pushItemsWithAssignments(String expenseId) async {
    final rows = await _local.getPendingChildren('item', expenseId);
    for (final row in rows) {
      final itemId = row['item_id'] as String;
      try {
        await _remote.upsertChildRow('item', _stripSync(row));
        await _local.markSynced('item', itemId);

        final assignments = await _local.getAssignmentsByItems([itemId]);
        final pending = assignments.where(
            (a) => (a['sync_status'] as int?) == LocalDatabase.statusPending);
        for (final a in pending) {
          final memberId = a['member_id'] as String;
          try {
            await _remote.upsertAssignment(_stripSync(a));
            await _local.markAssignmentSynced(itemId, memberId);
          } catch (e) {
            await _local.setAssignmentSyncError(
                itemId, memberId, _shortError(e));
          }
        }
      } catch (e) {
        await _local.setSyncError('item', itemId, _shortError(e));
      }
    }
  }

  Future<void> _pushReceipts(String expenseId) async {
    final rows = await _local.getPendingChildren('receipt', expenseId);
    for (final row in rows) {
      final receiptId = row['receipt_id'] as String;
      try {
        String? onlinePath = row['online_path'] as String?;
        final localPath = row['local_path'] as String?;
        if (localPath != null && (onlinePath == null || onlinePath.isEmpty)) {
          onlinePath = await _remote.uploadReceipt(
            expenseId: expenseId,
            receiptId: receiptId,
            localPath: localPath,
          );
        }
        await _remote.upsertChildRow(
            'receipt', {..._stripSync(row), 'online_path': onlinePath});
        await _local.updateReceiptOnlinePath(
            receiptId: receiptId, onlinePath: onlinePath!);
      } catch (e) {
        await _local.setSyncError('receipt', receiptId, _shortError(e));
        debugPrint('[ExpenseRepository] receipt push failed ($receiptId): $e');
      }
    }
  }

  /// Group_ids' expenses this pull is scoped to — called by SyncService.
  Future<void> pullExpenses(List<String> groupIds,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _remote.fetchExpensesByGroupIds(groupIds);

      final remoteIdsByGroup = <String, List<String>>{};
      for (final r in rows) {
        final gid = r['group_id'] as String;
        remoteIdsByGroup
            .putIfAbsent(gid, () => [])
            .add(r['expense_id'] as String);
        await _local.upsertExpenseSynced(r);
      }
      for (final gid in groupIds) {
        await _local.pruneStaleExpenses(gid, remoteIdsByGroup[gid] ?? []);
      }
    } catch (e) {
      debugPrint('[ExpenseRepository] expenses pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  /// Resolves which local expense_ids belong to [groupIds] — used by
  /// SyncService to scope pullExpenseChildren after pullExpenses has
  /// written those groups' expenses locally.
  Future<List<String>> getExpenseIdsForGroups(List<String> groupIds) async {
    if (groupIds.isEmpty) return [];
    final expenses = <Map<String, dynamic>>[];
    for (final gid in groupIds) {
      expenses.addAll(await _local.getExpensesByGroup(gid));
    }
    return expenses.map((e) => e['expense_id'] as String).toList();
  }

  Future<void> pullExpenseChildren(List<String> expenseIds,
      {bool throwOnError = false}) async {
    if (expenseIds.isEmpty) return;

    await _pullChildTable('split', 'split_id', 'expense_id', expenseIds,
        cols: 'split_id, expense_id, debtor_id, creditor_id, '
            'amount_owed, converted_amt_owed',
        throwOnError: throwOnError);
    await _pullItemsWithAssignments(expenseIds, throwOnError: throwOnError);
    await _pullChildTable('tax', 'tax_id', 'expense_id', expenseIds,
        cols: 'tax_id, expense_id, tax_name, tax_rate, '
            'tax_amount, converted_tax_amt',
        throwOnError: throwOnError);
    await _pullChildTable('receipt', 'receipt_id', 'expense_id', expenseIds,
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
      final rows = await _remote.fetchChildTable(table,
          cols: cols, fkCol: fkCol, fkValues: fkValues);

      final remoteIdsByParent = <String, List<String>>{};
      for (final r in rows) {
        final fkVal = r[fkCol] as String;
        remoteIdsByParent.putIfAbsent(fkVal, () => []).add(r[pkCol] as String);
        await _local.upsertChildSynced(table, r);
      }
      for (final fkVal in fkValues) {
        await _local.pruneStaleChildren(
            table, fkVal, remoteIdsByParent[fkVal] ?? []);
      }
    } catch (e) {
      debugPrint('[ExpenseRepository] $table pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  Future<void> _pullItemsWithAssignments(List<String> expenseIds,
      {bool throwOnError = false}) async {
    if (expenseIds.isEmpty) return;
    try {
      final rows = await _remote.fetchChildTable('item',
          cols:
              'item_id, expense_id, item_name, quantity, unit_price, converted_price',
          fkCol: 'expense_id',
          fkValues: expenseIds);

      final remoteIdsByExpense = <String, List<String>>{};
      final allItemIds = <String>[];
      for (final r in rows) {
        final eid = r['expense_id'] as String;
        final iid = r['item_id'] as String;
        remoteIdsByExpense.putIfAbsent(eid, () => []).add(iid);
        allItemIds.add(iid);
        await _local.upsertChildSynced('item', r);
      }
      for (final eid in expenseIds) {
        await _local.pruneStaleChildren(
            'item', eid, remoteIdsByExpense[eid] ?? []);
      }
      if (allItemIds.isNotEmpty) {
        await _pullAssignments(allItemIds, throwOnError: throwOnError);
      }
    } catch (e) {
      debugPrint('[ExpenseRepository] items pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  Future<void> _pullAssignments(List<String> itemIds,
      {bool throwOnError = false}) async {
    if (itemIds.isEmpty) return;
    try {
      final rows = await _remote.fetchAssignmentsByItemIds(itemIds);

      final remoteByItem = <String, List<String>>{};
      for (final r in rows) {
        final iid = r['item_id'] as String;
        remoteByItem.putIfAbsent(iid, () => []).add(r['member_id'] as String);
        await _local.upsertAssignmentSynced(r);
      }
      for (final itemId in itemIds) {
        await _pruneStaleAssignments(itemId, remoteByItem[itemId] ?? []);
      }
    } catch (e) {
      debugPrint('[ExpenseRepository] assignments pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  Future<void> _pruneStaleAssignments(
      String itemId, List<String> remoteMemberIds) async {
    final local = await _local.getAssignmentsByItems([itemId]);
    for (final row in local) {
      final memberId = row['member_id'] as String;
      final isSynced =
          (row['sync_status'] as int?) == LocalDatabase.statusSynced;
      if (isSynced && !remoteMemberIds.contains(memberId)) {
        await _local.hardDeleteAssignment(itemId, memberId);
      }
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
