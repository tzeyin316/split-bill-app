// lib/features/group/repositories/analysis_repository.dart

import 'package:supabase_flutter/supabase_flutter.dart';

class AnalysisRepository {
  AnalysisRepository._();
  static final AnalysisRepository instance = AnalysisRepository._();

  SupabaseClient get _client => Supabase.instance.client;

  // ── Member lookup ──────────────────────────────────────────────────────────

  /// Resolves the member_id for the logged-in user within the given group.
  /// Returns null if the user has no member row in this group.
  Future<String?> fetchMemberId({
    required String groupId,
    required String userId,
  }) async {
    final row = await _client
        .from('member')
        .select('member_id')
        .eq('group_id', groupId)
        .eq('user_id', userId)
        .eq('status', 'active')
        .maybeSingle();
    return row?['member_id'] as String?;
  }

  // ── Group totals ───────────────────────────────────────────────────────────

  /// Returns sum of converted_amount per category for the group.
  /// [start] and [end] are optional — omit both for all-time.
  Future<Map<String, double>> fetchGroupTotals({
    required String groupId,
    DateTime? start,
    DateTime? end,
  }) async {
    var query = _client
        .from('expense')
        .select('category, converted_amount')
        .eq('group_id', groupId);

    if (start != null) {
      query = query.gte('date', start.toIso8601String());
    }
    if (end != null) {
      query = query.lte('date', end.toIso8601String());
    }

    final rows = await query;
    return _aggregateByCategory(rows as List, 'converted_amount');
  }

  // ── My share totals ────────────────────────────────────────────────────────

  /// Returns sum of converted_amt_owed per category for the given member.
  /// Joins split → expense to get category and apply date filter.
  Future<Map<String, double>> fetchMyShareTotals({
    required String groupId,
    required String memberId,
    DateTime? start,
    DateTime? end,
  }) async {
    // Supabase: select from split, join expense via expense_id foreign key
    var query = _client
        .from('split')
        .select('converted_amt_owed, expense:expense_id(category, date, group_id)')
        .eq('debtor_id', memberId);

    final rows = (await query) as List;

    // Filter in Dart: group_id match + date range (Supabase doesn't support
    // filtering on joined columns directly in the JS client query builder)
    final filtered = rows.where((row) {
      final expense = row['expense'] as Map?;
      if (expense == null) return false;
      if (expense['group_id'] != groupId) return false;

      if (start != null || end != null) {
        final dateStr = expense['date'] as String?;
        if (dateStr == null) return false;
        final date = DateTime.tryParse(dateStr);
        if (date == null) return false;
        if (start != null && date.isBefore(start)) return false;
        if (end != null && date.isAfter(end)) return false;
      }

      return true;
    }).toList();

    // Build category → amount map
    final result = <String, double>{};
    for (final row in filtered) {
      final expense = row['expense'] as Map?;
      final category = (expense?['category'] as String?) ?? 'Others';
      final amount =
          (row['converted_amt_owed'] as num?)?.toDouble() ?? 0.0;
      result[category] = (result[category] ?? 0.0) + amount;
    }
    return result;
  }

  // ── Helper ─────────────────────────────────────────────────────────────────

  Map<String, double> _aggregateByCategory(
      List rows, String amountField) {
    final result = <String, double>{};
    for (final row in rows) {
      final category = (row['category'] as String?) ?? 'Others';
      final amount = (row[amountField] as num?)?.toDouble() ?? 0.0;
      result[category] = (result[category] ?? 0.0) + amount;
    }
    return result;
  }
}
