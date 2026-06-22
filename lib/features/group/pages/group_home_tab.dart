import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';
import 'expense_form_widgets.dart' show kExpenseMonths, expenseRound2;
import 'payment_form_template.dart' show PaymentEditSeed, PaymentFormTemplate;

// ─────────────────────────────────────────────────────────────────────────────
// GroupHomeTab
//
// Shows:
//   1. Two top metrics — how much the current user is owed, and how much
//      the current user owes — derived from a simplified group debt graph.
//   2. A simplified "who owes who" list for the whole group (not just the
//      current user), tapping into a detail sheet to request or settle.
//
// Payment history has moved to GroupActivityTab.
//
// Debt simplification: every `split` row says debtor owes creditor an
// amount; every `payment` row reduces what `from` owes `to`. These are
// netted per ordered pair, collapsed to a single net balance per member,
// then resolved with a standard greedy "largest debtor pays largest
// creditor" pass — the same approach Splitwise-style apps use to minimise
// the number of transactions shown.
// ─────────────────────────────────────────────────────────────────────────────

class GroupHomeTab extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String baseCurrency;
  final double bottomPadding;

  const GroupHomeTab({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.baseCurrency,
    required this.bottomPadding,
  });

  @override
  State<GroupHomeTab> createState() => GroupHomeTabState();
}

class GroupHomeTabState extends State<GroupHomeTab> {
  final _client = Supabase.instance.client;
  final _uuid = const Uuid();

  bool _loading = true;
  String? _error;

  // member_id → display_name
  Map<String, String> _memberMap = {};
  String? _myMemberId;

  List<_DebtEdge> _debts = [];

  double _myExpenses = 0;
  double _groupExpenses = 0;

  double _iAmOwed = 0;
  double _iOwe = 0;

  String get _userId => _client.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> reload() => _load();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // ── Members ───────────────────────────────────────────────────────────
      final membersRaw = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', widget.groupId);

      final memberMap = <String, String>{};
      String? myMemberId;
      for (final m in membersRaw as List) {
        final mid = m['member_id'] as String;
        memberMap[mid] = (m['display_name'] as String?) ?? 'Unknown';
        if ((m['user_id'] as String?) == _userId) myMemberId = mid;
      }

      // ── Expense IDs for this group, then splits scoped to those ────────────
      // (Two-step lookup rather than an embedded-resource filter, since the
      // group's RLS policies on `split` aren't visible here and a nested
      // `expense.group_id` filter could behave unpredictably against them.)
      final expenseIdsRaw = await _client
          .from('expense')
          .select('expense_id, converted_amount, total_amount, paid_by')
          .eq('group_id', widget.groupId);
      // ── Expense metrics ───────────────────────────────────────────────────
      double groupTotal = 0;
      double myTotal = 0;
      for (final e in expenseIdsRaw as List) {
        final amt =
            ((e['converted_amount'] ?? e['total_amount']) as num).toDouble();
        groupTotal += amt;
        if ((e['paid_by'] as String?) == myMemberId) myTotal += amt;
      }

      final expenseIds = List<Map<String, dynamic>>.from(expenseIdsRaw)
          .map((e) => e['expense_id'] as String)
          .toList();

      final splitsRaw = expenseIds.isEmpty
          ? <dynamic>[]
          : await _client
              .from('split')
              .select('debtor_id, creditor_id, converted_amt_owed')
              .inFilter('expense_id', expenseIds);

      // ── Payments (for balance netting only — history lives in Activity tab)
      final paymentsRaw = await _client
          .from('payment')
          .select('payment_id, from_member_id, to_member_id, converted_amount')
          .eq('group_id', widget.groupId);

      // ── Net balances: net[a][b] = how much a owes b (can be negative) ──────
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
        final convertedAmt = (p['converted_amount'] as num?)?.toDouble() ?? 0;
        // A payment from→to reduces what `from` owes `to`.
        addOwed(from, to, -convertedAmt);
      }

      // Collapse a→b and b→a into one direction per pair.
      final pairNet = <String, double>{}; // key "a|b" → a owes b (>=0)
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

      // Per-member net position: positive = is owed overall, negative = owes overall
      final netPosition = <String, double>{};
      pairNet.forEach((key, amount) {
        final parts = key.split('|');
        final debtor = parts[0];
        final creditor = parts[1];
        netPosition[debtor] = (netPosition[debtor] ?? 0) - amount;
        netPosition[creditor] = (netPosition[creditor] ?? 0) + amount;
      });

      // ── Simplify debts: greedy largest-debtor-pays-largest-creditor ────────
      final debtors = <MapEntry<String, double>>[];
      final creditors = <MapEntry<String, double>>[];
      netPosition.forEach((member, pos) {
        if (pos < -0.005) debtors.add(MapEntry(member, -pos));
        if (pos > 0.005) creditors.add(MapEntry(member, pos));
      });
      debtors.sort((a, b) => b.value.compareTo(a.value));
      creditors.sort((a, b) => b.value.compareTo(a.value));

      final mutableDebtors = debtors.map((e) => [e.key, e.value]).toList();
      final mutableCreditors = creditors.map((e) => [e.key, e.value]).toList();

      final simplifiedDebts = <_DebtEdge>[];
      int di = 0, ci = 0;
      while (di < mutableDebtors.length && ci < mutableCreditors.length) {
        final debtorId = mutableDebtors[di][0] as String;
        final creditorId = mutableCreditors[ci][0] as String;
        final debtAmt = mutableDebtors[di][1] as double;
        final credAmt = mutableCreditors[ci][1] as double;
        final settle = debtAmt < credAmt ? debtAmt : credAmt;

        if (settle > 0.005) {
          simplifiedDebts.add(_DebtEdge(
            debtorId: debtorId,
            creditorId: creditorId,
            debtorName: memberMap[debtorId] ?? 'Unknown',
            creditorName: memberMap[creditorId] ?? 'Unknown',
            amount: expenseRound2(settle),
          ));
        }

        mutableDebtors[di][1] = debtAmt - settle;
        mutableCreditors[ci][1] = credAmt - settle;
        if ((mutableDebtors[di][1] as double) <= 0.005) di++;
        if ((mutableCreditors[ci][1] as double) <= 0.005) ci++;
      }

      // Sort: edges involving me first, then by amount descending.
      simplifiedDebts.sort((a, b) {
        final aMine = a.debtorId == myMemberId || a.creditorId == myMemberId;
        final bMine = b.debtorId == myMemberId || b.creditorId == myMemberId;
        if (aMine != bMine) return aMine ? -1 : 1;
        return b.amount.compareTo(a.amount);
      });

      final iAmOwed = myMemberId == null
          ? 0.0
          : simplifiedDebts
              .where((d) => d.creditorId == myMemberId)
              .fold(0.0, (sum, d) => sum + d.amount);
      final iOwe = myMemberId == null
          ? 0.0
          : simplifiedDebts
              .where((d) => d.debtorId == myMemberId)
              .fold(0.0, (sum, d) => sum + d.amount);

      if (mounted) {
        setState(() {
          _memberMap = memberMap;
          _myMemberId = myMemberId;
          _myExpenses = myTotal;
          _groupExpenses = groupTotal;
          _debts = simplifiedDebts;
          _iAmOwed = iAmOwed;
          _iOwe = iOwe;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load balances.';
          _loading = false;
        });
      }
    }
  }

  void _openDebtDetail(_DebtEdge debt) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DebtDetailSheet(
        debt: debt,
        baseCurrency: widget.baseCurrency,
        myMemberId: _myMemberId,
        onSettled: _recordPayment,
      ),
    );
  }

  Future<void> _recordPayment(_DebtEdge debt, double amount) async {
    try {
      await _client.from('payment').insert({
        'payment_id': _uuid.v4(),
        'from_member_id': debt.debtorId,
        'to_member_id': debt.creditorId,
        'group_id': widget.groupId,
        'description': 'Settlement',
        'ori_amount': expenseRound2(amount),
        'currency': widget.baseCurrency,
        'converted_amount': expenseRound2(amount),
        'exchange_rate': 1.0,
      });
      if (mounted) {
        Navigator.pop(context);
        await _load();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment recorded')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Something went wrong. Please try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _load,
      child: CustomScrollView(
        slivers: [
          // ── App bar ────────────────────────────────────────────────────────
          SliverAppBar(
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            pinned: true,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded,
                  color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            title: Row(
              children: [
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    widget.groupName,
                    style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),

          if (_loading)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(
                    color: AppColors.primary, strokeWidth: 2),
              ),
            )
          else if (_error != null)
            SliverFillRemaining(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off_rounded,
                        color: AppColors.textHint, size: 32),
                    const SizedBox(height: 12),
                    Text(_error!,
                        style: const TextStyle(
                            color: AppColors.textSecondary, fontSize: 13)),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Try again',
                          style: TextStyle(color: AppColors.primary)),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            // ── Expense Metrics ───────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: _MetricCard(
                        label: 'My Expenses',
                        amount: _myExpenses,
                        currency: widget.baseCurrency,
                        icon: Icons.person_rounded,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MetricCard(
                        label: 'Group Total',
                        amount: _groupExpenses,
                        currency: widget.baseCurrency,
                        icon: Icons.group_rounded,
                        color: AppColors.charcoal,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Metrics ──────────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: _BalanceMetricCard(
                        label: "You're Owed",
                        amount: _iAmOwed,
                        currency: widget.baseCurrency,
                        icon: Icons.call_received_rounded,
                        color: AppColors.success,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _BalanceMetricCard(
                        label: 'You Owe',
                        amount: _iOwe,
                        currency: widget.baseCurrency,
                        icon: Icons.call_made_rounded,
                        color: AppColors.error,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Debts section ────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
                child: Text(
                  'Balances',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                      letterSpacing: 0.3),
                ),
              ),
            ),

            if (_debts.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(
                      bottom: widget.bottomPadding + 24, top: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.08),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check_circle_rounded,
                            color: AppColors.success, size: 26),
                      ),
                      const SizedBox(height: 14),
                      const Text('All settled up',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary)),
                      const SizedBox(height: 6),
                      const Text('No outstanding balances in this group.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 13, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding:
                    EdgeInsets.fromLTRB(20, 0, 20, widget.bottomPadding + 16),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) {
                      final debt = _debts[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _DebtTile(
                          debt: debt,
                          baseCurrency: widget.baseCurrency,
                          myMemberId: _myMemberId,
                          onTap: () => _openDebtDetail(debt),
                        ),
                      );
                    },
                    childCount: _debts.length,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Data models
// ─────────────────────────────────────────────────────────────────────────────

class _DebtEdge {
  final String debtorId;
  final String creditorId;
  final String debtorName;
  final String creditorName;
  final double amount;

  const _DebtEdge({
    required this.debtorId,
    required this.creditorId,
    required this.debtorName,
    required this.creditorName,
    required this.amount,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// Expense metric card (My Expenses / Group Total)
// ─────────────────────────────────────────────────────────────────────────────

class _MetricCard extends StatelessWidget {
  final String label;
  final double amount;
  final String currency;
  final IconData icon;
  final Color color;

  const _MetricCard({
    required this.label,
    required this.amount,
    required this.currency,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 14, color: color),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '$currency ${amount.toStringAsFixed(2)}',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Balance metric card (You're Owed / You Owe)
// ─────────────────────────────────────────────────────────────────────────────

class _BalanceMetricCard extends StatelessWidget {
  final String label;
  final double amount;
  final String currency;
  final IconData icon;
  final Color color;

  const _BalanceMetricCard({
    required this.label,
    required this.amount,
    required this.currency,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 14, color: color),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '$currency ${amount.toStringAsFixed(2)}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: amount > 0.005 ? color : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Debt tile (group balances list)
// ─────────────────────────────────────────────────────────────────────────────

class _DebtTile extends StatelessWidget {
  final _DebtEdge debt;
  final String baseCurrency;
  final String? myMemberId;
  final VoidCallback onTap;

  const _DebtTile({
    required this.debt,
    required this.baseCurrency,
    required this.myMemberId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final iAmDebtor = debt.debtorId == myMemberId;
    final iAmCreditor = debt.creditorId == myMemberId;
    final accent = iAmCreditor
        ? AppColors.success
        : (iAmDebtor ? AppColors.error : AppColors.charcoal);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border, width: 0.8),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.swap_horiz_rounded, color: accent, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          iAmDebtor ? 'You' : debt.debtorName,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(Icons.arrow_forward_rounded,
                            size: 12, color: AppColors.textHint),
                      ),
                      Flexible(
                        child: Text(
                          iAmCreditor ? 'You' : debt.creditorName,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    iAmDebtor
                        ? 'You owe ${debt.creditorName}'
                        : iAmCreditor
                            ? '${debt.debtorName} owes you'
                            : 'Owes ${debt.creditorName}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            Text(
              '$baseCurrency ${debt.amount.toStringAsFixed(2)}',
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: accent),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded,
                color: AppColors.textHint, size: 18),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Debt Detail Sheet — request or settle a single balance
// ─────────────────────────────────────────────────────────────────────────────

class _DebtDetailSheet extends StatefulWidget {
  final _DebtEdge debt;
  final String baseCurrency;
  final String? myMemberId;
  final Future<void> Function(_DebtEdge debt, double amount) onSettled;

  const _DebtDetailSheet({
    required this.debt,
    required this.baseCurrency,
    required this.myMemberId,
    required this.onSettled,
  });

  @override
  State<_DebtDetailSheet> createState() => _DebtDetailSheetState();
}

class _DebtDetailSheetState extends State<_DebtDetailSheet> {
  bool _submitting = false;

  bool get _iAmCreditor => widget.debt.creditorId == widget.myMemberId;

  Future<void> _confirmAndSettle() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Mark as Paid',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary)),
        content: Text(
          '${widget.debt.debtorName} → ${widget.debt.creditorName} for '
          '${widget.baseCurrency} ${widget.debt.amount.toStringAsFixed(2)} '
          'will be recorded as settled. This adds a payment record and '
          'updates the balance.',
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm',
                style: TextStyle(
                    color: AppColors.success, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    await widget.onSettled(widget.debt, widget.debt.amount);
    if (mounted) setState(() => _submitting = false);
  }

  void _requestPayment() {
    final debt = widget.debt;
    final message = 'Hi ${debt.debtorName}, just a reminder — you owe me '
        '${widget.baseCurrency} ${debt.amount.toStringAsFixed(2)} on '
        'Kongsi-Lah. Could you settle up when you get a chance?';
    Clipboard.setData(ClipboardData(text: message));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reminder message copied to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.of(context).padding.bottom;
    final debt = widget.debt;
    const orange = Color(0xFFE08A2C);
    const blue = Colors.blue;

    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 12 + safeBottom),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.surfaceVariant,
                        border: Border.all(color: AppColors.border, width: 1),
                      ),
                      child: const Icon(Icons.close_rounded,
                          size: 16, color: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: orange.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: orange.withValues(alpha: 0.30)),
                ),
                child: Column(
                  children: [
                    Text(
                      '${debt.debtorName} need to pay ${debt.creditorName}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: orange.withValues(alpha: 0.92)),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${widget.baseCurrency} ${debt.amount.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  if (_iAmCreditor) ...[
                    Expanded(
                      child: _PillActionButton(
                        onPressed: _submitting ? null : _requestPayment,
                        color: blue,
                        icon: Icons.notifications_active_rounded,
                        label: 'Request',
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: _PillActionButton(
                      onPressed: _submitting ? null : _confirmAndSettle,
                      color: AppColors.success,
                      icon: Icons.check_circle_rounded,
                      label: 'Mark as Paid',
                      loading: _submitting,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pill action button — light background + border, matching ExpenseErrorBanner's
// visual language (color.withValues(alpha: 0.08) fill, 0.25 alpha border).
// ─────────────────────────────────────────────────────────────────────────────

class _PillActionButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Color color;
  final IconData icon;
  final String label;
  final bool loading;

  const _PillActionButton({
    required this.onPressed,
    required this.color,
    required this.icon,
    required this.label,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: color)),
          ],
        ),
      ),
    );
  }
}
