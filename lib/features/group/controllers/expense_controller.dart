import 'package:flutter/foundation.dart';
import '../../../data/repositories/expense_repository.dart';
import '../../../data/repositories/currency_repository.dart';
import '../../../models/expense_model.dart';
import '../../../models/expense_split_model.dart';

class ExpenseController {
  ExpenseController._();
  static final ExpenseController instance = ExpenseController._();

  final _repo = ExpenseRepository.instance;
  final _currencyRepo = CurrencyRepository.instance;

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
    List<ExpenseSplitModel> splits, {
    required String baseCurrency,
  }) async {
    loading.value = true;
    error.value = null;
    try {
      final withMyr = await _withMyrAmount(expense, baseCurrency);
      await _repo.createExpense(withMyr, splits);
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
    List<ExpenseSplitModel> splits, {
    required String baseCurrency,
  }) async {
    loading.value = true;
    error.value = null;
    try {
      final withMyr = await _withMyrAmount(expense, baseCurrency);
      await _repo.updateExpense(withMyr, splits);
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

  // ── MYR amount helper ─────────────────────────────────────────────────────

  /// Returns a copy of [expense] with [myrAmount] populated.
  ///
  /// Logic (in priority order):
  ///   1. Expense currency is MYR             → myrAmount = total_amount
  ///   2. Group base currency is MYR          → myrAmount = converted_amount
  ///   3. Neither is MYR                      → fetch BNM rate for
  ///                                             currency → MYR at expense date,
  ///                                             myrAmount = total_amount × rate
  ///
  /// If the BNM rate fetch fails in case 3, falls back to 0.00 and logs a
  /// warning — the user can correct it later by editing the expense.
  Future<ExpenseModel> _withMyrAmount(
    ExpenseModel expense,
    String baseCurrency,
  ) async {
    double myrAmount;

    if (expense.currency == 'MYR') {
      // Case 1 — expense is already in MYR
      myrAmount = expense.totalAmount;
    } else if (baseCurrency == 'MYR') {
      // Case 2 — group base is MYR, converted_amount is already in MYR
      myrAmount = expense.convertedAmount ?? expense.totalAmount;
    } else {
      // Case 3 — both expense currency and base currency are non-MYR
      // Fetch the expense currency → MYR rate at the expense date
      try {
        final rateModel = await _currencyRepo.fetchRate(
          currencyCode: expense.currency,
          baseCurrency: 'MYR',
          date: expense.date,
        );
        myrAmount = double.parse(
          (expense.totalAmount * rateModel.rate).toStringAsFixed(2),
        );
      } catch (e) {
        debugPrint(
          '[ExpenseController] MYR rate fetch failed for '
          '${expense.currency} → MYR: $e. Defaulting myr_amount to 0.',
        );
        myrAmount = 0.0;
      }
    }

    return expense.copyWith(myrAmount: myrAmount);
  }
}
