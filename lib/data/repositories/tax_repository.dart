// lib/data/repositories/tax_repository.dart

import 'package:flutter/foundation.dart';
import '../../models/tax_relief_model.dart';
import 'group_repository.dart';
import 'expense_repository.dart';
import 'profile_repository.dart';

// ─────────────────────────────────────────────────────────────────────────────
// TaxRepository
//
// Tax owns no table of its own — it's a cross-group aggregation over
// expense/receipt data (via ExpenseRepository) and member data (via
// GroupRepository), plus the user's own profile for the PDF header (via
// ProfileRepository). Same shape as AnalysisRepository: no
// LocalDataSource/RemoteDataSource of its own, just reads through the peer
// repositories that own the underlying tables.
//
// Cross-group by design: tax relief covers every expense the user tagged
// with a relief category, in any group they're in — not scoped to one
// group the way expense/analysis features are.
//
// Local-first, and now offline-capable for free: since expense/receipt
// data is already synced into SQLite, tax relief works without a network
// call, using whatever's currently on the device.
// ─────────────────────────────────────────────────────────────────────────────

class TaxRepository {
  TaxRepository._();
  static final TaxRepository instance = TaxRepository._();

  final GroupRepository _groupRepo = GroupRepository.instance;
  final ExpenseRepository _expenseRepo = ExpenseRepository.instance;
  final ProfileRepository _profileRepo = ProfileRepository.instance;

  // ── Available years ────────────────────────────────────────────────────────

  Future<List<int>> fetchAvailableYears({required String userId}) async {
    try {
      final memberIds = await _getMemberIds(userId);
      if (memberIds.isEmpty) return [DateTime.now().year];

      final rows = await _expenseRepo.getExpensesByTaxMember(memberIds);

      final years = rows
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

    final start = DateTime(year, 1, 1);
    final end = DateTime(year + 1, 1, 1);

    final expenses = await _expenseRepo.getExpensesByTaxMember(
      memberIds,
      start: start,
      end: end,
    );
    if (expenses.isEmpty) return [];

    final expenseIds = expenses.map((r) => r['expense_id'] as String).toList();
    final receiptRows = await _expenseRepo.getReceiptsByExpenseIds(expenseIds);

    // Build expense_id → (local_path, online_path) maps (first receipt per
    // expense). local_path is checked first by the controller/viewer — it's
    // the original file still on-device, if it hasn't been cleaned up —
    // online_path is the fallback when it's gone.
    final localMap = <String, String>{};
    final onlineMap = <String, String>{};
    for (final r in receiptRows) {
      final eid = r['expense_id'] as String;
      final localPath = r['local_path'] as String?;
      final onlinePath = r['online_path'] as String?;
      if (!localMap.containsKey(eid) &&
          localPath != null &&
          localPath.isNotEmpty) {
        localMap[eid] = localPath;
      }
      if (!onlineMap.containsKey(eid) &&
          onlinePath != null &&
          onlinePath.isNotEmpty) {
        onlineMap[eid] = onlinePath;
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
        localPath: localMap[eid],
        receiptPath: onlineMap[eid],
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

      final start = DateTime(year, 1, 1);
      final end = DateTime(year + 1, 1, 1);

      final rows = await _expenseRepo.getExpensesByTaxMember(
        memberIds,
        start: start,
        end: end,
      );

      final totals = <String, double>{};
      for (final row in rows) {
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
      final row = await _profileRepo.loadProfile(userId);
      return (
        name: row?['username'] as String? ?? '',
        email: row?['email'] as String? ?? '',
      );
    } catch (e) {
      debugPrint('[TaxRepository] fetchUserProfile error: $e');
      return (name: '', email: '');
    }
  }

  // ── Helper ─────────────────────────────────────────────────────────────────

  Future<List<String>> _getMemberIds(String userId) {
    return _groupRepo.getActiveMemberIdsForUser(userId);
  }
}
