import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../models/expense_model.dart';
import '../../models/expense_split_model.dart';
import '../remote/supabase_client.dart';

class ExpenseRepository {
  ExpenseRepository._();
  static final ExpenseRepository instance = ExpenseRepository._();

  SupabaseClient get _client => SupabaseClientProvider.client;
  static const _uuid = Uuid();

  // ── Fetch ─────────────────────────────────────────────────────────────────

  Future<List<ExpenseModel>> fetchExpenses(String groupId) async {
    final rows = await _client
        .from('expense')
        .select(
            'expense_id, group_id, date, description, category, total_amount, '
            'converted_amount, currency, exchange_rate, split_method, paid_by, '
            'discount, rounding, income_tax_category, income_tax_member_id')
        .eq('group_id', groupId)
        .order('date', ascending: false);

    return (rows as List)
        .map((r) => ExpenseModel.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  Future<({ExpenseModel expense, List<ExpenseSplitModel> splits})>
      getExpenseDetail(String expenseId) async {
    final expenseRow = await _client
        .from('expense')
        .select(
            'expense_id, group_id, date, description, category, total_amount, '
            'converted_amount, currency, exchange_rate, split_method, paid_by, '
            'discount, rounding, income_tax_category, income_tax_member_id')
        .eq('expense_id', expenseId)
        .single();

    final splitsRaw = await _client
        .from('split')
        .select('split_id, expense_id, debtor_id, creditor_id, amount_owed, converted_amt_owed')
        .eq('expense_id', expenseId);

    final splits = (splitsRaw as List)
        .map((r) =>
            ExpenseSplitModel.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();

    return (
      expense: ExpenseModel.fromMap(
          Map<String, dynamic>.from(expenseRow as Map)),
      splits: splits,
    );
  }

  // ── Create ────────────────────────────────────────────────────────────────

  Future<void> createExpense(
    ExpenseModel expense,
    List<ExpenseSplitModel> splits,
  ) async {
    await _client.from('expense').insert({
      ...expense.toMap(),
      'expense_id': expense.expenseId.isEmpty ? _uuid.v4() : expense.expenseId,
    });

    for (final split in splits) {
      await _client.from('split').insert({
        ...split.toMap(),
        'split_id': split.splitId.isEmpty ? _uuid.v4() : split.splitId,
      });
    }
  }

  // ── Update ────────────────────────────────────────────────────────────────

  Future<void> updateExpense(
    ExpenseModel expense,
    List<ExpenseSplitModel> splits,
  ) async {
    await _client
        .from('expense')
        .update(expense.toMap()..remove('expense_id'))
        .eq('expense_id', expense.expenseId);

    // Wipe and re-insert splits
    await _client.from('split').delete().eq('expense_id', expense.expenseId);
    for (final split in splits) {
      await _client.from('split').insert({
        ...split.toMap(),
        'split_id': split.splitId.isEmpty ? _uuid.v4() : split.splitId,
      });
    }
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> deleteExpense(String expenseId) async {
    // Delete in FK-safe order
    final itemRows = await _client
        .from('item')
        .select('item_id')
        .eq('expense_id', expenseId);
    final itemIds = (itemRows as List)
        .map((r) => r['item_id'] as String)
        .toList();

    if (itemIds.isNotEmpty) {
      await _client
          .from('item_assignment')
          .delete()
          .inFilter('item_id', itemIds);
    }

    await Future.wait([
      _client.from('split').delete().eq('expense_id', expenseId),
      _client.from('item').delete().eq('expense_id', expenseId),
      _client.from('tax').delete().eq('expense_id', expenseId),
      _client.from('receipt').delete().eq('expense_id', expenseId),
    ]);

    await _client.from('expense').delete().eq('expense_id', expenseId);
  }
}
