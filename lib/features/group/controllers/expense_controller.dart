import '../../../data/repositories/expense_repository.dart';
import '../../onboarding/controllers/demo_data_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ExpenseController
//
// Thin adapter over ExpenseRepository — never touches SQLite or Supabase
// directly. Works with raw row maps (Supabase-shaped column names), matching
// what expense_sheet.dart/expense_detail_page.dart/group_activity_tab.dart
// already build directly; there's no separate typed model layer here.
//
// createExpense/updateExpense/deleteExpense don't need error-wrapping here:
// ExpenseRepository is offline-first — local writes happen immediately and
// only throw on a genuine local failure (rare), while remote push failures
// are caught internally and simply leave the row pending for the next sync.
// Callers can keep their existing try/catch shape around these calls.
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseController {
  ExpenseController._();
  static final ExpenseController instance = ExpenseController._();

  final ExpenseRepository _repository = ExpenseRepository.instance;

  // ── Create ────────────────────────────────────────────────────────────────

  Future<void> createExpense({
    required Map<String, dynamic> expenseRow,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> taxes,
    required List<Map<String, dynamic>> splits,
    required List<Map<String, dynamic>> assignments,
    String? receiptLocalPath,
  }) {
    return _repository.createExpense(
      expenseRow: expenseRow,
      items: items,
      taxes: taxes,
      splits: splits,
      assignments: assignments,
      receiptLocalPath: receiptLocalPath,
    );
  }

  // ── Update ────────────────────────────────────────────────────────────────

  Future<void> updateExpense({
    required String expenseId,
    required Map<String, dynamic> expenseFields,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> taxes,
    required List<Map<String, dynamic>> splits,
    required List<Map<String, dynamic>> assignments,
    String? newReceiptLocalPath,
    bool receiptRemoved = false,
  }) {
    return _repository.updateExpense(
      expenseId: expenseId,
      expenseFields: expenseFields,
      items: items,
      taxes: taxes,
      splits: splits,
      assignments: assignments,
      newReceiptLocalPath: newReceiptLocalPath,
      receiptRemoved: receiptRemoved,
    );
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> deleteExpense(String expenseId) {
    return _repository.deleteExpense(expenseId);
  }

  // ── Local-first reads ────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getExpensesByGroup(String groupId) {
    if (groupId == DemoDataController.demoGroupId) {
      return Future.value(DemoDataController.instance.demoExpenses);
    }
    return _repository.getExpensesByGroup(groupId);
  }

  Future<List<Map<String, dynamic>>> getSplitsByExpenseIds(
      List<String> expenseIds) {
    if (expenseIds.any((id) => id.startsWith('demo-expense-'))) {
      final splits = DemoDataController.instance.demoSplits
          .where((s) => expenseIds.contains(s['expense_id']))
          .toList();
      return Future.value(splits);
    }
    return _repository.getSplitsByExpenseIds(expenseIds);
  }

  Future<Map<String, dynamic>> getExpenseDetail(String expenseId) {
    if (expenseId.startsWith('demo-expense-')) {
      return Future.value(
          DemoDataController.instance.demoExpenseDetail(expenseId));
    }
    return _repository.getExpenseDetail(expenseId);
  }
}
