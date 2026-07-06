import 'package:sqflite/sqflite.dart';
import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ExpenseLocal
//
// Plain SQLite CRUD for expense, item, tax, split, receipt, and
// item_assignment. No business logic, no internet checking, no
// synchronization logic — ExpenseRepository decides what to write and why;
// this class just writes and reads exactly what it's told.
//
// Named queries are written directly against LocalDatabase's shared
// `database` connection, the same way ExpenseRemote writes directly against
// `_client`. LocalDatabase itself only holds the connection/schema and the
// generic sync-state primitives (insertLocal, upsertSynced, markSynced,
// setSyncError, getUnsynced, getUnsyncedByExpense, deleteOrMarkPending,
// hardDelete, getPendingDeletes, pruneStaleRows, ...) that every domain
// reuses as-is below, parameterized by table name.
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseLocal {
  ExpenseLocal._();
  static final ExpenseLocal instance = ExpenseLocal._();

  final LocalDatabase _db = LocalDatabase.instance;

  // ── Reads ──────────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getExpensesByGroup(String groupId) async {
    final db = await _db.database;
    return db.query('expense',
        where: 'group_id = ? AND sync_status != 2',
        whereArgs: [groupId],
        orderBy: 'date DESC');
  }

  /// Single-expense read, for the expense detail page.
  Future<Map<String, dynamic>?> getExpense(String expenseId) async {
    final db = await _db.database;
    final rows = await db.query(
      'expense',
      where: 'expense_id = ? AND sync_status != 2',
      whereArgs: [expenseId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Every tax-tagged expense whose income_tax_member_id is in [memberIds] —
  /// cross-group by design, since a user's tax relief covers every group
  /// they're in, not just one. [start]/[end] are optional (omit both for
  /// all-time, used by TaxRepository.fetchAvailableYears).
  Future<List<Map<String, dynamic>>> getExpensesByTaxMember(
    List<String> memberIds, {
    DateTime? start,
    DateTime? end,
  }) async {
    if (memberIds.isEmpty) return [];
    final db = await _db.database;
    final placeholders = List.filled(memberIds.length, '?').join(',');
    final where = StringBuffer(
        'income_tax_member_id IN ($placeholders) AND income_tax_category IS NOT NULL AND sync_status != 2');
    final args = <Object?>[...memberIds];
    if (start != null) {
      where.write(' AND date >= ?');
      args.add(start.toIso8601String());
    }
    if (end != null) {
      where.write(' AND date < ?');
      args.add(end.toIso8601String());
    }
    return db.query('expense',
        where: where.toString(), whereArgs: args, orderBy: 'date ASC');
  }

  Future<List<Map<String, dynamic>>> getReceiptsByExpenseIds(
      List<String> expenseIds) async {
    if (expenseIds.isEmpty) return [];
    final db = await _db.database;
    final placeholders = List.filled(expenseIds.length, '?').join(',');
    return db.query('receipt',
        where: 'expense_id IN ($placeholders) AND sync_status != 2',
        whereArgs: expenseIds);
  }

  Future<List<Map<String, dynamic>>> getItemsByExpense(String expenseId) async {
    final db = await _db.database;
    return db.query('item',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getTaxesByExpense(String expenseId) async {
    final db = await _db.database;
    return db.query('tax',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getSplitsByExpense(
      String expenseId) async {
    final db = await _db.database;
    return db.query('split',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  /// Batched variant of getSplitsByExpense — splits across every expense in
  /// [expenseIds] in one query, for group-level balance calculations that
  /// need all of a group's splits at once rather than per-expense.
  Future<List<Map<String, dynamic>>> getSplitsByExpenseIds(
      List<String> expenseIds) async {
    if (expenseIds.isEmpty) return [];
    final db = await _db.database;
    final placeholders = List.filled(expenseIds.length, '?').join(',');
    return db.query('split',
        where: 'expense_id IN ($placeholders) AND sync_status != 2',
        whereArgs: expenseIds);
  }

  Future<List<Map<String, dynamic>>> getReceiptByExpense(
      String expenseId) async {
    final db = await _db.database;
    return db.query('receipt',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getAssignmentsByItems(
      List<String> itemIds) async {
    if (itemIds.isEmpty) return [];
    final db = await _db.database;
    final placeholders = List.filled(itemIds.length, '?').join(',');
    return db.query('item_assignment',
        where: 'item_id IN ($placeholders) AND sync_status != 2',
        whereArgs: itemIds);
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
  }) async {
    final db = await _db.database;
    await db.update(
      'receipt',
      {'online_path': onlinePath, 'sync_status': LocalDatabase.statusSynced},
      where: 'receipt_id = ?',
      whereArgs: [receiptId],
    );
  }

  Future<void> insertAssignmentLocal(Map<String, dynamic> row) async {
    final db = await _db.database;
    await db.insert(
      'item_assignment',
      {...row, 'sync_status': LocalDatabase.statusPending, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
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

  /// Updates an existing item row in place. Used when an edit's item list
  /// still contains this item_id — see ExpenseRepository's reconciliation
  /// doc comment for why this has to be an UPDATE, not a delete-then-
  /// reinsert, when the id is being reused.
  Future<void> updateItemFields({
    required String itemId,
    required Map<String, dynamic> fields,
  }) async {
    final db = await _db.database;
    await db.update(
      'item',
      {
        ...fields,
        'sync_status': LocalDatabase.statusPending,
        'sync_error': null
      },
      where: 'item_id = ?',
      whereArgs: [itemId],
    );
  }

  /// Same reasoning as updateItemFields: updates an existing tax row in
  /// place so its id (and sync history) survives an edit, rather than
  /// tombstoning it and inserting a fresh row for content that may not
  /// have even changed. See ExpenseRepository._reconcileTaxes.
  Future<void> updateTaxFields({
    required String taxId,
    required Map<String, dynamic> fields,
  }) async {
    final db = await _db.database;
    await db.update(
      'tax',
      {
        ...fields,
        'sync_status': LocalDatabase.statusPending,
        'sync_error': null
      },
      where: 'tax_id = ?',
      whereArgs: [taxId],
    );
  }

  /// Same reasoning as updateItemFields, keyed by split_id — the caller
  /// (ExpenseRepository._reconcileSplits) resolves *which* existing row to
  /// update by debtor_id (a split's stable identity within one expense,
  /// since there's exactly one per included member) and passes that row's
  /// original split_id here; the newly-generated split_id the form always
  /// mints is discarded rather than adopted.
  Future<void> updateSplitFields({
    required String splitId,
    required Map<String, dynamic> fields,
  }) async {
    final db = await _db.database;
    await db.update(
      'split',
      {
        ...fields,
        'sync_status': LocalDatabase.statusPending,
        'sync_error': null
      },
      where: 'split_id = ?',
      whereArgs: [splitId],
    );
  }

  /// Same reasoning as updateItemFields, for the composite (item_id,
  /// member_id) key.
  Future<void> updateAssignmentFields({
    required String itemId,
    required String memberId,
    required Map<String, dynamic> fields,
  }) async {
    final db = await _db.database;
    await db.update(
      'item_assignment',
      {
        ...fields,
        'sync_status': LocalDatabase.statusPending,
        'sync_error': null
      },
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
    );
  }

  // ── Post-push status ─────────────────────────────────────────────────────

  Future<void> markSynced(String table, String id) {
    return _db.markSynced(table, id);
  }

  Future<void> setSyncError(String table, String id, String message) {
    return _db.setSyncError(table, id, message);
  }

  Future<void> markAssignmentSynced(String itemId, String memberId) async {
    final db = await _db.database;
    await db.update(
      'item_assignment',
      {'sync_status': LocalDatabase.statusSynced, 'sync_error': null},
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
    );
  }

  Future<void> hardDeleteAssignment(String itemId, String memberId) async {
    final db = await _db.database;
    await db.delete(
      'item_assignment',
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
    );
  }

  Future<void> setAssignmentSyncError(
      String itemId, String memberId, String message) async {
    final db = await _db.database;
    await db.update(
      'item_assignment',
      {'sync_error': message},
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
    );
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

  Future<void> deleteOrMarkPendingAssignment(
      String itemId, String memberId) async {
    final db = await _db.database;
    final rows = await db.query(
      'item_assignment',
      columns: ['sync_status'],
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
      limit: 1,
    );
    if (rows.isEmpty) return;

    final status =
        (rows.first['sync_status'] as int?) ?? LocalDatabase.statusPending;
    if (status == LocalDatabase.statusPending) {
      await db.delete(
        'item_assignment',
        where: 'item_id = ? AND member_id = ?',
        whereArgs: [itemId, memberId],
      );
    } else {
      await db.update(
        'item_assignment',
        {'sync_status': LocalDatabase.statusDeletePending},
        where: 'item_id = ? AND member_id = ?',
        whereArgs: [itemId, memberId],
      );
    }
  }

  Future<void> hardDeleteExpense(String expenseId) {
    return _db.hardDelete('expense', expenseId);
  }

  /// Generic single-row hard delete for item/tax/split/receipt — clears a
  /// delete_pending tombstone once its delete has actually been pushed.
  /// LocalDatabase.hardDelete already resolves the right pk column per
  /// table, so this is a thin pass-through (same shape as
  /// hardDeleteExpense above); item_assignment still needs its own
  /// hardDeleteAssignment because of its composite key.
  Future<void> hardDeleteChild(String table, String id) {
    return _db.hardDelete(table, id);
  }

  /// Unconditionally hard-deletes every child row for [expenseId] — item,
  /// tax, split, receipt, and the item_assignment rows for each of those
  /// items. No tombstoning: only the parent expense's delete is ever pushed
  /// to Supabase (its real FK cascade removes these remotely), so there's
  /// nothing to independently push for the children — just remove them
  /// from local SQLite immediately so they can't show up anywhere.
  Future<void> hardDeleteExpenseChildren(String expenseId) async {
    final items = await getItemsByExpense(expenseId);
    for (final item in items) {
      final itemId = item['item_id'] as String;
      final assignments = await getAssignmentsByItems([itemId]);
      for (final a in assignments) {
        await hardDeleteAssignment(itemId, a['member_id'] as String);
      }
      await _db.hardDelete('item', itemId);
    }

    final taxes = await getTaxesByExpense(expenseId);
    for (final t in taxes) {
      await _db.hardDelete('tax', t['tax_id'] as String);
    }

    final splits = await getSplitsByExpense(expenseId);
    for (final s in splits) {
      await _db.hardDelete('split', s['split_id'] as String);
    }

    final receipts = await getReceiptByExpense(expenseId);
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

  Future<void> upsertAssignmentSynced(Map<String, dynamic> row) async {
    final db = await _db.database;

    final itemId = row['item_id'];
    final memberId = row['member_id'];
    if (itemId != null && memberId != null) {
      final existing = await db.query(
        'item_assignment',
        columns: ['sync_status'],
        where: 'item_id = ? AND member_id = ?',
        whereArgs: [itemId, memberId],
        limit: 1,
      );
      if (existing.isNotEmpty &&
          (existing.first['sync_status'] as int? ??
                  LocalDatabase.statusPending) ==
              LocalDatabase.statusDeletePending) {
        return;
      }
    }

    await db.insert(
      'item_assignment',
      {...row, 'sync_status': LocalDatabase.statusSynced, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Rows still waiting for their delete to be pushed — used by
  /// ExpenseRepository's delete-push cascade (called from SyncService).
  Future<List<Map<String, dynamic>>> getPendingDeleteAssignments() async {
    final db = await _db.database;
    return db.query('item_assignment',
        where: 'sync_status = ?',
        whereArgs: [LocalDatabase.statusDeletePending]);
  }

  Future<void> pruneStaleExpenses(String groupId, List<String> remoteIds) {
    return _db.pruneStaleRows('expense', 'group_id', groupId, remoteIds);
  }

  Future<void> pruneStaleChildren(
      String table, String expenseId, List<String> remoteIds) {
    return _db.pruneStaleRows(table, 'expense_id', expenseId, remoteIds);
  }
}
