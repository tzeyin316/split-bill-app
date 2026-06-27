import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/utils/expense_utils.dart';
import '../../../data/repositories/group_repository.dart';
import '../../../data/repositories/payment_repository.dart';

// ── Debt edge data class (mirrors the private _DebtEdge in group_home_tab) ──
// Kept here so group_home_tab can receive a typed list from this controller
// once wired up. For now group_home_tab still owns its own _DebtEdge;
// this mirrors the same shape for the controller layer.

class DebtEdge {
  final String debtorId;
  final String creditorId;
  final String debtorName;
  final String creditorName;
  final double amount;

  const DebtEdge({
    required this.debtorId,
    required this.creditorId,
    required this.debtorName,
    required this.creditorName,
    required this.amount,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// GroupDetailController
//
// Owns all heavy logic for a single open group:
//   • loadBalances()           — debt simplification algorithm (from group_home_tab._load)
//   • recordSettlementPayment()— quick-settle (from group_home_tab._recordPayment)
//   • leaveGroup()             — status update (from group_detail_page._leaveGroup)
//
// State is exposed via ValueNotifier fields so Views can listen without GetX.
// (GetX wiring is deferred — Views still call methods directly for now.)
// ─────────────────────────────────────────────────────────────────────────────

class GroupDetailController {
  GroupDetailController._();
  static final GroupDetailController instance = GroupDetailController._();

  final _groupRepo = GroupRepository.instance;
  final _paymentRepo = PaymentRepository.instance;

  SupabaseClient get _client => Supabase.instance.client;

  // ── Exposed state ─────────────────────────────────────────────────────────

  final ValueNotifier<bool> loading = ValueNotifier(false);
  final ValueNotifier<String?> error = ValueNotifier(null);

  final ValueNotifier<List<DebtEdge>> debts = ValueNotifier([]);
  final ValueNotifier<Map<String, String>> memberMap = ValueNotifier({});
  final ValueNotifier<String?> myMemberId = ValueNotifier(null);

  final ValueNotifier<double> myExpenses = ValueNotifier(0);
  final ValueNotifier<double> groupExpenses = ValueNotifier(0);
  final ValueNotifier<double> iAmOwed = ValueNotifier(0);
  final ValueNotifier<double> iOwe = ValueNotifier(0);

  String get _userId => _client.auth.currentUser?.id ?? '';

  // ── loadBalances ──────────────────────────────────────────────────────────
  //
  // Runs 4 Supabase queries in sequence:
  //   1. members
  //   2. expenses (for expense metrics + expense_ids)
  //   3. splits   (scoped to those expense_ids)
  //   4. payments (for balance netting)
  //
  // Then runs the greedy debt-simplification algorithm and updates all state.

  Future<void> loadBalances(String groupId) async {
    loading.value = true;
    error.value = null;

    try {
      // 1. Members
      final membersRaw = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', groupId);

      final map = <String, String>{};
      String? myId;
      for (final m in membersRaw as List) {
        final mid = m['member_id'] as String;
        map[mid] = (m['display_name'] as String?) ?? 'Unknown';
        if ((m['user_id'] as String?) == _userId) myId = mid;
      }

      // 2. Expenses — metrics + expense IDs for split query
      final expensesRaw = await _client
          .from('expense')
          .select('expense_id, converted_amount, total_amount, paid_by')
          .eq('group_id', groupId);

      double groupTotal = 0;
      double myTotal = 0;
      final expenseIds = <String>[];

      for (final e in expensesRaw as List) {
        final amt =
            ((e['converted_amount'] ?? e['total_amount']) as num).toDouble();
        groupTotal += amt;
        if ((e['paid_by'] as String?) == myId) myTotal += amt;
        expenseIds.add(e['expense_id'] as String);
      }

      // 3. Splits
      final splitsRaw = expenseIds.isEmpty
          ? <dynamic>[]
          : await _client
              .from('split')
              .select('debtor_id, creditor_id, converted_amt_owed')
              .inFilter('expense_id', expenseIds);

      // 4. Payments
      final paymentsRaw = await _client
          .from('payment')
          .select('from_member_id, to_member_id, converted_amount')
          .eq('group_id', groupId);

      // ── Net balances: net[a][b] = how much a owes b ──────────────────────
      final net = <String, Map<String, double>>{};

      void addOwed(String debtor, String creditor, double amount) {
        if (debtor == creditor || amount == 0) return;
        net.putIfAbsent(debtor, () => {});
        net[debtor]![creditor] = (net[debtor]![creditor] ?? 0) + amount;
      }

      for (final s in splitsRaw as List) {
        final debtor = s['debtor_id'] as String?;
        final creditor = s['creditor_id'] as String?;
        final amt = (s['converted_amt_owed'] as num?)?.toDouble() ?? 0;
        if (debtor == null || creditor == null) continue;
        addOwed(debtor, creditor, amt);
      }

      for (final p in paymentsRaw as List) {
        final from = p['from_member_id'] as String?;
        final to = p['to_member_id'] as String?;
        if (from == null || to == null) continue;
        final amt = (p['converted_amount'] as num?)?.toDouble() ?? 0;
        addOwed(from, to, -amt); // payment reduces debt
      }

      // Collapse a→b and b→a into one direction per pair
      final pairNet = <String, double>{};
      final seenPairs = <String>{};
      for (final a in net.keys) {
        for (final b in net[a]!.keys) {
          final pairKey = ([a, b]..sort()).join('|');
          if (seenPairs.contains(pairKey)) continue;
          seenPairs.add(pairKey);
          final aOwesB = net[a]?[b] ?? 0;
          final bOwesA = net[b]?[a] ?? 0;
          final diff = aOwesB - bOwesA;
          if (diff > 0.005) {
            pairNet['$a|$b'] = diff;
          } else if (diff < -0.005) {
            pairNet['$b|$a'] = -diff;
          }
        }
      }

      // Per-member net position: positive = is owed, negative = owes
      final netPosition = <String, double>{};
      pairNet.forEach((key, amount) {
        final parts = key.split('|');
        netPosition[parts[0]] = (netPosition[parts[0]] ?? 0) - amount;
        netPosition[parts[1]] = (netPosition[parts[1]] ?? 0) + amount;
      });

      // ── Greedy debt simplification ────────────────────────────────────────
      final debtors = netPosition.entries
          .where((e) => e.value < -0.005)
          .map((e) => [e.key, -e.value])
          .toList()
        ..sort((a, b) => (b[1] as double).compareTo(a[1] as double));

      final creditors = netPosition.entries
          .where((e) => e.value > 0.005)
          .map((e) => [e.key, e.value])
          .toList()
        ..sort((a, b) => (b[1] as double).compareTo(a[1] as double));

      final simplified = <DebtEdge>[];
      int di = 0, ci = 0;
      while (di < debtors.length && ci < creditors.length) {
        final debtorId = debtors[di][0] as String;
        final creditorId = creditors[ci][0] as String;
        final debtAmt = debtors[di][1] as double;
        final credAmt = creditors[ci][1] as double;
        final settle = debtAmt < credAmt ? debtAmt : credAmt;

        if (settle > 0.005) {
          simplified.add(DebtEdge(
            debtorId: debtorId,
            creditorId: creditorId,
            debtorName: map[debtorId] ?? 'Unknown',
            creditorName: map[creditorId] ?? 'Unknown',
            amount: expenseRound2(settle),
          ));
        }

        debtors[di][1] = debtAmt - settle;
        creditors[ci][1] = credAmt - settle;
        if ((debtors[di][1] as double) <= 0.005) di++;
        if ((creditors[ci][1] as double) <= 0.005) ci++;
      }

      // Sort: edges involving me first, then by amount descending
      simplified.sort((a, b) {
        final aMine = a.debtorId == myId || a.creditorId == myId;
        final bMine = b.debtorId == myId || b.creditorId == myId;
        if (aMine != bMine) return aMine ? -1 : 1;
        return b.amount.compareTo(a.amount);
      });

      final iAmOwedTotal = myId == null
          ? 0.0
          : simplified
              .where((d) => d.creditorId == myId)
              .fold(0.0, (s, d) => s + d.amount);
      final iOweTotal = myId == null
          ? 0.0
          : simplified
              .where((d) => d.debtorId == myId)
              .fold(0.0, (s, d) => s + d.amount);

      // Update all notifiers
      memberMap.value = map;
      myMemberId.value = myId;
      myExpenses.value = myTotal;
      groupExpenses.value = groupTotal;
      debts.value = simplified;
      iAmOwed.value = iAmOwedTotal;
      iOwe.value = iOweTotal;
      error.value = null;
    } catch (e) {
      debugPrint('[GroupDetailController] loadBalances error: $e');
      error.value = 'Could not load balances.';
    } finally {
      loading.value = false;
    }
  }

  // ── recordSettlementPayment ───────────────────────────────────────────────

  Future<void> recordSettlementPayment({
    required DebtEdge debt,
    required double amount,
    required String groupId,
    required String currency,
  }) async {
    await _paymentRepo.createSettlementPayment(
      fromMemberId: debt.debtorId,
      toMemberId: debt.creditorId,
      groupId: groupId,
      amount: expenseRound2(amount),
      currency: currency,
    );
  }

  // ── leaveGroup ────────────────────────────────────────────────────────────

  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    await _groupRepo.leaveGroup(groupId: groupId, userId: userId);
  }

  // ── Cleanup ───────────────────────────────────────────────────────────────

  void reset() {
    loading.value = false;
    error.value = null;
    debts.value = [];
    memberMap.value = {};
    myMemberId.value = null;
    myExpenses.value = 0;
    groupExpenses.value = 0;
    iAmOwed.value = 0;
    iOwe.value = 0;
  }
}
