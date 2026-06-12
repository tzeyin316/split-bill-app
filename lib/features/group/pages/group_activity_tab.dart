import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';

class GroupActivityTab extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String groupEmoji;
  final String baseCurrency;
  final double bottomPadding;

  const GroupActivityTab({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.groupEmoji,
    required this.baseCurrency,
    required this.bottomPadding,
  });

  @override
  State<GroupActivityTab> createState() => GroupActivityTabState();
}

class GroupActivityTabState extends State<GroupActivityTab> {
  final _client = Supabase.instance.client;

  bool _loading = true;
  String? _error;

  double _myExpenses = 0;
  double _groupExpenses = 0;
  List<_FeedItem> _feed = [];

  String get _userId => _client.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> reload() => _load();

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      // ── Fetch member map for this group ──────────────────────────────
      final membersRaw = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', widget.groupId);

      final memberMap = <String, String>{}; // member_id → display_name
      String? myMemberId;
      for (final m in membersRaw as List) {
        final mid = m['member_id'] as String;
        memberMap[mid] = (m['display_name'] as String?) ?? 'Unknown';
        if ((m['user_id'] as String?) == _userId) myMemberId = mid;
      }

      // ── Fetch expenses ────────────────────────────────────────────────
      final expensesRaw = await _client
          .from('expense')
          .select('expense_id, date, category, total_amount, converted_amount, currency, paid_by, split_method')
          .eq('group_id', widget.groupId)
          .order('date', ascending: false);

      // ── Fetch payments ────────────────────────────────────────────────
      final paymentsRaw = await _client
          .from('payment')
          .select('payment_id, payment_date, description, amount, currency, from_user_id, to_user_id')
          .eq('group_id', widget.groupId)
          .order('payment_date', ascending: false);

      // ── Build feed items ──────────────────────────────────────────────
      final items = <_FeedItem>[];

      for (final e in expensesRaw as List) {
        final amount = (e['converted_amount'] ?? e['total_amount']) as num;
        items.add(_FeedItem.expense(
          id: e['expense_id'] as String,
          date: DateTime.tryParse(e['date'] as String? ?? '') ?? DateTime.now(),
          category: e['category'] as String? ?? 'General',
          amount: amount.toDouble(),
          currency: widget.baseCurrency,
          paidBy: memberMap[e['paid_by'] as String? ?? ''] ?? 'Unknown',
          rawCurrency: e['currency'] as String? ?? widget.baseCurrency,
          rawAmount: (e['total_amount'] as num).toDouble(),
        ));
      }

      for (final p in paymentsRaw as List) {
        final amount = (p['amount'] as num).toDouble();
        items.add(_FeedItem.payment(
          id: p['payment_id'] as String,
          date: DateTime.tryParse(
                  p['payment_date'] as String? ?? '') ??
              DateTime.now(),
          description: p['description'] as String? ?? 'Payment',
          amount: amount,
          currency: p['currency'] as String? ?? widget.baseCurrency,
          from: memberMap[p['from_user_id'] as String? ?? ''] ?? 'Unknown',
          to: memberMap[p['to_user_id'] as String? ?? ''] ?? 'Unknown',
        ));
      }

      // Sort all by date descending
      items.sort((a, b) => b.date.compareTo(a.date));

      // ── Compute metrics ───────────────────────────────────────────────
      double groupTotal = 0;
      double myTotal = 0;
      for (final e in expensesRaw) {
        final amt = ((e['converted_amount'] ?? e['total_amount']) as num)
            .toDouble();
        groupTotal += amt;
        if ((e['paid_by'] as String?) == myMemberId) myTotal += amt;
      }

      if (mounted) {
        setState(() {
          _myExpenses = myTotal;
          _groupExpenses = groupTotal;
          _feed = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _error = 'Could not load activity.'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _load,
      child: CustomScrollView(
        slivers: [
          // ── App bar with back + group name ──────────────────────────────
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
                Text(widget.groupEmoji,
                    style: const TextStyle(fontSize: 20)),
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
                    )
                  ],
                ),
              ),
            )
          else ...[
            // ── Metrics ───────────────────────────────────────────────────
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
                        iconColor: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MetricCard(
                        label: 'Group Expenses',
                        amount: _groupExpenses,
                        currency: widget.baseCurrency,
                        icon: Icons.group_rounded,
                        iconColor: AppColors.charcoal,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Section header ────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
                child: Text(
                  _feed.isEmpty ? '' : 'Recent Activity',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                      letterSpacing: 0.3),
                ),
              ),
            ),

            // ── Feed ──────────────────────────────────────────────────────
            if (_feed.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color:
                              AppColors.primary.withValues(alpha: 0.08),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.receipt_long_rounded,
                            color: AppColors.primary, size: 26),
                      ),
                      const SizedBox(height: 14),
                      const Text('No activity yet',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary)),
                      const SizedBox(height: 6),
                      const Text('Add an expense or payment to get started.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary)),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                    20, 0, 20, widget.bottomPadding + 16),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) {
                      final item = _feed[i];
                      final showDateHeader = i == 0 ||
                          !_sameDay(_feed[i - 1].date, item.date);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showDateHeader) ...[
                            if (i != 0) const SizedBox(height: 16),
                            Padding(
                              padding:
                                  const EdgeInsets.only(bottom: 8),
                              child: Text(
                                _formatDateHeader(item.date),
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textHint,
                                    letterSpacing: 0.3),
                              ),
                            ),
                          ],
                          item.isExpense
                              ? _ExpenseCard(item: item)
                              : _PaymentCard(item: item),
                          const SizedBox(height: 10),
                        ],
                      );
                    },
                    childCount: _feed.length,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _formatDateHeader(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(d.year, d.month, d.day);
    if (date == today) return 'Today';
    if (date == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return '${_kMonths[d.month - 1]} ${d.day}, ${d.year}';
  }
}

const _kMonths = [
  'Jan','Feb','Mar','Apr','May','Jun',
  'Jul','Aug','Sep','Oct','Nov','Dec'
];

// ── Data model ────────────────────────────────────────────────────────────────

class _FeedItem {
  final String id;
  final DateTime date;
  final bool isExpense;
  // expense fields
  final String category;
  final double amount;
  final String currency;
  final String paidBy;
  final String rawCurrency;
  final double rawAmount;
  // payment fields
  final String description;
  final String from;
  final String to;

  _FeedItem.expense({
    required this.id,
    required this.date,
    required this.category,
    required this.amount,
    required this.currency,
    required this.paidBy,
    required this.rawCurrency,
    required this.rawAmount,
  })  : isExpense = true,
        description = '',
        from = '',
        to = '';

  _FeedItem.payment({
    required this.id,
    required this.date,
    required this.description,
    required this.amount,
    required this.currency,
    required this.from,
    required this.to,
  })  : isExpense = false,
        category = '',
        paidBy = '',
        rawCurrency = '',
        rawAmount = 0;
}

// ── Metric card ───────────────────────────────────────────────────────────────

class _MetricCard extends StatelessWidget {
  final String label;
  final double amount;
  final String currency;
  final IconData icon;
  final Color iconColor;

  const _MetricCard({
    required this.label,
    required this.amount,
    required this.currency,
    required this.icon,
    required this.iconColor,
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
                  color: iconColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 14, color: iconColor),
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

// ── Feed cards ────────────────────────────────────────────────────────────────

class _ExpenseCard extends StatelessWidget {
  final _FeedItem item;
  const _ExpenseCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final showConverted =
        item.rawCurrency != item.currency && item.rawAmount != item.amount;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Row(
        children: [
          // Category icon
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_categoryIcon(item.category),
                color: AppColors.primary, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.category,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text('Paid by ${item.paidBy}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${item.currency} ${item.amount.toStringAsFixed(2)}',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary),
              ),
              if (showConverted)
                Text(
                  '${item.rawCurrency} ${item.rawAmount.toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textHint),
                ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _categoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'food':
      case 'dining':
      case 'restaurant':
        return Icons.restaurant_rounded;
      case 'transport':
      case 'travel':
        return Icons.directions_car_rounded;
      case 'accommodation':
      case 'hotel':
        return Icons.hotel_rounded;
      case 'entertainment':
        return Icons.movie_rounded;
      case 'shopping':
        return Icons.shopping_bag_rounded;
      case 'utilities':
        return Icons.bolt_rounded;
      default:
        return Icons.receipt_rounded;
    }
  }
}

class _PaymentCard extends StatelessWidget {
  final _FeedItem item;
  const _PaymentCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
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
              color: AppColors.success.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.swap_horiz_rounded,
                color: AppColors.success, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Debtor → Creditor
                Row(
                  children: [
                    Text(item.from,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary)),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.arrow_forward_rounded,
                          size: 12, color: AppColors.textHint),
                    ),
                    Text(item.to,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary)),
                  ],
                ),
                if (item.description.isNotEmpty &&
                    item.description != 'Payment')
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(item.description,
                        style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary)),
                  ),
              ],
            ),
          ),
          Text(
            '${item.currency} ${item.amount.toStringAsFixed(2)}',
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.success),
          ),
        ],
      ),
    );
  }
}
