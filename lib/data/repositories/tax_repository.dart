// tax_repository.dart

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/tax_relief_model.dart';

class TaxRepository {
  TaxRepository._();
  static final TaxRepository instance = TaxRepository._();

  final _db = Supabase.instance.client;

  // ── Available years ────────────────────────────────────────────────────────

  Future<List<int>> fetchAvailableYears({required String userId}) async {
    try {
      final memberIds = await _getMemberIds(userId);
      if (memberIds.isEmpty) return [DateTime.now().year];

      final rows = await _db
          .from('expense')
          .select('date')
          .inFilter('income_tax_member_id', memberIds)
          .not('income_tax_category', 'is', null);

      final years = (rows as List)
          .map((r) => DateTime.parse(r['date'] as String).year)
          .toSet()
          .toList()
        ..sort();

      final currentYear = DateTime.now().year;
      if (!years.contains(currentYear)) years.add(currentYear);
      return years;
    } catch (e) {
      debugPrint('[TaxRepository] fetchAvailableYears error: $e');
      return [DateTime.now().year];
    }
  }

  // ── Expense rows with receipt ──────────────────────────────────────────────

  /// Fetches all tax-tagged expenses for [userId] in [year], each with its
  /// receipt online_path (null if no receipt uploaded).
  Future<List<TaxExpenseRow>> fetchExpenseRows({
    required String userId,
    required int year,
  }) async {
    final memberIds = await _getMemberIds(userId);
    if (memberIds.isEmpty) return [];

    final startDate = DateTime(year, 1, 1).toIso8601String();
    final endDate = DateTime(year + 1, 1, 1).toIso8601String();

    // Fetch expenses
    final expenseRows = await _db
        .from('expense')
        .select(
          'expense_id, date, description, myr_amount, income_tax_category',
        )
        .inFilter('income_tax_member_id', memberIds)
        .not('income_tax_category', 'is', null)
        .gte('date', startDate)
        .lt('date', endDate)
        .order('date', ascending: true);
    final expenses = expenseRows as List;
    if (expenses.isEmpty) return [];

    // Fetch receipts for those expense ids
    final expenseIds = expenses.map((r) => r['expense_id'] as String).toList();

    final receiptRows = await _db
        .from('receipt')
        .select('expense_id, online_path')
        .inFilter('expense_id', expenseIds);

    // Build expense_id → online_path map (first receipt per expense)
    final receiptMap = <String, String>{};
    for (final r in receiptRows as List) {
      final eid = r['expense_id'] as String;
      final path = r['online_path'] as String?;
      if (!receiptMap.containsKey(eid) && path != null && path.isNotEmpty) {
        receiptMap[eid] = path;
      }
    }

    return expenses.map((r) {
      final eid = r['expense_id'] as String;
      return TaxExpenseRow(
        expenseId: eid,
        incomeTaxCategory: r['income_tax_category'] as String,
        date: DateTime.parse(r['date'] as String).toLocal(),
        description: r['description'] as String? ?? '',
        myrAmount: (r['myr_amount'] as num).toDouble(),
        receiptPath: receiptMap[eid],
      );
    }).toList();
  }

  // ── Raw totals (for cap calculation) ──────────────────────────────────────

  Future<Map<String, double>> fetchRawTotals({
    required String userId,
    required int year,
  }) async {
    try {
      final memberIds = await _getMemberIds(userId);
      if (memberIds.isEmpty) return {};

      final startDate = DateTime(year, 1, 1).toIso8601String();
      final endDate = DateTime(year + 1, 1, 1).toIso8601String();

      final rows = await _db
          .from('expense')
          .select('income_tax_category, myr_amount')
          .inFilter('income_tax_member_id', memberIds)
          .not('income_tax_category', 'is', null)
          .gte('date', startDate)
          .lt('date', endDate);

      final totals = <String, double>{};
      for (final row in rows as List) {
        final code = row['income_tax_category'] as String;
        final amount = (row['myr_amount'] as num).toDouble();
        totals[code] = (totals[code] ?? 0.0) + amount;
      }
      return totals;
    } catch (e) {
      debugPrint('[TaxRepository] fetchRawTotals error: $e');
      rethrow;
    }
  }

  // ── User profile ───────────────────────────────────────────────────────────

  /// Fetches name (username) and email for the PDF header.
  Future<({String name, String email})> fetchUserProfile({
    required String userId,
  }) async {
    try {
      final row = await _db
          .from('profile')
          .select('username, email')
          .eq('user_id', userId)
          .single();
      return (
        name: row['username'] as String? ?? '',
        email: row['email'] as String? ?? '',
      );
    } catch (e) {
      debugPrint('[TaxRepository] fetchUserProfile error: $e');
      return (name: '', email: '');
    }
  }

  // ── Helper ─────────────────────────────────────────────────────────────────

  Future<List<String>> _getMemberIds(String userId) async {
    final rows = await _db
        .from('member')
        .select('member_id')
        .eq('user_id', userId)
        .eq('status', 'active');
    return (rows as List).map((r) => r['member_id'] as String).toList();
  }
}
