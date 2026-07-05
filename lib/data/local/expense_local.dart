import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ExpenseLocalDataSource
//
// Plain SQLite CRUD for expense, item, tax, split, receipt, and
// item_assignment. No business logic, no internet checking, no
// synchronization logic — ExpenseRepository decides what to write and why;
// this class just writes and reads exactly what it's told.
//
// Every method below delegates to LocalDatabase's existing generic
// primitives/reads rather than reimplementing them — those already exist
// from the sync_status migration and are reused here, not duplicated.
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseLocalDataSource {
  ExpenseLocalDataSource._();
  static final ExpenseLocalDataSource instance = ExpenseLocalDataSource._();

  final LocalDatabase _db = LocalDatabase.instance;

  // ── Reads ──────────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getExpensesByGroup(String groupId) {
    return _db.getExpensesByGroup(groupId);
  }

  Future<Map<String, dynamic>?> getExpense(String expenseId) {
    return _db.getExpense(expenseId);
  }

  /// Cross-group — see LocalDatabase.getExpensesByTaxMember.
  Future<List<Map<String, dynamic>>> getExpensesByTaxMember(
    List<String> memberIds, {
    DateTime? start,
    DateTime? end,
  }) {
    return _db.getExpensesByTaxMember(memberIds, start: start, end: end);
  }

  Future<List<Map<String, dynamic>>> getReceiptsByExpenseIds(
      List<String> expenseIds) {
    return _db.getReceiptsByExpenseIds(expenseIds);
  }

  Future<List<Map<String, dynamic>>> getItemsByExpense(String expenseId) {
    return _db.getItemsByExpense(expenseId);
  }

  Future<List<Map<String, dynamic>>> getTaxesByExpense(String expenseId) {
    return _db.getTaxesByExpense(expenseId);
  }

  Future<List<Map<String, dynamic>>> getSplitsByExpense(String expenseId) {
    return _db.getSplitsByExpense(expenseId);
  }

  Future<List<Map<String, dynamic>>> getSplitsByExpenseIds(
      List<String> expenseIds) {
    return _db.getSplitsByExpenseIds(expenseIds);
  }

  Future<List<Map<String, dynamic>>> getReceiptByExpense(String expenseId) {
    return _db.getReceiptByExpense(expenseId);
  }

  Future<List<Map<String, dynamic>>> getAssignmentsByItems(
      List<String> itemIds) {
    return _db.getAssignmentsByItems(itemIds);
  }

  // ── Writes: create ──────────────────────────────────────────────────────────
  // Every row already carries sync_status = pending via insertLocal.

  Future<void> insertExpenseLocal(Map<String, dynamic> row) {
    return _db.insertLocal('expense', row);
  }

  Future<void> insertItemLocal(Map<String, dynamic> row) {
    return _db.insertLocal('item', row);
  }

  Future<void> insertTaxLocal(Map<String, dynamic> row) {
    return _db.insertLocal('tax', row);
  }

  Future<void> insertSplitLocal(Map<String, dynamic> row) {
    return _db.insertLocal('split', row);
  }

  Future<void> insertReceiptLocal(Map<String, dynamic> row) {
    return _db.insertLocal('receipt', row);
  }

  Future<void> updateReceiptOnlinePath({
    required String receiptId,
    required String onlinePath,
  }) {
    return _db.updateReceiptOnlinePath(
        receiptId: receiptId, onlinePath: onlinePath);
  }

  Future<void> insertAssignmentLocal(Map<String, dynamic> row) {
    return _db.insertAssignmentLocal(row);
  }

  // ── Writes: update (parent expense row only) ────────────────────────────────

  /// Updates the expense row's fields in place, writing whatever
  /// [syncStatus]/[syncError] the repository decided on.
  Future<void> updateExpenseFields({
    required String expenseId,
    required Map<String, dynamic> fields,
    required int syncStatus,
    String? syncError,
  }) async {
    final db = await _db.database;
    await db.update(
      'expense',
      {...fields, 'sync_status': syncStatus, 'sync_error': syncError},
      where: 'expense_id = ?',
      whereArgs: [expenseId],
    );
  }

  // ── Post-push status ─────────────────────────────────────────────────────

  Future<void> markSynced(String table, String id) {
    return _db.markSynced(table, id);
  }

  Future<void> setSyncError(String table, String id, String message) {
    return _db.setSyncError(table, id, message);
  }

  Future<void> markAssignmentSynced(String itemId, String memberId) {
    return _db.markAssignmentSynced(itemId, memberId);
  }

  Future<void> hardDeleteAssignment(String itemId, String memberId) {
    return _db.hardDeleteAssignment(itemId, memberId);
  }

  Future<void> setAssignmentSyncError(
      String itemId, String memberId, String message) {
    return _db.setAssignmentSyncError(itemId, memberId, message);
  }

  // ── Delete lifecycle ────────────────────────────────────────────────────────

  /// Tombstones (or immediately removes, if never synced) just the expense
  /// row itself — see ExpenseRepository.deleteExpense for why children
  /// don't go through this same path.
  Future<void> deleteOrMarkExpensePending(String expenseId) {
    return _db.deleteOrMarkPending('expense', expenseId);
  }

  /// For the edit-time wipe-and-reinsert flow: an individual child row is
  /// removed but the parent expense stays alive, so — unlike whole-expense
  /// delete — there's no parent cascade to lean on. Each child genuinely
  /// needs its own tombstone-or-hard-delete decision.
  Future<void> deleteOrMarkPendingChild(String table, String id) {
    return _db.deleteOrMarkPending(table, id);
  }

  Future<void> deleteOrMarkPendingAssignment(String itemId, String memberId) {
    return _db.deleteOrMarkPendingAssignment(itemId, memberId);
  }

  Future<void> hardDeleteExpense(String expenseId) {
    return _db.hardDelete('expense', expenseId);
  }

  /// Unconditionally hard-deletes every child row for [expenseId] — item,
  /// tax, split, receipt, and the item_assignment rows for each of those
  /// items. No tombstoning: only the parent expense's delete is ever pushed
  /// to Supabase (its real FK cascade removes these remotely), so there's
  /// nothing to independently push for the children — just remove them
  /// from local SQLite immediately so they can't show up anywhere.
  Future<void> hardDeleteExpenseChildren(String expenseId) async {
    final items = await _db.getItemsByExpense(expenseId);
    for (final item in items) {
      final itemId = item['item_id'] as String;
      final assignments = await _db.getAssignmentsByItems([itemId]);
      for (final a in assignments) {
        await _db.hardDeleteAssignment(itemId, a['member_id'] as String);
      }
      await _db.hardDelete('item', itemId);
    }

    final taxes = await _db.getTaxesByExpense(expenseId);
    for (final t in taxes) {
      await _db.hardDelete('tax', t['tax_id'] as String);
    }

    final splits = await _db.getSplitsByExpense(expenseId);
    for (final s in splits) {
      await _db.hardDelete('split', s['split_id'] as String);
    }

    final receipts = await _db.getReceiptByExpense(expenseId);
    for (final r in receipts) {
      await _db.hardDelete('receipt', r['receipt_id'] as String);
    }
  }

  // ── Push-side reads (for ExpenseRepository.pushPending*) ───────────────────

  Future<List<Map<String, dynamic>>> getPendingExpenses() {
    return _db.getUnsynced('expense');
  }

  Future<List<Map<String, dynamic>>> getPendingChildren(
      String table, String expenseId) {
    return _db.getUnsyncedByExpense(table, expenseId);
  }

  Future<List<Map<String, dynamic>>> getPendingExpenseDeletes() {
    return _db.getPendingDeletes('expense');
  }

  // ── Pull-side reconciliation ─────────────────────────────────────────────

  Future<void> upsertExpenseSynced(Map<String, dynamic> row) {
    return _db.upsertSynced('expense', row);
  }

  Future<void> upsertChildSynced(String table, Map<String, dynamic> row) {
    return _db.upsertSynced(table, row);
  }

  Future<void> upsertAssignmentSynced(Map<String, dynamic> row) {
    return _db.upsertAssignmentSynced(row);
  }

  Future<void> pruneStaleExpenses(String groupId, List<String> remoteIds) {
    return _db.pruneStaleRows('expense', 'group_id', groupId, remoteIds);
  }

  Future<void> pruneStaleChildren(
      String table, String expenseId, List<String> remoteIds) {
    return _db.pruneStaleRows(table, 'expense_id', expenseId, remoteIds);
  }
}
