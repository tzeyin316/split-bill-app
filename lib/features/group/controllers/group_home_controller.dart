import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/utils/expense_utils.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import 'expense_controller.dart';
import 'payment_controller.dart';
import 'group_controller.dart';

// ── Debt edge data class ────────────────────────────────────────────────────

class DebtEdge {
  final String debtorId;
  final String creditorId;
  final String debtorName;
  final String creditorName;
  final String debtorStatus;
  final double amount;

  const DebtEdge({
    required this.debtorId,
    required this.creditorId,
    required this.debtorName,
    required this.creditorName,
    required this.debtorStatus,
    required this.amount,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// GroupHomeController
//
// Owns the home tab's logic — the one place this math lives:
//   • loadBalances()            — reads members/expenses/splits/payments
//                                  locally, then runs the debt-simplification
//                                  algorithm
//   • recordSettlementPayment() — quick-settle from a computed debt edge
//
// Group-level concerns (leave group, rename, edit) are GroupController's
// job, called directly by the pages that need them — this controller is
// scoped to what the home tab shows: balances and debts, nothing else.
//
// NOT a singleton, unlike most other controllers in this app — its
// ValueNotifiers hold state for one specific group, not one global/app-wide
// concern. GroupHomeTab creates its own instance and disposes it, so
// navigating between different groups' pages (which can leave a previous
// group's page mounted-but-invisible on the Navigator stack) never risks
// one group's tab showing another group's leftover balances.
// ─────────────────────────────────────────────────────────────────────────────

class GroupHomeController {
  GroupHomeController();

  final _groupController = GroupController.instance;
  final _paymentController = PaymentController.instance;
  static const _uuid = Uuid();

  SupabaseClient get _client => Supabase.instance.client;
  String get _userId => _client.auth.currentUser?.id ?? '';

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

  // ── loadBalances ──────────────────────────────────────────────────────────
  //
  // Reads locally (no network round trip):
  //   1. members  — via GroupController
  //   2. expenses — via ExpenseController (for expense metrics + expense_ids)
  //   3. splits   — ExpenseController.getSplitsByExpenseIds (scoped to those ids)
  //   4. payments — via PaymentController (for balance netting)
  //
  // Then runs the greedy debt-simplification algorithm and updates all state.

  Future<void> loadBalances(String groupId) async {
    loading.value = true;
    error.value = null;

    try {
      final isDemo = groupId == DemoDataController.demoGroupId;

      // 1. Members — all-inclusive (includes 'left'), since a departed
      //    member's historical splits/payments still need their name to
      //    resolve correctly. They just can't be picked for a *new* one —
      //    that's enforced in the expense/payment forms, not here.
      //
      // For the demo group, everything below is built in-memory instead
      // of touching SQLite — same shape as the real repository calls, so
      // the rest of this method (netting, debt simplification) doesn't
      // need to know or care which source it came from.
      final membersRaw = isDemo
          ? DemoDataController.instance.demoMembers(_userId)
          : await _groupController.getAllMembersByGroup(groupId);

      final map = <String, String>{};
      final statusMap = <String, String>{};
      String? myId;
      for (final m in membersRaw) {
        final mid = m['member_id'] as String;
        map[mid] = (m['display_name'] as String?) ?? 'Unknown';
        statusMap[mid] = (m['status'] as String?) ?? 'active';
        if ((m['user_id'] as String?) == _userId) myId = mid;
      }

      // 2. Expenses — metrics + expense IDs for split query
      final expensesRaw = isDemo
          ? DemoDataController.instance.demoExpenses
          : await ExpenseController.instance.getExpensesByGroup(groupId);

      double groupTotal = 0;
      double myTotal = 0;
      final expenseIds = <String>[];

      for (final e in expensesRaw) {
        final amt =
            ((e['converted_amount'] ?? e['total_amount']) as num).toDouble();
        groupTotal += amt;
        if ((e['paid_by'] as String?) == myId) myTotal += amt;
        expenseIds.add(e['expense_id'] as String);
      }

      // 3. Splits
      final splitsRaw = isDemo
          ? DemoDataController.instance.demoSplits
          : await ExpenseController.instance.getSplitsByExpenseIds(expenseIds);

      // 4. Payments
      final paymentsRaw = isDemo
          ? DemoDataController.instance.demoPayments
          : await _paymentController.getPaymentsByGroup(groupId);

      // ── Net balances: net[a][b] = how much a owes b ──────────────────────
      final net = <String, Map<String, double>>{};

      void addOwed(String debtor, String creditor, double amount) {
        if (debtor == creditor || amount == 0) return;
        net.putIfAbsent(debtor, () => {});
        net[debtor]![creditor] = (net[debtor]![creditor] ?? 0) + amount;
      }

      for (final s in splitsRaw) {
        final debtor = s['debtor_id'] as String?;
        final creditor = s['creditor_id'] as String?;
        final amt = (s['converted_amt_owed'] as num?)?.toDouble() ?? 0;
        if (debtor == null || creditor == null) continue;
        addOwed(debtor, creditor, amt);
      }

      for (final p in paymentsRaw) {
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
            debtorStatus: statusMap[debtorId] ?? 'left',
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
      debugPrint('[GroupHomeController] loadBalances error: $e');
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
    final roundedAmount = expenseRound2(amount);
    await _paymentController.createPayment({
      'payment_id': _uuid.v4(),
      'from_member_id': debt.debtorId,
      'to_member_id': debt.creditorId,
      'group_id': groupId,
      'description': 'Settlement',
      'ori_amount': roundedAmount,
      'converted_amount': roundedAmount,
      'currency': currency,
      'exchange_rate': 1.0,
      'payment_date': DateTime.now().toUtc().toIso8601String(),
    });
  }

  // ── sendDebtReminder ─────────────────────────────────────────────────────
  //
  // Server-side lookup is required here — pullMembers() deliberately nulls
  // out every member's user_id except the current user's (see
  // GroupRepository), so the debtor's email can never be resolved locally.
  // The edge function does that lookup itself with the service role key,
  // sends via EmailJS's REST API, and independently re-checks that the
  // caller is really the creditor before sending anything — the
  // amount/currency passed here are just what's shown in the email, not
  // trusted for authorization.
  //
  // Throws Exception(message) with an already user-facing message — either
  // the edge function's own error text, or a generic fallback — so callers
  // can show it directly in a SnackBar.

  Future<void> sendDebtReminder({
    required String groupId,
    required DebtEdge debt,
    required String currency,
  }) async {
    try {
      final res = await _client.functions.invoke(
        'send-debt-reminder',
        body: {
          'group_id': groupId,
          'debtor_member_id': debt.debtorId,
          'creditor_member_id': debt.creditorId,
          'amount': debt.amount,
          'currency': currency,
        },
      );

      final data = res.data;
      if (data is! Map || data['success'] != true) {
        throw Exception(_reminderErrorFrom(data) ??
            'Could not send reminder. Please try again.');
      }
    } on FunctionException catch (e) {
      throw Exception(_reminderErrorFrom(e.details) ??
          'Could not send reminder. Please try again.');
    }
  }

  String? _reminderErrorFrom(dynamic body) {
    if (body is Map && body['error'] is String) return body['error'] as String;
    return null;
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

  void dispose() {
    loading.dispose();
    error.dispose();
    debts.dispose();
    memberMap.dispose();
    myMemberId.dispose();
    myExpenses.dispose();
    groupExpenses.dispose();
    iAmOwed.dispose();
    iOwe.dispose();
  }
}
