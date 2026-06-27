import 'package:flutter/foundation.dart';
import '../../../data/repositories/expense_repository.dart';
import '../../../models/expense_model.dart';
import '../../../models/expense_split_model.dart';

class ExpenseController {
  ExpenseController._();
  static final ExpenseController instance = ExpenseController._();

  final _repo = ExpenseRepository.instance;

  // ── Exposed state ─────────────────────────────────────────────────────────

  final ValueNotifier<List<ExpenseModel>> expenses = ValueNotifier([]);
  final ValueNotifier<ExpenseModel?> selectedExpense = ValueNotifier(null);
  final ValueNotifier<List<ExpenseSplitModel>> selectedSplits =
      ValueNotifier([]);
  final ValueNotifier<bool> loading = ValueNotifier(false);
  final ValueNotifier<String?> error = ValueNotifier(null);

  // ── Load ──────────────────────────────────────────────────────────────────

  Future<void> loadExpenses(String groupId) async {
    loading.value = true;
    error.value = null;
    try {
      expenses.value = await _repo.fetchExpenses(groupId);
    } catch (e) {
      error.value = 'Could not load expenses.';
      debugPrint('[ExpenseController] loadExpenses error: $e');
    } finally {
      loading.value = false;
    }
  }

  Future<void> loadExpenseDetail(String expenseId) async {
    loading.value = true;
    error.value = null;
    try {
      final result = await _repo.getExpenseDetail(expenseId);
      selectedExpense.value = result.expense;
      selectedSplits.value = result.splits;
    } catch (e) {
      error.value = 'Could not load expense detail.';
      debugPrint('[ExpenseController] loadExpenseDetail error: $e');
    } finally {
      loading.value = false;
    }
  }

  // ── Create ────────────────────────────────────────────────────────────────

  Future<void> createExpense(
    ExpenseModel expense,
    List<ExpenseSplitModel> splits,
  ) async {
    loading.value = true;
    error.value = null;
    try {
      await _repo.createExpense(expense, splits);
    } catch (e) {
      error.value = 'Could not save expense.';
      debugPrint('[ExpenseController] createExpense error: $e');
      rethrow;
    } finally {
      loading.value = false;
    }
  }

  // ── Update ────────────────────────────────────────────────────────────────

  Future<void> updateExpense(
    ExpenseModel expense,
    List<ExpenseSplitModel> splits,
  ) async {
    loading.value = true;
    error.value = null;
    try {
      await _repo.updateExpense(expense, splits);
    } catch (e) {
      error.value = 'Could not update expense.';
      debugPrint('[ExpenseController] updateExpense error: $e');
      rethrow;
    } finally {
      loading.value = false;
    }
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> deleteExpense(String expenseId) async {
    loading.value = true;
    error.value = null;
    try {
      await _repo.deleteExpense(expenseId);
      expenses.value =
          expenses.value.where((e) => e.expenseId != expenseId).toList();
    } catch (e) {
      error.value = 'Could not delete expense.';
      debugPrint('[ExpenseController] deleteExpense error: $e');
      rethrow;
    } finally {
      loading.value = false;
    }
  }
}
