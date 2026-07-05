import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_client.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ExpenseRemoteDataSource
//
// Plain Supabase CRUD (+ Storage for receipts) for expense, item, tax,
// split, receipt, and item_assignment. No business logic, no SQLite access,
// no synchronization logic — every method just makes the call and lets
// exceptions propagate. ExpenseRepository decides what to do if any of
// these throw.
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseRemoteDataSource {
  ExpenseRemoteDataSource._();
  static final ExpenseRemoteDataSource instance =
      ExpenseRemoteDataSource._();

  SupabaseClient get _client => SupabaseClientProvider.client;

  // ── Create ───────────────────────────────────────────────────────────────

  Future<void> insertExpense(Map<String, dynamic> row) {
    return _client.from('expense').insert(row);
  }

  Future<void> insertItem(Map<String, dynamic> row) {
    return _client.from('item').insert(row);
  }

  Future<void> insertTax(Map<String, dynamic> row) {
    return _client.from('tax').insert(row);
  }

  Future<void> insertSplit(Map<String, dynamic> row) {
    return _client.from('split').insert(row);
  }

  Future<void> insertReceipt(Map<String, dynamic> row) {
    return _client.from('receipt').insert(row);
  }

  Future<void> insertAssignment(Map<String, dynamic> row) {
    return _client.from('item_assignment').insert(row);
  }

  // ── Update (parent expense row only — children are wipe-and-reinsert) ──────

  Future<void> updateExpenseFields(
      String expenseId, Map<String, dynamic> fields) {
    return _client.from('expense').update(fields).eq('expense_id', expenseId);
  }

  // ── Delete ───────────────────────────────────────────────────────────────

  /// Deletes just the expense row. Its FK constraints (item/tax/split/
  /// receipt → expense, item_assignment → item) are ON DELETE CASCADE on
  /// Supabase, so this one call removes everything remotely — no need for
  /// separate child deletes when the whole expense is going away.
  Future<void> deleteExpense(String expenseId) {
    return _client.from('expense').delete().eq('expense_id', expenseId);
  }

  /// Used for the edit-time "wipe and reinsert" case, where an individual
  /// child row is removed but the parent expense stays alive — unlike
  /// deleteExpense, there's no parent-delete cascade to lean on here.
  Future<void> deleteChildRow(String table, String pkCol, String id) {
    return _client.from(table).delete().eq(pkCol, id);
  }

  Future<void> deleteAssignment(String itemId, String memberId) {
    return _client
        .from('item_assignment')
        .delete()
        .eq('item_id', itemId)
        .eq('member_id', memberId);
  }

  // ── Push (upsert — retry-safe) ───────────────────────────────────────────

  Future<void> upsertExpense(Map<String, dynamic> row) {
    return _client.from('expense').upsert(row);
  }

  Future<void> upsertChildRow(String table, Map<String, dynamic> row) {
    return _client.from(table).upsert(row);
  }

  Future<void> upsertAssignment(Map<String, dynamic> row) {
    return _client.from('item_assignment').upsert(row);
  }

  // ── Receipt storage ──────────────────────────────────────────────────────

  /// Uploads the file at [localPath] to Supabase Storage and returns the
  /// storage key (online_path). Returns null if the upload fails — the
  /// caller decides how to handle that (e.g. keep the receipt local-only
  /// for now and retry later).
  Future<String?> uploadReceipt({
    required String expenseId,
    required String receiptId,
    required String localPath,
  }) async {
    final fileExt = localPath.split('.').last.toLowerCase();
    final key = 'receipts/$expenseId/$receiptId.$fileExt';
    final bytes = await File(localPath).readAsBytes();
    await _client.storage.from('receipts').uploadBinary(
          key,
          bytes,
          fileOptions: FileOptions(contentType: 'image/$fileExt'),
        );
    return key;
  }

  // ── Pull ─────────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> fetchExpensesByGroupIds(
      List<String> groupIds) async {
    final rows = await _client
        .from('expense')
        .select(
            'expense_id, group_id, date, category, total_amount, currency, '
            'converted_amount, split_method, paid_by, income_tax_member_id, '
            'income_tax_category, exchange_rate, discount, rounding, '
            'myr_amount, description, created_at')
        .inFilter('group_id', groupIds);
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }

  /// Generic child-table fetch, scoped by [fkCol] IN [fkValues].
  Future<List<Map<String, dynamic>>> fetchChildTable(
    String table, {
    required String cols,
    required String fkCol,
    required List<String> fkValues,
  }) async {
    if (fkValues.isEmpty) return [];
    final rows =
        await _client.from(table).select(cols).inFilter(fkCol, fkValues);
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchAssignmentsByItemIds(
      List<String> itemIds) async {
    if (itemIds.isEmpty) return [];
    final rows = await _client
        .from('item_assignment')
        .select('item_id, member_id, quantity_assigned')
        .inFilter('item_id', itemIds);
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }
}
