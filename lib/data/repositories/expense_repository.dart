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
// unconditionally instead (see ExpenseLocal.hardDeleteExpenseChildren).
// They're never independently tracked as pending deletes; only the parent
// expense's delete is ever pushed.
//
// This is different from the *edit-time* case (replacing an expense's
// children while the expense itself stays alive) — there, the parent isn't
// going away, so each old child gets reconciled individually against the
// fresh set the form just built: unchanged rows are left completely alone
// (still sync_status = synced, never touched), changed rows are updated in
// place (preserving their id), removed rows get the normal
// tombstone-or-hard-delete treatment, and new rows are inserted. See
// _reconcileItems / _reconcileTaxes / _reconcileSplits / _reconcileReceipt.
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseRepository {
  ExpenseRepository._();
  static final ExpenseRepository instance = ExpenseRepository._();

  final ExpenseLocal _local = ExpenseLocal.instance;
  final ExpenseRemote _remote = ExpenseRemote.instance;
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
  // UPDATE — offline-first, reconcile children against what's already stored
  // ══════════════════════════════════════════════════════════════════════════

  /// [expenseFields] should NOT include expense_id or any sync_* columns.
  /// Reconciles every child table (item/tax/split/receipt/item_assignment)
  /// against the freshly-provided sets: unchanged rows are left completely
  /// alone, changed rows are updated in place, removed rows get the normal
  /// tombstone-or-hard-delete treatment, and genuinely new rows are
  /// inserted. See each _reconcile* method's doc comment for why its table
  /// needs its own matching strategy.
  Future<void> updateExpense({
    required String expenseId,
    required Map<String, dynamic> expenseFields,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> taxes,
    required List<Map<String, dynamic>> splits,
    required List<Map<String, dynamic>> assignments,
    String? newReceiptLocalPath,
    bool receiptRemoved = false,
  }) async {
    // 1. Update the parent expense row locally.
    await _local.updateExpenseFields(
      expenseId: expenseId,
      fields: expenseFields,
      syncStatus: LocalDatabase.statusPending,
    );

    // 2. Reconcile every child table against what's already stored.
    await _reconcileItems(expenseId, items, assignments);
    await _reconcileTaxes(expenseId, taxes);
    await _reconcileSplits(expenseId, splits);
    await _reconcileReceipt(expenseId, newReceiptLocalPath, receiptRemoved);

    // 3. Best-effort immediate push of the parent + whatever children
    //    actually changed. Rows this reconciliation left untouched are
    //    already sync_status = synced and getPendingChildren won't even
    //    see them; any tombstoned rows' deletes are picked up by the next
    //    scheduled sync's delete-push phase, same as any other tombstone.
    final row = await _local.getExpense(expenseId);
    if (row != null) {
      await _pushExpense(expenseId, row);
    }
  }

  /// Items keep the same item_id across an edit (expense_sheet.dart
  /// restores it from the seed rather than generating a fresh one — the
  /// form needs that identity to match item_assignment rows back up to
  /// their item). That's the right thing for the form to do, but it means
  /// items/assignments can't go through a blind "tombstone everything,
  /// then insert the fresh set" flow: tombstoning an item sets
  /// sync_status = 2, and insertItemLocal is an INSERT OR IGNORE — so
  /// re-inserting a row with that same, still-present item_id silently
  /// no-ops. The item is left stuck at delete_pending forever, even though
  /// nothing was actually meant to be deleted. This reconciles by id
  /// instead: rows whose id persists get updated in place; only rows
  /// genuinely absent from the new set get tombstoned; only rows genuinely
  /// new get inserted.
  Future<void> _reconcileItems(
    String expenseId,
    List<Map<String, dynamic>> newItems,
    List<Map<String, dynamic>> newAssignments,
  ) async {
    final existingItems = await _local.getItemsByExpense(expenseId);
    final existingItemIds =
        existingItems.map((r) => r['item_id'] as String).toSet();
    final existingItemsById = {
      for (final r in existingItems) r['item_id'] as String: r,
    };
    final newItemIds = newItems.map((r) => r['item_id'] as String).toSet();

    // Items genuinely removed (existed before, not in the new set) — and
    // their assignments — get the normal tombstone-or-hard-delete
    // treatment, then a best-effort immediate push of that delete.
    for (final itemId in existingItemIds.difference(newItemIds)) {
      final staleAssignments = await _local.getAssignmentsByItems([itemId]);
      for (final a in staleAssignments) {
        final memberId = a['member_id'] as String;
        final priorStatus = a['sync_status'] as int?;
        await _local.deleteOrMarkPendingAssignment(itemId, memberId);
        await _deleteAssignmentWithPush(itemId, memberId, priorStatus);
      }
      final priorItemStatus = existingItemsById[itemId]?['sync_status'] as int?;
      await _local.deleteOrMarkPendingChild('item', itemId);
      await _deleteChildWithPush('item', 'item_id', itemId, priorItemStatus);
    }

    // Items that persist: update in place. Items genuinely new: insert.
    for (final row in newItems) {
      final itemId = row['item_id'] as String;
      if (existingItemIds.contains(itemId)) {
        await _local.updateItemFields(itemId: itemId, fields: row);
      } else {
        await _local.insertItemLocal(row);
      }
    }

    // Same reasoning for assignments, keyed by (item_id, member_id).
    final existingAssignments = existingItemIds.isEmpty
        ? <Map<String, dynamic>>[]
        : await _local.getAssignmentsByItems(existingItemIds.toList());
    final existingAssignmentKeys = existingAssignments
        .map((a) => '${a['item_id']}|${a['member_id']}')
        .toSet();
    final newAssignmentKeys =
        newAssignments.map((a) => '${a['item_id']}|${a['member_id']}').toSet();

    for (final a in existingAssignments) {
      final key = '${a['item_id']}|${a['member_id']}';
      if (!newAssignmentKeys.contains(key)) {
        final itemId = a['item_id'] as String;
        final memberId = a['member_id'] as String;
        final priorStatus = a['sync_status'] as int?;
        await _local.deleteOrMarkPendingAssignment(itemId, memberId);
        await _deleteAssignmentWithPush(itemId, memberId, priorStatus);
      }
    }

    for (final row in newAssignments) {
      final itemId = row['item_id'] as String;
      final memberId = row['member_id'] as String;
      final key = '$itemId|$memberId';
      if (existingAssignmentKeys.contains(key)) {
        await _local.updateAssignmentFields(
            itemId: itemId, memberId: memberId, fields: row);
      } else {
        await _local.insertAssignmentLocal(row);
      }
    }
  }

  /// Best-effort immediate push for a single child-row delete — the same
  /// pattern [deleteExpense] already uses for the parent row, just
  /// factored out so every _reconcile* method's "this row is gone" branch
  /// can share it.
  ///
  /// [_local]'s deleteOrMarkPendingChild has already made the *local*
  /// tombstone-or-hard-delete call by the time this runs — it hard-deletes
  /// outright if the row was still sync_status = pending (Supabase never
  /// knew it existed, nothing to push) or tombstones it to delete_pending
  /// if it was already synced. [previousSyncStatus] is that row's status
  /// *before* that call, captured by the caller — if it wasn't
  /// [LocalDatabase.statusSynced], the local step already fully handled it
  /// and there's nothing left to push here.
  ///
  /// When there is something to push: success clears the tombstone
  /// immediately instead of waiting for the next scheduled sync; failure
  /// (typically offline, or a transient Supabase error) leaves it
  /// delete_pending with a recorded sync_error, same as if this method
  /// didn't exist — SyncService's normal delete-push phase still retries it.
  Future<void> _deleteChildWithPush(
    String table,
    String pkCol,
    String id,
    int? previousSyncStatus,
  ) async {
    if (previousSyncStatus != LocalDatabase.statusSynced) return;
    try {
      await _remote.deleteChildRow(table, pkCol, id);
      await _local.hardDeleteChild(table, id);
    } catch (e) {
      await _local.setSyncError(table, id, _shortError(e));
      debugPrint('[ExpenseRepository] $table delete push failed ($id): $e');
    }
  }

  /// Same as [_deleteChildWithPush], for item_assignment's composite
  /// (item_id, member_id) key.
  Future<void> _deleteAssignmentWithPush(
    String itemId,
    String memberId,
    int? previousSyncStatus,
  ) async {
    if (previousSyncStatus != LocalDatabase.statusSynced) return;
    try {
      await _remote.deleteAssignment(itemId, memberId);
      await _local.hardDeleteAssignment(itemId, memberId);
    } catch (e) {
      await _local.setAssignmentSyncError(itemId, memberId, _shortError(e));
      debugPrint(
          '[ExpenseRepository] assignment delete push failed ($itemId,$memberId): $e');
    }
  }

  /// Reconciles by tax_id, same shape as _reconcileItems — expense_sheet.dart
  /// now carries the row's own stable id through (ExpenseTaxRow.id: the
  /// original tax_id from the edit seed, or a fresh v4 only for a genuinely
  /// new row) instead of minting a new id on every save.
  ///
  /// Unlike items, a persisting row is only actually written if its content
  /// changed (_taxRowChanged) — left completely alone otherwise, so it
  /// stays sync_status = synced instead of being needlessly re-marked
  /// pending and re-pushed for a no-op edit.
  Future<void> _reconcileTaxes(
    String expenseId,
    List<Map<String, dynamic>> newTaxes,
  ) async {
    final existing = await _local.getTaxesByExpense(expenseId);
    final existingById = {
      for (final t in existing) t['tax_id'] as String: t,
    };
    final newIds = newTaxes.map((t) => t['tax_id'] as String).toSet();

    for (final taxId in existingById.keys.toSet().difference(newIds)) {
      final priorStatus = existingById[taxId]?['sync_status'] as int?;
      await _local.deleteOrMarkPendingChild('tax', taxId);
      await _deleteChildWithPush('tax', 'tax_id', taxId, priorStatus);
    }

    for (final row in newTaxes) {
      final taxId = row['tax_id'] as String;
      final old = existingById[taxId];
      if (old == null) {
        await _local.insertTaxLocal(row);
      } else if (!_taxRowChanged(old, row)) {
        continue; // identical content — leave the existing row untouched
      } else {
        await _local.updateTaxFields(taxId: taxId, fields: row);
      }
    }
  }

  bool _taxRowChanged(Map<String, dynamic> old, Map<String, dynamic> fresh) {
    return old['tax_name'] != fresh['tax_name'] ||
        !_numEquals(old['tax_rate'], fresh['tax_rate']) ||
        !_numEquals(old['tax_amount'], fresh['tax_amount']) ||
        !_numEquals(old['converted_tax_amt'], fresh['converted_tax_amt']);
  }

  /// Reconciles by debtor_id rather than split_id — a split has no
  /// user-facing identity of its own (the form has never carried an
  /// existing split_id through; see ExpenseSplitMember), but exactly one
  /// split row exists per included debtor per expense, so debtor_id is
  /// already a stable natural key. expense_sheet.dart still mints a fresh
  /// split_id on every save; that id is only actually used when this
  /// reconciliation decides the row is genuinely new. For a row that
  /// already exists for that debtor, the *old* split_id is kept — the
  /// freshly-minted one is discarded — and only written at all if the
  /// content actually changed.
  Future<void> _reconcileSplits(
    String expenseId,
    List<Map<String, dynamic>> newSplits,
  ) async {
    final existing = await _local.getSplitsByExpense(expenseId);
    final existingByDebtor = {
      for (final s in existing) s['debtor_id'] as String: s,
    };
    final newByDebtor = {
      for (final s in newSplits) s['debtor_id'] as String: s,
    };

    for (final debtorId
        in existingByDebtor.keys.toSet().difference(newByDebtor.keys.toSet())) {
      final old = existingByDebtor[debtorId]!;
      final splitId = old['split_id'] as String;
      final priorStatus = old['sync_status'] as int?;
      await _local.deleteOrMarkPendingChild('split', splitId);
      await _deleteChildWithPush('split', 'split_id', splitId, priorStatus);
    }

    for (final entry in newByDebtor.entries) {
      final old = existingByDebtor[entry.key];
      if (old == null) {
        await _local.insertSplitLocal(entry.value);
      } else if (!_splitRowChanged(old, entry.value)) {
        continue; // identical content — leave the existing row untouched
      } else {
        // Preserve the existing split_id; discard the fresh one the form
        // minted for this save — split_id is the primary key, it must not
        // change out from under an UPDATE ... WHERE split_id = <old id>.
        final fields = Map<String, dynamic>.from(entry.value)
          ..remove('split_id');
        await _local.updateSplitFields(
            splitId: old['split_id'] as String, fields: fields);
      }
    }
  }

  bool _splitRowChanged(Map<String, dynamic> old, Map<String, dynamic> fresh) {
    return old['creditor_id'] != fresh['creditor_id'] ||
        !_numEquals(old['amount_owed'], fresh['amount_owed']) ||
        !_numEquals(old['converted_amt_owed'], fresh['converted_amt_owed']);
  }

  /// Small tolerance rather than exact equality — values round-trip through
  /// SQLite/Dart doubles, so comparing for bit-exact equality would treat
  /// harmless floating-point noise as a real content change and defeat the
  /// whole point of reconciling.
  bool _numEquals(dynamic a, dynamic b) {
    if (a is num && b is num) return (a - b).abs() < 0.005;
    return a == b;
  }

  /// At most one receipt row exists per expense. [newReceiptLocalPath] is
  /// ambiguous on its own — null could mean "nothing changed" or "the user
  /// removed it" — so the caller (expense_sheet.dart) passes
  /// [receiptRemoved] explicitly rather than leaving that to be inferred.
  ///
  ///  - Removed: tombstone the existing row (if any); insert nothing.
  ///  - A path that matches what's already stored: untouched, not even a
  ///    fetch-and-rewrite — this is what previously caused every edit to
  ///    wipe the receipt and force a full re-upload even when the user
  ///    never touched it.
  ///  - A genuinely new/different path: retire the old row (if any) and
  ///    insert a fresh one to be uploaded on push.
  ///  - No path and not removed: nothing to do.
  Future<void> _reconcileReceipt(
    String expenseId,
    String? newReceiptLocalPath,
    bool receiptRemoved,
  ) async {
    final existing = await _local.getReceiptByExpense(expenseId);
    final old = existing.isEmpty ? null : existing.first;

    if (receiptRemoved) {
      if (old != null) {
        final receiptId = old['receipt_id'] as String;
        final priorStatus = old['sync_status'] as int?;
        await _local.deleteOrMarkPendingChild('receipt', receiptId);
        await _deleteChildWithPush(
            'receipt', 'receipt_id', receiptId, priorStatus);
      }
      return;
    }

    if (newReceiptLocalPath == null) return;

    if (old != null && old['local_path'] == newReceiptLocalPath) {
      return; // same file as before — leave the existing row untouched
    }

    if (old != null) {
      final receiptId = old['receipt_id'] as String;
      final priorStatus = old['sync_status'] as int?;
      await _local.deleteOrMarkPendingChild('receipt', receiptId);
      await _deleteChildWithPush(
          'receipt', 'receipt_id', receiptId, priorStatus);
    }
    await _local.insertReceiptLocal({
      'receipt_id': _uuid.v4(),
      'expense_id': expenseId,
      'local_path': newReceiptLocalPath,
      'online_path': null,
    });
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

  /// Splits across a batch of expense_ids at once — for group-level balance
  /// calculations (GroupHomeController) and cross-expense aggregations
  /// (AnalysisRepository) that need every split in one query rather than
  /// per-expense.
  Future<List<Map<String, dynamic>>> getSplitsByExpenseIds(
      List<String> expenseIds) {
    return _local.getSplitsByExpenseIds(expenseIds);
  }

  // ── For SyncService's item_assignment delete-push cascade ──────────────────
  // Same shape as SyncService's generic _pushTableDeletes for every other
  // table (getPendingDeletes/hardDelete/setSyncError) — those stay on
  // LocalDatabase because one implementation genuinely serves six different
  // tables at once. item_assignment's composite key means it can't share
  // that implementation, but the methods below are still hardcoded to this
  // one table, same as everything else in this file — so they belong here,
  // not on LocalDatabase, same reasoning as getAssignmentsByItems above.

  Future<List<Map<String, dynamic>>> getPendingDeleteAssignments() {
    return _local.getPendingDeleteAssignments();
  }

  Future<void> hardDeleteAssignment(String itemId, String memberId) {
    return _local.hardDeleteAssignment(itemId, memberId);
  }

  Future<void> setAssignmentSyncError(
      String itemId, String memberId, String message) {
    return _local.setAssignmentSyncError(itemId, memberId, message);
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
