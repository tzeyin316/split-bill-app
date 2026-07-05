// lib/data/repositories/analysis_repository.dart

import '../local/local_database.dart';
import 'group_repository.dart';
import 'expense_repository.dart';

// ─────────────────────────────────────────────────────────────────────────────
// AnalysisRepository
//
// Analysis owns no table of its own — it's a pure aggregation over data
// that GroupRepository/ExpenseRepository already own locally. So unlike
// the domain repositories, this one has no LocalDataSource/RemoteDataSource
// of its own; it reads through the peer repositories that do (same shape as
// GroupHomeController reading through GroupController/ExpenseController for
// its balance math — a cross-cutting computation isn't its own domain).
//
// Local-first, and now offline-capable for free: since expense/split data
// is already synced into SQLite by ExpenseRepository, analysis works
// without a network call, using whatever's currently on the device.
// ─────────────────────────────────────────────────────────────────────────────

class AnalysisRepository {
  AnalysisRepository._();
  static final AnalysisRepository instance = AnalysisRepository._();

  final GroupRepository _groupRepo = GroupRepository.instance;
  final ExpenseRepository _expenseRepo = ExpenseRepository.instance;

  // ── Member lookup ──────────────────────────────────────────────────────────

  /// Resolves the member_id for the logged-in user within the given group.
  /// Returns null if the user has no active member row in this group.
  Future<String?> fetchMemberId({
    required String groupId,
    required String userId,
  }) async {
    final members = await _groupRepo.getMembersByGroup(groupId);
    for (final m in members) {
      if (m['user_id'] == userId && m['status'] == 'active') {
        return m['member_id'] as String?;
      }
    }
    return null;
  }

  // ── Group totals ───────────────────────────────────────────────────────────

  /// Returns sum of converted_amount per category for the group.
  /// [start] and [end] are optional — omit both for all-time.
  Future<Map<String, double>> fetchGroupTotals({
    required String groupId,
    DateTime? start,
    DateTime? end,
  }) async {
    final expenses = await _expenseRepo.getExpensesByGroup(groupId);
    final filtered = _filterByDateRange(expenses, start, end);
    return _aggregateByCategory(filtered, 'converted_amount');
  }

  // ── My share totals ────────────────────────────────────────────────────────

  /// Returns sum of converted_amt_owed per category for the given member.
  /// Scoped to the group's expenses first (which also gives category/date
  /// for free), then splits for just those expense_ids — simpler than the
  /// old remote join, which had to filter group_id/date in Dart anyway
  /// because Supabase's client can't filter on joined columns directly.
  Future<Map<String, double>> fetchMyShareTotals({
    required String groupId,
    required String memberId,
    DateTime? start,
    DateTime? end,
  }) async {
    final expenses = await _expenseRepo.getExpensesByGroup(groupId);
    final filteredExpenses = _filterByDateRange(expenses, start, end);

    final categoryByExpenseId = <String, String>{
      for (final e in filteredExpenses)
        e['expense_id'] as String: (e['category'] as String?) ?? 'Others',
    };
    final expenseIds = categoryByExpenseId.keys.toList();

    final splits =
        await LocalDatabase.instance.getSplitsByExpenseIds(expenseIds);

    final result = <String, double>{};
    for (final row in splits) {
      if (row['debtor_id'] != memberId) continue;
      final category =
          categoryByExpenseId[row['expense_id'] as String] ?? 'Others';
      final amount = (row['converted_amt_owed'] as num?)?.toDouble() ?? 0.0;
      result[category] = (result[category] ?? 0.0) + amount;
    }
    return result;
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  List<Map<String, dynamic>> _filterByDateRange(
    List<Map<String, dynamic>> rows,
    DateTime? start,
    DateTime? end,
  ) {
    if (start == null && end == null) return rows;
    return rows.where((row) {
      final dateStr = row['date'] as String?;
      if (dateStr == null) return false;
      final date = DateTime.tryParse(dateStr);
      if (date == null) return false;
      if (start != null && date.isBefore(start)) return false;
      if (end != null && date.isAfter(end)) return false;
      return true;
    }).toList();
  }

  Map<String, double> _aggregateByCategory(
      List<Map<String, dynamic>> rows, String amountField) {
    final result = <String, double>{};
    for (final row in rows) {
      final category = (row['category'] as String?) ?? 'Others';
      final amount = (row[amountField] as num?)?.toDouble() ?? 0.0;
      result[category] = (result[category] ?? 0.0) + amount;
    }
    return result;
  }
}
