import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/currency_api.dart';
import 'expense_sheet.dart';
import 'expense_detail_page.dart';
import '../widgets/expense_form_widgets.dart';
import 'payment_detail_page.dart' show PaymentDetailPage, PaymentDetailArgs;

// ─────────────────────────────────────────────────────────────────────────────
// Filter enum
// ─────────────────────────────────────────────────────────────────────────────

enum _ActivityFilter { all, expenses, payments }

// ─────────────────────────────────────────────────────────────────────────────
// GroupActivityTab
// ─────────────────────────────────────────────────────────────────────────────

class GroupActivityTab extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String baseCurrency;
  final double bottomPadding;
  final VoidCallback? onAdd;
  final VoidCallback? onDataChanged;

  const GroupActivityTab({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.baseCurrency,
    required this.bottomPadding,
    this.onAdd,
    this.onDataChanged,
  });

  @override
  State<GroupActivityTab> createState() => GroupActivityTabState();
}

class GroupActivityTabState extends State<GroupActivityTab> {
  final _client = Supabase.instance.client;

  bool _loading = true;
  String? _error;

  List<_FeedItem> _feed = [];

  // member_id → display_name (needed for detail/edit sheets)
  Map<String, String> _memberMap = {};
  // member_id → user_id
  Map<String, String> _memberUserMap = {};
  String? _myMemberId;

  _ActivityFilter _activeFilter = _ActivityFilter.all;

  String get _userId => _client.auth.currentUser?.id ?? '';

  List<_FeedItem> get _filteredFeed {
    switch (_activeFilter) {
      case _ActivityFilter.expenses:
        return _feed.where((i) => i.isExpense).toList();
      case _ActivityFilter.payments:
        return _feed.where((i) => !i.isExpense).toList();
      case _ActivityFilter.all:
        return _feed;
    }
  }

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
      final memberUserMap = <String, String>{};
      String? myMemberId;
      for (final m in membersRaw as List) {
        final mid = m['member_id'] as String;
        memberMap[mid] = (m['display_name'] as String?) ?? 'Unknown';
        if (m['user_id'] != null) memberUserMap[mid] = m['user_id'] as String;
        if ((m['user_id'] as String?) == _userId) myMemberId = mid;
      }

      // ── Expenses ──────────────────────────────────────────────────────────
      final expensesRaw = await _client
          .from('expense')
          .select(
              'expense_id, date, description, category, total_amount, converted_amount, currency, paid_by, split_method, exchange_rate, income_tax_category, income_tax_member_id, discount, rounding')
          .eq('group_id', widget.groupId)
          .order('date', ascending: false);

      // ── Payments ──────────────────────────────────────────────────────────
      final paymentsRaw = await _client
          .from('payment')
          .select(
              'payment_id, payment_date, description, ori_amount, converted_amount, currency, from_member_id, to_member_id, exchange_rate')
          .eq('group_id', widget.groupId)
          .order('payment_date', ascending: false);

      // ── Build feed ────────────────────────────────────────────────────────
      final items = <_FeedItem>[];

      for (final e in expensesRaw as List) {
        final convertedAmt =
            (e['converted_amount'] ?? e['total_amount']) as num;
        items.add(_FeedItem.expense(
          id: e['expense_id'] as String,
          date: DateTime.tryParse(e['date'] as String? ?? '') ?? DateTime.now(),
          description: e['description'] as String? ?? '',
          category: e['category'] as String? ?? 'General',
          amount: convertedAmt.toDouble(),
          currency: widget.baseCurrency,
          paidBy: memberMap[e['paid_by'] as String? ?? ''] ?? 'Unknown',
          paidById: e['paid_by'] as String? ?? '',
          rawCurrency: e['currency'] as String? ?? widget.baseCurrency,
          rawAmount: (e['total_amount'] as num).toDouble(),
          splitMethod: e['split_method'] as String? ?? 'equal',
          exchangeRate: (e['exchange_rate'] as num?)?.toDouble() ?? 1.0,
          incomeTaxCategory: e['income_tax_category'] as String?,
          incomeTaxMemberId: e['income_tax_member_id'] as String?,
          discount: (e['discount'] as num?)?.toDouble() ?? 0.0,
          rounding: (e['rounding'] as num?)?.toDouble() ?? 0.0,
        ));
      }

      for (final p in paymentsRaw as List) {
        final convertedAmt = (p['converted_amount'] ?? p['ori_amount']) as num;
        items.add(_FeedItem.payment(
          id: p['payment_id'] as String,
          date: DateTime.tryParse(p['payment_date'] as String? ?? '') ??
              DateTime.now(),
          description: p['description'] as String? ?? '',
          amount: convertedAmt.toDouble(),
          oriAmount: (p['ori_amount'] as num).toDouble(),
          currency: widget.baseCurrency,
          oriCurrency: p['currency'] as String? ?? widget.baseCurrency,
          exchangeRate: (p['exchange_rate'] as num?)?.toDouble() ?? 1.0,
          from: memberMap[p['from_member_id'] as String? ?? ''] ?? 'Unknown',
          fromId: p['from_member_id'] as String? ?? '',
          to: memberMap[p['to_member_id'] as String? ?? ''] ?? 'Unknown',
          toId: p['to_member_id'] as String? ?? '',
        ));
      }

      items.sort((a, b) => b.date.compareTo(a.date));

      if (mounted) {
        setState(() {
          _memberMap = memberMap;
          _memberUserMap = memberUserMap;
          _myMemberId = myMemberId;
          _feed = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load activity.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _openExpenseDetail(_FeedItem item) async {
    final args = ExpenseDetailArgs(
      id: item.id,
      date: item.date,
      description: item.description,
      category: item.category,
      amount: item.amount,
      currency: item.currency,
      paidBy: item.paidBy,
      paidById: item.paidById,
      rawCurrency: item.rawCurrency,
      rawAmount: item.rawAmount,
      splitMethod: item.splitMethod,
      exchangeRate: item.exchangeRate,
      incomeTaxCategory: item.incomeTaxCategory,
      incomeTaxMemberId: item.incomeTaxMemberId,
      discount: item.discount,
      rounding: item.rounding,
    );

    // Track whether any mutation happened while inside the detail page.
    // onUpdated/onDeleted fire immediately (so home+analysis refresh in bg),
    // but we defer reloading the activity list until the user is back here.
    bool _changed = false;

    final result = await Navigator.push<dynamic>(
      context,
      MaterialPageRoute(
        builder: (_) => ExpenseDetailPage(
          item: args,
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          memberMap: _memberMap,
          onUpdated: () {
            _changed = true;
            widget.onDataChanged?.call(); // refresh home + analysis in bg
          },
          onDeleted: () {
            _changed = true;
            widget.onDataChanged?.call();
          },
        ),
      ),
    );

    // User is back — now reload activity list if anything changed
    if (_changed && mounted) await _load();

    // If the detail page returned an ExpenseEditRequest, push the edit page.
    if (result is ExpenseEditRequest && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AddExpensePage(
            groupId: widget.groupId,
            baseCurrency: widget.baseCurrency,
            entryType: 'manual',
            onSaved: () => widget.onDataChanged?.call(),
            editSeed: (result as ExpenseEditRequest).seed,
          ),
        ),
      );
      // Reload activity after returning from edit page too
      if (mounted) await _load();
    }
  }

  Future<void> _openPaymentDetail(_FeedItem item) async {
    final args = PaymentDetailArgs(
      id: item.id,
      fromMemberId: item.fromId,
      toMemberId: item.toId,
      description: item.description.isEmpty ? null : item.description,
      rawAmount: item.oriAmount,
      rawCurrency: item.oriCurrency,
      convertedAmount: item.amount,
      exchangeRate: item.exchangeRate,
      date: item.date,
    );

    bool _changed = false;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentDetailPage(
          item: args,
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          memberMap: _memberMap,
          onUpdated: () {
            _changed = true;
            widget.onDataChanged?.call();
          },
          onDeleted: () {
            _changed = true;
            widget.onDataChanged?.call();
          },
        ),
      ),
    );
    if (_changed && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator(
          color: AppColors.primary,
          backgroundColor: AppColors.surface,
          onRefresh: _load,
          child: CustomScrollView(
            slivers: [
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
                // ── Segmented control ─────────────────────────────────────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: _ActivitySegmentedControl(
                      selected: _activeFilter,
                      onChanged: (v) => setState(() => _activeFilter = v),
                    ),
                  ),
                ),

                // ── Feed ─────────────────────────────────────────────────────
                if (_filteredFeed.isEmpty)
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
                              color: AppColors.primary.withValues(alpha: 0.08),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.receipt_long_rounded,
                                color: AppColors.primary, size: 26),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _activeFilter == _ActivityFilter.all
                                ? 'No activity yet'
                                : _activeFilter == _ActivityFilter.expenses
                                    ? 'No expenses yet'
                                    : 'No payments yet',
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _activeFilter == _ActivityFilter.all
                                ? 'Add an expense or payment to get started.'
                                : _activeFilter == _ActivityFilter.expenses
                                    ? 'No expenses recorded for this group.'
                                    : 'No payments recorded for this group.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 13, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                        20, 20, 20, widget.bottomPadding + 16),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (_, i) {
                          final filtered = _filteredFeed;
                          final item = filtered[i];
                          final showDateHeader = i == 0 ||
                              !_sameDay(filtered[i - 1].date, item.date);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (showDateHeader) ...[
                                if (i != 0) const SizedBox(height: 6),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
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
                              GestureDetector(
                                onTap: item.isExpense
                                    ? () => _openExpenseDetail(item)
                                    : () => _openPaymentDetail(item),
                                child: item.isExpense
                                    ? _ExpenseCard(item: item)
                                    : _PaymentCard(item: item),
                              ),
                              const SizedBox(height: 6),
                            ],
                          );
                        },
                        childCount: _filteredFeed.length,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (widget.onAdd != null)
          Positioned(
            right: 20,
            bottom: 16 + 62 + 12 + MediaQuery.of(context).padding.bottom,
            child: _AddButton(onTap: widget.onAdd!),
          ),
      ],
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
    return '${d.day.toString().padLeft(2, '0')} ${kExpenseMonths[d.month - 1]} ${d.year}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Data model
// ─────────────────────────────────────────────────────────────────────────────

class _FeedItem {
  final String id;
  final DateTime date;
  final bool isExpense;

  // expense fields
  final String description;
  final String category;
  final double amount;
  final String currency;
  final String paidBy;
  final String paidById;
  final String rawCurrency;
  final double rawAmount;
  final String splitMethod;
  final double exchangeRate;
  final String? incomeTaxCategory;
  final String? incomeTaxMemberId;
  final double discount;
  final double rounding;

  // payment fields
  final double oriAmount;
  final String oriCurrency;
  final String from;
  final String fromId;
  final String to;
  final String toId;

  _FeedItem.expense({
    required this.id,
    required this.date,
    required this.description,
    required this.category,
    required this.amount,
    required this.currency,
    required this.paidBy,
    required this.paidById,
    required this.rawCurrency,
    required this.rawAmount,
    required this.splitMethod,
    required this.exchangeRate,
    required this.incomeTaxCategory,
    required this.incomeTaxMemberId,
    this.discount = 0.0,
    this.rounding = 0.0,
  })  : isExpense = true,
        oriAmount = 0,
        oriCurrency = '',
        from = '',
        fromId = '',
        to = '',
        toId = '';

  _FeedItem.payment({
    required this.id,
    required this.date,
    required this.description,
    required this.amount,
    required this.oriAmount,
    required this.currency,
    required this.oriCurrency,
    required this.exchangeRate,
    required this.from,
    required this.fromId,
    required this.to,
    required this.toId,
  })  : isExpense = false,
        category = '',
        paidBy = '',
        paidById = '',
        rawCurrency = '',
        rawAmount = 0,
        splitMethod = '',
        incomeTaxCategory = null,
        incomeTaxMemberId = null,
        discount = 0.0,
        rounding = 0.0;
}

// ─────────────────────────────────────────────────────────────────────────────
// Custom segmented control — floating filled indicator on a muted track
// ─────────────────────────────────────────────────────────────────────────────

class _ActivitySegmentedControl extends StatelessWidget {
  final _ActivityFilter selected;
  final ValueChanged<_ActivityFilter> onChanged;

  const _ActivitySegmentedControl({
    required this.selected,
    required this.onChanged,
  });

  static const _filters = [
    _ActivityFilter.all,
    _ActivityFilter.expenses,
    _ActivityFilter.payments,
  ];

  static const _labels = ['All', 'Expenses', 'Payments'];

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _filters.indexOf(selected);

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const trackPadding = 4.0;
        final segmentWidth = (totalWidth - trackPadding * 2) / 3;

        return Container(
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0xFFE5E5E5),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.all(trackPadding),
          child: Stack(
            children: [
              // Animated filled indicator
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeInOut,
                left: selectedIndex * segmentWidth,
                top: 0,
                bottom: 0,
                width: segmentWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                ),
              ),
              // Labels row
              Row(
                children: List.generate(_filters.length, (i) {
                  final isSelected = i == selectedIndex;
                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(_filters[i]),
                      child: Center(
                        child: Text(
                          _labels[i],
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? Colors.white
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Feed cards
// ─────────────────────────────────────────────────────────────────────────────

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
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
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
                Text(
                    item.description.isNotEmpty
                        ? item.description
                        : item.category,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary),
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('Paid by ${item.paidBy}',
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textSecondary),
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 8),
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
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.textHint),
                ),
            ],
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded,
              size: 16, color: AppColors.textHint),
        ],
      ),
    );
  }

  IconData _categoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'food & beverages':
      case 'food':
      case 'dining':
      case 'restaurant':
        return Icons.restaurant_rounded;
      case 'transport & petrol':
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
      case 'groceries':
        return Icons.local_grocery_store_rounded;
      case 'utilities':
        return Icons.bolt_rounded;
      case 'medical & health':
        return Icons.local_hospital_rounded;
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
    final showConverted = item.oriCurrency != item.currency &&
        item.oriAmount > 0 &&
        item.oriAmount != item.amount;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.swap_horiz_rounded,
                color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                            fontSize: 12, color: AppColors.textSecondary)),
                  ),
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
                  '${item.oriCurrency} ${item.oriAmount.toStringAsFixed(2)}',
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.textHint),
                ),
            ],
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded,
              size: 16, color: AppColors.textHint),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Add Button
// ─────────────────────────────────────────────────────────────────────────────

class _AddButton extends StatelessWidget {
  final VoidCallback onTap;
  const _AddButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 12,
            spreadRadius: 0,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 4,
            spreadRadius: 0,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
        ),
      ),
    );
  }
}
