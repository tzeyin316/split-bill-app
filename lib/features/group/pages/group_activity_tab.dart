import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import 'add_expense_sheet.dart';
import 'expense_form_widgets.dart';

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

  double _myExpenses = 0;
  double _groupExpenses = 0;
  List<_FeedItem> _feed = [];

  // member_id → display_name (needed for detail/edit sheets)
  Map<String, String> _memberMap = {};
  // member_id → user_id
  Map<String, String> _memberUserMap = {};
  String? _myMemberId;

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
              'expense_id, date, description, category, total_amount, converted_amount, currency, paid_by, split_method, exchange_rate, income_tax_category, income_tax_member_id')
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

      // ── Metrics ───────────────────────────────────────────────────────────
      double groupTotal = 0;
      double myTotal = 0;
      for (final e in expensesRaw) {
        final amt =
            ((e['converted_amount'] ?? e['total_amount']) as num).toDouble();
        groupTotal += amt;
        if ((e['paid_by'] as String?) == myMemberId) myTotal += amt;
      }

      if (mounted) {
        setState(() {
          _memberMap = memberMap;
          _memberUserMap = memberUserMap;
          _myMemberId = myMemberId;
          _myExpenses = myTotal;
          _groupExpenses = groupTotal;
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

  void _openExpenseDetail(_FeedItem item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ExpenseDetailSheet(
        item: item,
        groupId: widget.groupId,
        baseCurrency: widget.baseCurrency,
        memberMap: _memberMap,
        onUpdated: _load,
        onDeleted: _load,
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
            // ── Metrics ──────────────────────────────────────────────────────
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
                        label: 'Group Total',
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
                  _feed.isEmpty ? '' : 'Expense History',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                      letterSpacing: 0.3),
                ),
              ),
            ),

            // ── Feed ─────────────────────────────────────────────────────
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
                          color: AppColors.primary.withValues(alpha: 0.08),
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
                      final item = _feed[i];
                      final showDateHeader =
                          i == 0 || !_sameDay(_feed[i - 1].date, item.date);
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
                                : null,
                            child: item.isExpense
                                ? _ExpenseCard(item: item)
                                : _PaymentCard(item: item),
                          ),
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
    return '${kExpenseMonths[d.month - 1]} ${d.day}, ${d.year}';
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
      final results = await Future.wait([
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
            .select(
                'split_id, debtor_id, creditor_id, amount_owed, converted_amt_owed')
            .eq('expense_id', widget.item.id),
        _client
            .from('receipt')
            .select('receipt_id, local_path, online_path')
            .eq('expense_id', widget.item.id)
            .limit(1),
      ]);

      if (mounted) {
        final receipts = results[3] as List;
        setState(() {
          _items = List<Map<String, dynamic>>.from(results[0] as List);
          _taxes = List<Map<String, dynamic>>.from(results[1] as List);
          _splits = List<Map<String, dynamic>>.from(results[2] as List);
          if (receipts.isNotEmpty) {
            _receiptId = receipts[0]['receipt_id'] as String?;
            _receiptOnlinePath = receipts[0]['online_path'] as String?;
            _receiptLocalPath = receipts[0]['local_path'] as String?;
          }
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
        content: const Text(
            'This will permanently delete the expense and all associated splits, items, and taxes.',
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

  /// Builds an [ExpenseEditSeed] from the loaded detail data and opens
  /// [AddExpenseSheet] in edit mode — reusing the full 3-step form UI.
  void _openEdit() {
    final item = widget.item;

    // Map existing splits → SplitSeed
    final splitSeeds = _splits
        .map((s) => SplitSeed(
              memberId: s['debtor_id'] as String,
              amountOwed: (s['amount_owed'] as num).toDouble(),
            ))
        .toList();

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
      paidByMemberId: item.paidById.isEmpty ? null : item.paidById,
      splitMethod: item.splitMethod,
      splits: splitSeeds,
      incomeTaxCategory: item.incomeTaxCategory,
      incomeTaxMemberId: item.incomeTaxMemberId,
      receiptLocalPath: _receiptLocalPath,
    );

    // Close detail sheet first, then open the shared AddExpenseSheet in edit mode
    Navigator.pop(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddExpenseSheet(
        groupId: widget.groupId,
        baseCurrency: widget.baseCurrency,
        entryType: 'manual',
        onSaved: widget.onUpdated,
        editSeed: seed,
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
                    // Edit — opens AddExpenseSheet in edit mode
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

                            // Taxes
                            if (_taxes.isNotEmpty) ...[
                              _SectionLabel(label: 'Taxes'),
                              const SizedBox(height: 8),
                              _DetailSection(
                                children: _taxes
                                    .map((t) => _DetailRow(
                                          label:
                                              '${t['tax_name']} (${(t['tax_rate'] as num).toStringAsFixed(1)}%)',
                                          value: showConverted
                                              ? '${widget.baseCurrency} ${(t['converted_tax_amt'] as num).toStringAsFixed(2)}'
                                              : '${item.rawCurrency} ${(t['tax_amount'] as num).toStringAsFixed(2)}',
                                        ))
                                    .toList(),
                              ),
                              const SizedBox(height: 20),
                            ],

                            // Splits
                            if (_splits.isNotEmpty) ...[
                              _SectionLabel(label: 'Split breakdown'),
                              const SizedBox(height: 8),
                              _DetailSection(
                                children: _splits
                                    .map((s) => _DetailRow(
                                          label: widget.memberMap[
                                                  s['debtor_id'] as String?] ??
                                              'Unknown',
                                          value: showConverted
                                              ? '${widget.baseCurrency} ${(s['converted_amt_owed'] as num).toStringAsFixed(2)}'
                                              : '${item.rawCurrency} ${(s['amount_owed'] as num).toStringAsFixed(2)}',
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
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary),
              ),
              if (showConverted && convertedPrice != null)
                Text(
                  '$currency ${lineTotal.toStringAsFixed(2)}',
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
              // Bottom gradient + "tap to expand" affordance, so it's
              // obvious the receipt is interactive rather than just a
              // static image.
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
        incomeTaxMemberId = null;
}

// ─────────────────────────────────────────────────────────────────────────────
// Metric card
// ─────────────────────────────────────────────────────────────────────────────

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
        ],
      ),
    );
  }
}
