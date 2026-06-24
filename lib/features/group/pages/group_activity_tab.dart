import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/currency_api.dart';
import 'add_expense_sheet.dart';
import 'expense_detail_page.dart';
import 'expense_form_widgets.dart';
import 'payment_form_template.dart' show PaymentEditSeed, PaymentFormTemplate;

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

  const GroupActivityTab({
    super.key,
    required this.groupId,
    required this.groupName,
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

  String get _sectionHeader {
    switch (_activeFilter) {
      case _ActivityFilter.expenses:
        return _feed.any((i) => i.isExpense) ? 'Expenses' : '';
      case _ActivityFilter.payments:
        return _feed.any((i) => !i.isExpense) ? 'Payments' : '';
      case _ActivityFilter.all:
        return _feed.isEmpty ? '' : 'Activity';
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

    final result = await Navigator.push<dynamic>(
      context,
      MaterialPageRoute(
        builder: (_) => ExpenseDetailPage(
          item: args,
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          memberMap: _memberMap,
          onUpdated: _load,
          onDeleted: _load,
        ),
      ),
    );

    // If the detail page returned an ExpenseEditRequest, push the edit page.
    if (result is ExpenseEditRequest && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AddExpensePage(
            groupId: widget.groupId,
            baseCurrency: widget.baseCurrency,
            entryType: 'manual',
            onSaved: _load,
            editSeed: (result as ExpenseEditRequest).seed,
          ),
        ),
      );
    }
  }

  void _openPaymentDetail(_FeedItem item) {
    // Build a _PaymentRecord-equivalent from the _FeedItem payment data.
    final record = _PaymentRecord(
      id: item.id,
      date: item.date,
      description: item.description,
      fromId: item.fromId,
      toId: item.toId,
      fromName: item.from,
      toName: item.to,
      amount: item.amount,
      oriAmount: item.oriAmount,
      oriCurrency: item.oriCurrency,
    );
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PaymentDetailSheet(
        payment: record,
        baseCurrency: widget.baseCurrency,
        groupId: widget.groupId,
        onMutated: _load,
      ),
    );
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
                    )
                  ],
                ),
              ),
            )
          else ...[
            // ── Filter chips ──────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterChip(
                        label: 'All',
                        selected: _activeFilter == _ActivityFilter.all,
                        onTap: () =>
                            setState(() => _activeFilter = _ActivityFilter.all),
                      ),
                      const SizedBox(width: 8),
                      _FilterChip(
                        label: 'Expenses',
                        selected: _activeFilter == _ActivityFilter.expenses,
                        onTap: () => setState(
                            () => _activeFilter = _ActivityFilter.expenses),
                      ),
                      const SizedBox(width: 8),
                      _FilterChip(
                        label: 'Payments',
                        selected: _activeFilter == _ActivityFilter.payments,
                        onTap: () => setState(
                            () => _activeFilter = _ActivityFilter.payments),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // ── Section header ────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
                child: Text(
                  _sectionHeader,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                      letterSpacing: 0.3),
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
                padding:
                    EdgeInsets.fromLTRB(20, 0, 20, widget.bottomPadding + 16),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) {
                      final filtered = _filteredFeed;
                      final item = filtered[i];
                      final showDateHeader =
                          i == 0 || !_sameDay(filtered[i - 1].date, item.date);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showDateHeader) ...[
                            if (i != 0) const SizedBox(height: 16),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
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
                          const SizedBox(height: 10),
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
    return '${kExpenseMonths[d.month - 1]} ${d.day}, ${d.year}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Filter chip
// ─────────────────────────────────────────────────────────────────────────────

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Expense Detail Sheet
// ─────────────────────────────────────────────────────────────────────────────

class _ExpenseDetailSheet extends StatefulWidget {
  final _FeedItem item;
  final String groupId;
  final String baseCurrency;
  final Map<String, String> memberMap;
  final VoidCallback onUpdated;
  final VoidCallback onDeleted;

  const _ExpenseDetailSheet({
    required this.item,
    required this.groupId,
    required this.baseCurrency,
    required this.memberMap,
    required this.onUpdated,
    required this.onDeleted,
  });

  @override
  State<_ExpenseDetailSheet> createState() => _ExpenseDetailSheetState();
}

class _ExpenseDetailSheetState extends State<_ExpenseDetailSheet> {
  final _client = Supabase.instance.client;

  bool _loadingDetail = true;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _taxes = [];
  List<Map<String, dynamic>> _splits = [];
  // item_id → list of {member_id, quantity_assigned} for "split by item" mode
  List<Map<String, dynamic>> _itemAssignments = [];
  String? _receiptOnlinePath;
  String? _receiptLocalPath;
  String? _receiptId;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    try {
      // Future.wait requires a homogeneous list type. Fetch the receipt
      // separately (it returns Map?  not List) to keep the parallel fetches
      // typed as Future<List<dynamic>>.
      final listResults = await Future.wait<List<dynamic>>([
        _client
            .from('item')
            .select('item_id, item_name, quantity, unit_price, converted_price')
            .eq('expense_id', widget.item.id),
        _client
            .from('tax')
            .select('tax_id, tax_name, tax_rate, tax_amount, converted_tax_amt')
            .eq('expense_id', widget.item.id),
        _client
            .from('split')
            .select('debtor_id, amount_owed, converted_amt_owed')
            .eq('expense_id', widget.item.id),
      ]);

      final receipt = await _client
          .from('receipt')
          .select('receipt_id, local_path, online_path')
          .eq('expense_id', widget.item.id)
          .maybeSingle();

      final items = List<Map<String, dynamic>>.from(listResults[0]);

      // Fetch item_assignment rows for all items belonging to this expense.
      // These are needed so edit mode can restore "split by item" assignments.
      List<Map<String, dynamic>> assignments = [];
      if (items.isNotEmpty) {
        final itemIds = items.map((i) => i['item_id'] as String).toList();
        final assignmentRows = await _client
            .from('item_assignment')
            .select('item_id, member_id, quantity_assigned')
            .inFilter('item_id', itemIds);
        assignments = List<Map<String, dynamic>>.from(assignmentRows as List);
      }

      if (mounted) {
        setState(() {
          _items = items;
          _taxes = List<Map<String, dynamic>>.from(listResults[1]);
          _splits = List<Map<String, dynamic>>.from(listResults[2]);
          _itemAssignments = assignments;
          _receiptOnlinePath =
              (receipt as Map<String, dynamic>?)?['online_path'] as String?;
          _receiptLocalPath =
              (receipt as Map<String, dynamic>?)?['local_path'] as String?;
          _receiptId =
              (receipt as Map<String, dynamic>?)?['receipt_id'] as String?;
          _loadingDetail = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Expense',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary)),
        content: const Text('This will permanently remove the expense.',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete',
                style: TextStyle(
                    color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await _client.from('split').delete().eq('expense_id', widget.item.id);
      await _client.from('item').delete().eq('expense_id', widget.item.id);
      await _client.from('tax').delete().eq('expense_id', widget.item.id);
      await _client.from('receipt').delete().eq('expense_id', widget.item.id);
      await _client.from('expense').delete().eq('expense_id', widget.item.id);

      if (mounted) {
        Navigator.pop(context);
        widget.onDeleted();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Expense deleted')),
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

  /// Builds an [ExpenseEditSeed] from the loaded detail data and pushes
  /// [AddExpensePage] in edit mode — reusing the full 3-step form UI.
  void _openEdit() {
    final item = widget.item;

    // Build a lookup: memberId → Map<itemId, qty> from the item_assignment rows
    final Map<String, Map<String, double>> assignmentByMember = {};
    for (final a in _itemAssignments) {
      final memberId = a['member_id'] as String;
      final itemId = a['item_id'] as String;
      final qty = (a['quantity_assigned'] as num).toDouble();
      assignmentByMember.putIfAbsent(memberId, () => {})[itemId] = qty;
    }

    // Map existing splits → SplitSeed (with item assignments restored)
    final splitSeeds = _splits.map((s) {
      final memberId = s['debtor_id'] as String;
      return SplitSeed(
        memberId: memberId,
        amountOwed: (s['amount_owed'] as num).toDouble(),
        itemAssignments: assignmentByMember[memberId] ?? const {},
      );
    }).toList();

    // Map existing items → ItemSeed
    final itemSeeds = _items
        .map((i) => ItemSeed(
              itemId: i['item_id'] as String,
              name: i['item_name'] as String? ?? '',
              quantity: (i['quantity'] as num).toDouble(),
              unitPrice: (i['unit_price'] as num).toDouble(),
            ))
        .toList();

    // Map existing taxes → TaxSeed
    final taxSeeds = _taxes
        .map((t) => TaxSeed(
              taxId: t['tax_id'] as String,
              name: t['tax_name'] as String? ?? '',
              rate: (t['tax_rate'] as num).toDouble(),
            ))
        .toList();

    final seed = ExpenseEditSeed(
      expenseId: item.id,
      description: item.description,
      date: item.date,
      category: item.category,
      currency: item.rawCurrency,
      exchangeRate: item.exchangeRate != 1.0 ? item.exchangeRate : null,
      useTotal: _items.isEmpty,
      totalAmount: _items.isEmpty ? item.rawAmount : null,
      items: itemSeeds,
      taxes: taxSeeds,
      discount: item.discount,
      rounding: item.rounding,
      paidByMemberId: item.paidById.isEmpty ? null : item.paidById,
      splitMethod: item.splitMethod,
      splits: splitSeeds,
      incomeTaxCategory: item.incomeTaxCategory,
      incomeTaxMemberId: item.incomeTaxMemberId,
      receiptLocalPath: _receiptLocalPath,
    );

    // Close detail sheet first, then push the shared AddExpensePage in edit mode
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddExpensePage(
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          entryType: 'manual',
          onSaved: widget.onUpdated,
          editSeed: seed,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.of(context).padding.bottom;
    final item = widget.item;
    final showConverted =
        item.rawCurrency != item.currency && item.rawAmount != item.amount;

    return Container(
      margin: EdgeInsets.fromLTRB(12, 60, 12, 12 + safeBottom),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Column(
            children: [
              // ── Header ────────────────────────────────────────────────────
              Container(
                color: AppColors.surface,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: const Icon(Icons.close_rounded,
                          color: AppColors.textSecondary, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.description.isNotEmpty
                            ? item.description
                            : item.category,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // Edit — pushes AddExpensePage in edit mode
                    IconButton(
                      onPressed: _loadingDetail ? null : _openEdit,
                      icon: const Icon(Icons.edit_rounded,
                          color: AppColors.primary, size: 20),
                      tooltip: 'Edit',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                    const SizedBox(width: 12),
                    // Delete
                    IconButton(
                      onPressed: _confirmDelete,
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: AppColors.error, size: 20),
                      tooltip: 'Delete',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              ),

              const Divider(height: 1, color: AppColors.border),

              // ── Body ──────────────────────────────────────────────────────
              Expanded(
                child: _loadingDetail
                    ? const Center(
                        child: CircularProgressIndicator(
                            color: AppColors.primary, strokeWidth: 2))
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Info rows
                            _DetailSection(
                              children: [
                                _DetailRow(
                                    label: 'Description',
                                    value: item.description.isNotEmpty
                                        ? item.description
                                        : '—'),
                                _DetailRow(
                                  label: 'Amount',
                                  value: showConverted
                                      ? '${item.currency} ${item.amount.toStringAsFixed(2)}  (${item.rawCurrency} ${item.rawAmount.toStringAsFixed(2)})'
                                      : '${item.currency} ${item.amount.toStringAsFixed(2)}',
                                ),
                                _DetailRow(
                                    label: 'Date',
                                    value: _formatFullDate(item.date)),
                                _DetailRow(
                                    label: 'Category', value: item.category),
                                _DetailRow(
                                    label: 'Paid by', value: item.paidBy),
                                _DetailRow(
                                    label: 'Split method',
                                    value: _splitLabel(item.splitMethod)),
                                if (item.rawCurrency != widget.baseCurrency)
                                  _DetailRow(
                                      label: 'Exchange rate',
                                      value:
                                          '1 ${item.rawCurrency} = ${item.exchangeRate.toStringAsFixed(4)} ${widget.baseCurrency}'),
                                if (item.incomeTaxCategory != null)
                                  _DetailRow(
                                      label: 'Tax relief',
                                      value: _taxReliefLabel(
                                          item.incomeTaxCategory!)),
                              ],
                            ),
                            const SizedBox(height: 20),

                            // Items
                            if (_items.isNotEmpty) ...[
                              _SectionLabel(label: 'Items'),
                              const SizedBox(height: 8),
                              _DetailSection(
                                children: _items
                                    .map((it) => _ItemDetailRow(
                                          name:
                                              it['item_name'] as String? ?? '',
                                          qty: it['quantity'] as int? ?? 1,
                                          unitPrice: (it['unit_price'] as num)
                                              .toDouble(),
                                          currency: item.rawCurrency,
                                          convertedPrice:
                                              it['converted_price'] != null
                                                  ? (it['converted_price']
                                                          as num)
                                                      .toDouble()
                                                  : null,
                                          baseCurrency: widget.baseCurrency,
                                          showConverted: showConverted,
                                        ))
                                    .toList(),
                              ),
                              const SizedBox(height: 20),
                            ],

                            // Taxes — always show original-currency tax_amount
                            if (_taxes.isNotEmpty) ...[
                              _SectionLabel(label: 'Taxes'),
                              const SizedBox(height: 8),
                              _DetailSection(
                                children: _taxes
                                    .map((t) => _DetailRow(
                                          label:
                                              '${t['tax_name']} (${(t['tax_rate'] as num).toStringAsFixed(1)}%)',
                                          value:
                                              '${item.rawCurrency} ${(t['tax_amount'] as num).toStringAsFixed(2)}',
                                        ))
                                    .toList(),
                              ),
                              const SizedBox(height: 20),
                            ],

                            // Splits — show both converted and raw when foreign currency
                            if (_splits.isNotEmpty) ...[
                              _SectionLabel(label: 'Split breakdown'),
                              const SizedBox(height: 8),
                              _DetailSection(
                                children: _splits
                                    .map((s) => _SplitDetailRow(
                                          name: widget.memberMap[
                                                  s['debtor_id'] as String?] ??
                                              'Unknown',
                                          convertedAmount: showConverted
                                              ? (s['converted_amt_owed'] as num)
                                                  .toDouble()
                                              : null,
                                          convertedCurrency: showConverted
                                              ? widget.baseCurrency
                                              : null,
                                          rawAmount: (s['amount_owed'] as num)
                                              .toDouble(),
                                          rawCurrency: item.rawCurrency,
                                        ))
                                    .toList(),
                              ),
                              const SizedBox(height: 20),
                            ],

                            // Receipt
                            if (_receiptLocalPath != null ||
                                _receiptOnlinePath != null) ...[
                              _SectionLabel(label: 'Receipt'),
                              const SizedBox(height: 8),
                              _ReceiptPreview(
                                localPath: _receiptLocalPath,
                                onlinePath: _receiptOnlinePath,
                                client: _client,
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatFullDate(DateTime d) {
    return '${kExpenseMonths[d.month - 1]} ${d.day}, ${d.year}';
  }

  String _splitLabel(String method) {
    switch (method) {
      case 'equal':
        return 'Split equally';
      case 'amount':
        return 'Split by amount';
      case 'item':
        return 'Split by item';
      default:
        return method;
    }
  }

  /// Resolves a stored tax relief code (e.g. "7.4") to its readable label
  /// (e.g. "7.4 – Equipment") via kTaxReliefEntries. Falls back to the raw
  /// code if it isn't found.
  String _taxReliefLabel(String code) {
    final entry = kTaxReliefEntries.where((e) => e.code == code).firstOrNull;
    return entry != null ? entry.label.trim() : code;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Payment Detail Sheet — view, edit, or delete a past payment
// ─────────────────────────────────────────────────────────────────────────────

class _PaymentDetailSheet extends StatefulWidget {
  final _PaymentRecord payment;
  final String baseCurrency;
  final String groupId;
  final Future<void> Function() onMutated;

  const _PaymentDetailSheet({
    required this.payment,
    required this.baseCurrency,
    required this.groupId,
    required this.onMutated,
  });

  @override
  State<_PaymentDetailSheet> createState() => _PaymentDetailSheetState();
}

class _PaymentDetailSheetState extends State<_PaymentDetailSheet> {
  bool _deleting = false;

  String _formatFullDate(DateTime d) =>
      '${kExpenseMonths[d.month - 1]} ${d.day}, ${d.year}';

  void _openEdit() {
    final p = widget.payment;
    Navigator.pop(context); // close detail sheet first
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditPaymentSheet(
        groupId: widget.groupId,
        baseCurrency: widget.baseCurrency,
        seed: PaymentEditSeed(
          paymentId: p.id,
          fromMemberId: p.fromId,
          toMemberId: p.toId,
          oriAmount: p.oriAmount,
          currency: p.oriCurrency,
          // exchange_rate not stored on _PaymentRecord; derive it
          exchangeRate: p.oriCurrency == widget.baseCurrency
              ? 1.0
              : (p.oriAmount > 0 ? p.amount / p.oriAmount : 1.0),
          paymentDate: p.date,
          description: p.description.isEmpty || p.description == 'Payment'
              ? null
              : p.description,
        ),
        onSaved: widget.onMutated,
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Delete Payment',
          style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary),
        ),
        content: Text(
          'Remove the payment of ${widget.baseCurrency} '
          '${widget.payment.amount.toStringAsFixed(2)} from '
          '${widget.payment.fromName} to ${widget.payment.toName}? '
          'This will restore the original balance.',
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
            child: const Text('Delete',
                style: TextStyle(
                    color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await Supabase.instance.client
          .from('payment')
          .delete()
          .eq('payment_id', widget.payment.id);
      if (mounted) {
        Navigator.pop(context);
        await widget.onMutated();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _deleting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Failed to delete payment. Please try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.of(context).padding.bottom;
    final p = widget.payment;
    final showConverted =
        p.oriCurrency != widget.baseCurrency && p.oriAmount != p.amount;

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
              // ── Header row: edit + delete icons on the right ──────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  // Edit
                  GestureDetector(
                    onTap: _deleting ? null : _openEdit,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.surfaceVariant,
                        border: Border.all(color: AppColors.border, width: 1),
                      ),
                      child: const Icon(Icons.edit_rounded,
                          size: 15, color: AppColors.textPrimary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Delete
                  GestureDetector(
                    onTap: _deleting ? null : _confirmDelete,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.error.withValues(alpha: 0.08),
                        border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.25),
                            width: 1),
                      ),
                      child: _deleting
                          ? const Padding(
                              padding: EdgeInsets.all(8),
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.5, color: AppColors.error),
                            )
                          : const Icon(Icons.delete_rounded,
                              size: 15, color: AppColors.error),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Close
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
              // ── Hero card ─────────────────────────────────────────────────
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: AppColors.success.withValues(alpha: 0.25)),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check_rounded,
                          color: AppColors.success, size: 18),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${p.fromName} paid ${p.toName}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.success),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${widget.baseCurrency} ${p.amount.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary),
                    ),
                    if (showConverted)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '${p.oriCurrency} ${p.oriAmount.toStringAsFixed(2)}',
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.textSecondary),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              // ── Detail rows ───────────────────────────────────────────────
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border, width: 0.8),
                ),
                child: Column(
                  children: [
                    _PaymentDetailRow(label: 'From', value: p.fromName),
                    const Divider(
                        height: 1,
                        indent: 14,
                        endIndent: 14,
                        color: AppColors.border),
                    _PaymentDetailRow(label: 'To', value: p.toName),
                    const Divider(
                        height: 1,
                        indent: 14,
                        endIndent: 14,
                        color: AppColors.border),
                    _PaymentDetailRow(
                        label: 'Date', value: _formatFullDate(p.date)),
                    if (p.description.isNotEmpty &&
                        p.description != 'Payment') ...[
                      const Divider(
                          height: 1,
                          indent: 14,
                          endIndent: 14,
                          color: AppColors.border),
                      _PaymentDetailRow(label: 'Note', value: p.description),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Edit Payment Sheet — inlined, pre-fills from PaymentEditSeed
// ─────────────────────────────────────────────────────────────────────────────

class _EditPaymentSheet extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final PaymentEditSeed seed;
  final Future<void> Function() onSaved;

  const _EditPaymentSheet({
    required this.groupId,
    required this.baseCurrency,
    required this.seed,
    required this.onSaved,
  });

  @override
  State<_EditPaymentSheet> createState() => _EditPaymentSheetState();
}

class _EditPaymentSheetState extends State<_EditPaymentSheet> {
  final _client = Supabase.instance.client;

  late final TextEditingController _amountCtrl;
  late final TextEditingController _rateCtrl;
  late final TextEditingController _descCtrl;

  late String? _fromMemberId;
  late String? _toMemberId;
  late String? _selectedCurrency;
  late DateTime? _date;
  bool _saving = false;
  bool _fetchingRate = false;

  String? _amountError;
  String? _currencyError;
  String? _fromError;
  String? _toError;
  String? _rateError;
  String? _rateApiError;
  String? _dateError;
  String? _saveError;

  List<Map<String, dynamic>> _members = [];
  bool _loadingMembers = true;

  bool get _sameCurrency =>
      _selectedCurrency == null || _selectedCurrency == widget.baseCurrency;

  double? get _parsedAmount => double.tryParse(_amountCtrl.text.trim());
  double? get _parsedRate => double.tryParse(_rateCtrl.text.trim());

  double? get _convertedAmount {
    final a = _parsedAmount;
    if (a == null) return null;
    if (_sameCurrency) return a;
    final r = _parsedRate;
    if (r == null || r <= 0) return null;
    return double.parse((a * r).toStringAsFixed(2));
  }

  @override
  void initState() {
    super.initState();
    final s = widget.seed;
    _amountCtrl = TextEditingController(text: s.oriAmount.toStringAsFixed(2));
    _rateCtrl = TextEditingController(
      text: (s.exchangeRate != 1.0 && s.currency != widget.baseCurrency)
          ? s.exchangeRate.toStringAsFixed(4)
          : '',
    );
    _descCtrl = TextEditingController(text: s.description ?? '');
    _fromMemberId = s.fromMemberId;
    _toMemberId = s.toMemberId;
    _selectedCurrency = s.currency;
    _date = s.paymentDate.toLocal();
    _loadMembers();
    _amountCtrl.addListener(() => setState(() {}));
    _rateCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _rateCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMembers() async {
    try {
      final rows = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', widget.groupId)
          .eq('status', 'active');
      final list = List<Map<String, dynamic>>.from(rows as List);
      if (mounted) {
        setState(() {
          _members = list;
          _loadingMembers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  bool _validate() {
    bool ok = true;
    final amount = _parsedAmount;
    if (amount == null || amount <= 0) {
      _amountError = 'Enter a valid amount.';
      ok = false;
    } else {
      _amountError = null;
    }
    if (_selectedCurrency == null) {
      _currencyError = 'Select a currency.';
      ok = false;
    } else {
      _currencyError = null;
    }
    if (_fromMemberId == null) {
      _fromError = 'Select the payer.';
      ok = false;
    } else {
      _fromError = null;
    }
    if (_toMemberId == null) {
      _toError = 'Select the receiver.';
      ok = false;
    } else if (_toMemberId == _fromMemberId) {
      _toError = 'Payer and receiver must differ.';
      ok = false;
    } else {
      _toError = null;
    }
    if (!_sameCurrency) {
      final rate = _parsedRate;
      if (rate == null || rate <= 0) {
        _rateError = 'Enter a valid rate.';
        ok = false;
      } else {
        _rateError = null;
      }
    } else {
      _rateError = null;
    }
    if (_date == null) {
      _dateError = 'Select a date.';
      ok = false;
    } else {
      _dateError = null;
    }
    return ok;
  }

  Future<void> _save() async {
    setState(() => _saveError = null);
    final valid = _validate();
    setState(() {});
    if (!valid) return;
    setState(() => _saving = true);
    try {
      final amount = _parsedAmount!;
      final isSame = _sameCurrency;
      final rate = isSame ? 1.0 : _parsedRate!;
      final converted = isSame ? amount : _convertedAmount!;
      await _client.from('payment').update({
        'from_member_id': _fromMemberId,
        'to_member_id': _toMemberId,
        'description':
            _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        'ori_amount': amount,
        'converted_amount': converted,
        'currency': _selectedCurrency,
        'exchange_rate': rate,
        'payment_date': _date!.toUtc().toIso8601String(),
      }).eq('payment_id', widget.seed.paymentId);
      if (mounted) {
        Navigator.pop(context);
        await widget.onSaved();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError =
              'Something went wrong and the payment wasn\'t saved. Check your connection and try again.';
        });
      }
    }
  }

  Future<void> _fetchRate() async {
    final currency = _selectedCurrency;
    final date = _date;
    if (currency == null || currency == widget.baseCurrency) return;
    if (date == null) {
      setState(() => _dateError = 'Pick the date this payment was made.');
      return;
    }
    setState(() {
      _fetchingRate = true;
      _rateError = null;
    });
    try {
      double rate;
      if (widget.baseCurrency == 'MYR') {
        rate = await CurrencyApi.fetchMiddleRate(
            currencyCode: currency, date: date);
      } else {
        rate = await CurrencyApi.fetchCrossRate(
            fromCurrency: currency,
            toCurrency: widget.baseCurrency,
            date: date);
      }
      if (mounted) {
        setState(() {
          _rateCtrl.text = rate.toStringAsFixed(4);
          _rateApiError = null;
        });
      }
    } on CurrencyApiException catch (e) {
      if (mounted) setState(() => _rateApiError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
            () => _rateApiError = 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _fetchingRate = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: AppColors.primary),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        _dateError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PaymentFormTemplate(
      title: 'Edit Payment',
      saveLabel: 'Save Changes',
      members: _members,
      loadingMembers: _loadingMembers,
      fromMemberId: _fromMemberId,
      toMemberId: _toMemberId,
      selectedCurrency: _selectedCurrency,
      date: _date,
      amountCtrl: _amountCtrl,
      rateCtrl: _rateCtrl,
      descCtrl: _descCtrl,
      baseCurrency: widget.baseCurrency,
      sameCurrency: _sameCurrency,
      convertedAmount: _convertedAmount,
      saving: _saving,
      fetchingRate: _fetchingRate,
      amountError: _amountError,
      currencyError: _currencyError,
      fromError: _fromError,
      toError: _toError,
      rateError: _rateError,
      rateApiError: _rateApiError,
      dateError: _dateError,
      saveError: _saveError,
      onPickDate: _pickDate,
      onFetchRate: _fetchRate,
      onSave: _save,
      onFromChanged: (v) => setState(() {
        _fromMemberId = v;
        _fromError = null;
        if (_toMemberId == v) _toMemberId = null;
      }),
      onToChanged: (v) => setState(() {
        _toMemberId = v;
        _toError = null;
      }),
      onCurrencyChanged: (v) => setState(() {
        _selectedCurrency = v;
        _currencyError = null;
        _rateCtrl.clear();
        _rateError = null;
        _rateApiError = null;
      }),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Payment detail row
// ─────────────────────────────────────────────────────────────────────────────

class _PaymentDetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _PaymentDetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(width: 16),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Detail sheet sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _DetailSection extends StatelessWidget {
  final List<Widget> children;
  const _DetailSection({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(
        children: children
            .asMap()
            .entries
            .map((e) => Column(
                  children: [
                    e.value,
                    if (e.key < children.length - 1)
                      const Divider(
                          height: 1,
                          indent: 14,
                          endIndent: 14,
                          color: AppColors.border),
                  ],
                ))
            .toList(),
      ),
    );
  }
}

// Dual-amount split row: primary (converted) on top, raw below when foreign
class _SplitDetailRow extends StatelessWidget {
  final String name;
  final double? convertedAmount;
  final String? convertedCurrency;
  final double rawAmount;
  final String rawCurrency;

  const _SplitDetailRow({
    required this.name,
    required this.convertedAmount,
    required this.convertedCurrency,
    required this.rawAmount,
    required this.rawCurrency,
  });

  @override
  Widget build(BuildContext context) {
    final showConverted = convertedAmount != null && convertedCurrency != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(name,
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                showConverted
                    ? '$convertedCurrency ${convertedAmount!.toStringAsFixed(2)}'
                    : '$rawCurrency ${rawAmount.toStringAsFixed(2)}',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary),
              ),
              if (showConverted)
                Text(
                  '$rawCurrency ${rawAmount.toStringAsFixed(2)}',
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.textHint),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(width: 16),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

class _ItemDetailRow extends StatelessWidget {
  final String name;
  final int qty;
  final double unitPrice;
  final String currency;
  final double? convertedPrice;
  final String baseCurrency;
  final bool showConverted;

  const _ItemDetailRow({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.currency,
    required this.convertedPrice,
    required this.baseCurrency,
    required this.showConverted,
  });

  @override
  Widget build(BuildContext context) {
    final lineTotal = qty * unitPrice;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary)),
                Text('$qty × $currency ${unitPrice.toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textSecondary)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                showConverted && convertedPrice != null
                    ? '$baseCurrency ${(qty * convertedPrice!).toStringAsFixed(2)}'
                    : '$currency ${lineTotal.toStringAsFixed(2)}',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary),
              ),
              if (showConverted && convertedPrice != null)
                Text('$currency ${lineTotal.toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textHint)),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(label,
        style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
            letterSpacing: 0.2));
  }
}

class _ReceiptPreview extends StatelessWidget {
  final String? localPath;
  final String? onlinePath;
  final SupabaseClient client;

  const _ReceiptPreview(
      {required this.localPath,
      required this.onlinePath,
      required this.client});

  @override
  Widget build(BuildContext context) {
    Widget image;
    if (localPath != null && File(localPath!).existsSync()) {
      image = Image.file(File(localPath!), fit: BoxFit.cover);
    } else if (onlinePath != null) {
      final url = client.storage.from('receipts').getPublicUrl(onlinePath!);
      image = Image.network(url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const Center(
              child:
                  Icon(Icons.broken_image_rounded, color: AppColors.textHint)));
    } else {
      return const SizedBox.shrink();
    }

    return GestureDetector(
      onTap: () => showDialog(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(16),
          child: Stack(
            children: [
              InteractiveViewer(child: image),
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                        color: Colors.black54, shape: BoxShape.circle),
                    child: const Icon(Icons.close_rounded,
                        color: Colors.white, size: 18),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border, width: 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Stack(
            children: [
              SizedBox(
                width: double.infinity,
                height: 160,
                child: image,
              ),
              // Bottom gradient + "tap to expand" affordance
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.55),
                      ],
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Icon(Icons.zoom_in_rounded,
                          size: 16, color: Colors.white),
                      SizedBox(width: 4),
                      Text('Tap to expand',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
// Payment record (mirrors balance tab's _PaymentRecord for detail/edit sheets)
// ─────────────────────────────────────────────────────────────────────────────

class _PaymentRecord {
  final String id;
  final DateTime date;
  final String description;
  final String fromId;
  final String toId;
  final String fromName;
  final String toName;
  final double amount;
  final double oriAmount;
  final String oriCurrency;

  const _PaymentRecord({
    required this.id,
    required this.date,
    required this.description,
    required this.fromId,
    required this.toId,
    required this.fromName,
    required this.toName,
    required this.amount,
    required this.oriAmount,
    required this.oriCurrency,
  });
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
        border: Border.all(color: AppColors.border, width: 0.8),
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
                Text('${item.category}  ·  Paid by ${item.paidBy}',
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
                    color: AppColors.success),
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
