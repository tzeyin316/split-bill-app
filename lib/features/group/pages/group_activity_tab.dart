import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/currency_api.dart';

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
    return '${_kMonths[d.month - 1]} ${d.day}, ${d.year}';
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
      // Delete child rows first (FK constraints)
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
          SnackBar(content: Text('Delete failed: ${e.toString()}')),
        );
      }
    }
  }

  void _openEdit() {
    Navigator.pop(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditExpenseSheet(
        item: widget.item,
        groupId: widget.groupId,
        baseCurrency: widget.baseCurrency,
        memberMap: widget.memberMap,
        existingItems: _items,
        existingTaxes: _taxes,
        existingSplits: _splits,
        receiptLocalPath: _receiptLocalPath,
        receiptOnlinePath: _receiptOnlinePath,
        receiptId: _receiptId,
        onSaved: widget.onUpdated,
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
                    // Edit button
                    IconButton(
                      onPressed: _openEdit,
                      icon: const Icon(Icons.edit_rounded,
                          color: AppColors.primary, size: 20),
                      tooltip: 'Edit',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                    const SizedBox(width: 12),
                    // Delete button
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
                            // Amount block
                            _DetailAmountBlock(
                              item: item,
                              showConverted: showConverted,
                            ),
                            const SizedBox(height: 20),

                            // Info rows
                            _DetailSection(
                              children: [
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
                                      value: item.incomeTaxCategory!),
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
    return '${_kMonths[d.month - 1]} ${d.day}, ${d.year}';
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
}

// ─────────────────────────────────────────────────────────────────────────────
// Edit Expense Sheet
// ─────────────────────────────────────────────────────────────────────────────

class _EditExpenseSheet extends StatefulWidget {
  final _FeedItem item;
  final String groupId;
  final String baseCurrency;
  final Map<String, String> memberMap;
  final List<Map<String, dynamic>> existingItems;
  final List<Map<String, dynamic>> existingTaxes;
  final List<Map<String, dynamic>> existingSplits;
  final String? receiptLocalPath;
  final String? receiptOnlinePath;
  final String? receiptId;
  final VoidCallback onSaved;

  const _EditExpenseSheet({
    required this.item,
    required this.groupId,
    required this.baseCurrency,
    required this.memberMap,
    required this.existingItems,
    required this.existingTaxes,
    required this.existingSplits,
    required this.receiptLocalPath,
    required this.receiptOnlinePath,
    required this.receiptId,
    required this.onSaved,
  });

  @override
  State<_EditExpenseSheet> createState() => _EditExpenseSheetState();
}

class _EditExpenseSheetState extends State<_EditExpenseSheet> {
  final _client = Supabase.instance.client;

  final _descCtrl = TextEditingController();
  final _totalAmountCtrl = TextEditingController();
  final _exchangeRateCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  String _category = 'Food & Beverages';
  String _currency = 'MYR';

  bool _useTotal = false;
  List<_EditItemRow> _items = [];
  List<_EditTaxRow> _taxes = [];

  String? _paidByMemberId;
  String _splitMethod = 'equal';
  List<_EditSplitMember> _splits = [];

  String? _incomeTaxCategory;
  String? _incomeTaxMemberId;

  File? _newReceiptFile;
  String? _newReceiptLocalPath;
  bool _removeReceipt = false;

  bool _saving = false;
  bool _fetchingRate = false;
  String? _generalError;
  String? _descError;
  String? _amountError;
  String? _paidByError;

  bool get _isSameCurrency => _currency == widget.baseCurrency;
  double get _exchangeRate =>
      _isSameCurrency ? 1.0 : (double.tryParse(_exchangeRateCtrl.text) ?? 1.0);
  double get _itemsSubtotal {
    if (_useTotal) return double.tryParse(_totalAmountCtrl.text) ?? 0;
    return _items.fold(0.0, (s, r) => s + r.subtotal);
  }

  double get _taxesTotal {
    final base = _itemsSubtotal;
    return _taxes.fold(0.0, (s, t) {
      final rate = double.tryParse(t.rateCtrl.text) ?? 0;
      return s + base * rate / 100;
    });
  }

  double get _grandTotal => _itemsSubtotal + _taxesTotal;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _descCtrl.text = it.description;
    _date = it.date;
    _category = it.category;
    _currency = it.rawCurrency;
    _paidByMemberId = it.paidById.isEmpty ? null : it.paidById;
    _splitMethod = it.splitMethod;
    _incomeTaxCategory = it.incomeTaxCategory;
    _incomeTaxMemberId = it.incomeTaxMemberId;
    _exchangeRateCtrl.text =
        it.exchangeRate != 1.0 ? it.exchangeRate.toStringAsFixed(4) : '';

    // Populate items or total
    if (widget.existingItems.isEmpty) {
      _useTotal = true;
      _totalAmountCtrl.text = it.rawAmount.toStringAsFixed(2);
    } else {
      _useTotal = false;
      _items = widget.existingItems
          .map((i) => _EditItemRow(
                id: i['item_id'] as String,
                name: i['item_name'] as String? ?? '',
                qty: (i['quantity'] as int? ?? 1).toString(),
                price: (i['unit_price'] as num).toStringAsFixed(2),
              ))
          .toList();
    }

    // Taxes
    _taxes = widget.existingTaxes
        .map((t) => _EditTaxRow(
              id: t['tax_id'] as String,
              name: t['tax_name'] as String? ?? '',
              rate: (t['tax_rate'] as num).toStringAsFixed(1),
            ))
        .toList();

    // Splits from existing
    _splits = widget.memberMap.entries.map((e) {
      final existing = widget.existingSplits
          .where((s) => s['debtor_id'] == e.key)
          .firstOrNull;
      return _EditSplitMember(
        memberId: e.key,
        displayName: e.value,
        included: existing != null,
        amount: existing != null
            ? (existing['amount_owed'] as num).toStringAsFixed(2)
            : '',
      );
    }).toList();
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _totalAmountCtrl.dispose();
    _exchangeRateCtrl.dispose();
    for (final i in _items) i.dispose();
    for (final t in _taxes) t.dispose();
    for (final s in _splits) s.dispose();
    super.dispose();
  }

  void _recalcSplits() {
    if (_splitMethod == 'equal') {
      final included = _splits.where((s) => s.included).toList();
      if (included.isEmpty) return;
      final perHead = _grandTotal / included.length;
      for (final s in _splits) {
        s.amountCtrl.text = s.included ? perHead.toStringAsFixed(2) : '';
      }
    }
    if (mounted) setState(() {});
  }

  double _round2(double v) => double.parse(v.toStringAsFixed(2));

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: AppColors.primary),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _fetchRate() async {
    if (_isSameCurrency || _fetchingRate) return;
    setState(() => _fetchingRate = true);
    try {
      double rate;
      if (widget.baseCurrency == 'MYR') {
        rate = await CurrencyApi.fetchMiddleRate(
            currencyCode: _currency, date: _date);
      } else {
        rate = await CurrencyApi.fetchCrossRate(
            fromCurrency: _currency,
            toCurrency: widget.baseCurrency,
            date: _date);
      }
      if (mounted) {
        setState(() => _exchangeRateCtrl.text = rate.toStringAsFixed(4));
        _recalcSplits();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Could not fetch exchange rate. Enter manually.')),
        );
      }
    } finally {
      if (mounted) setState(() => _fetchingRate = false);
    }
  }

  Future<void> _pickReceipt() async {
    final picker = ImagePicker();
    final file =
        await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (file != null && mounted) {
      setState(() {
        _newReceiptFile = File(file.path);
        _newReceiptLocalPath = file.path;
        _removeReceipt = false;
      });
    }
  }

  bool _validate() {
    bool ok = true;
    _descError = null;
    _amountError = null;
    _paidByError = null;
    _generalError = null;

    if (_descCtrl.text.trim().isEmpty) {
      _descError = 'Description is required';
      ok = false;
    }
    if (_useTotal) {
      final v = double.tryParse(_totalAmountCtrl.text) ?? 0;
      if (v <= 0) {
        _amountError = 'Enter a valid amount';
        ok = false;
      }
    } else if (_items.isEmpty) {
      _amountError = 'Add at least one item';
      ok = false;
    }
    if (_paidByMemberId == null) {
      _paidByError = 'Please specify who paid';
      ok = false;
    }

    if (_splitMethod == 'amount') {
      double totalAssigned = 0;
      for (final s in _splits) {
        if (s.included)
          totalAssigned += double.tryParse(s.amountCtrl.text) ?? 0;
      }
      final diff = _grandTotal - totalAssigned;
      if (diff.abs() > 0.02) {
        _generalError = diff > 0
            ? '$_currency ${diff.toStringAsFixed(2)} left to assign'
            : '$_currency ${(-diff).toStringAsFixed(2)} too much assigned';
        ok = false;
      }
    }

    setState(() {});
    return ok;
  }

  Future<void> _save() async {
    if (!_validate()) return;
    setState(() {
      _saving = true;
      _generalError = null;
    });

    try {
      final expenseId = widget.item.id;
      final totalAmount = _round2(_grandTotal);
      final convertedAmount =
          _isSameCurrency ? totalAmount : _round2(_grandTotal * _exchangeRate);

      // ── Update expense ────────────────────────────────────────────────────
      await _client.from('expense').update({
        'date': _date.toUtc().toIso8601String(),
        'description': _descCtrl.text.trim(),
        'category': _category,
        'total_amount': totalAmount,
        'currency': _currency,
        'converted_amount': convertedAmount,
        'exchange_rate': _exchangeRate,
        'split_method': _splitMethod,
        'paid_by': _paidByMemberId,
        'income_tax_category': _incomeTaxCategory,
        'income_tax_member_id': _incomeTaxMemberId,
      }).eq('expense_id', expenseId);

      // ── Items: delete then re-insert ──────────────────────────────────────
      await _client.from('item').delete().eq('expense_id', expenseId);
      if (!_useTotal) {
        for (final item in _items) {
          final unitPrice =
              _round2(double.tryParse(item.priceCtrl.text) ?? 0.0);
          final convertedPrice =
              _isSameCurrency ? unitPrice : _round2(unitPrice * _exchangeRate);
          await _client.from('item').insert({
            'item_id': item.id,
            'expense_id': expenseId,
            'item_name': item.nameCtrl.text.trim(),
            'quantity': (double.tryParse(item.qtyCtrl.text) ?? 1.0).round(),
            'unit_price': unitPrice,
            'converted_price': convertedPrice,
          });
        }
      }

      // ── Taxes: delete then re-insert ──────────────────────────────────────
      await _client.from('tax').delete().eq('expense_id', expenseId);
      for (final tax in _taxes) {
        final rate = double.tryParse(tax.rateCtrl.text) ?? 0.0;
        final taxAmount = _round2(_itemsSubtotal * rate / 100);
        final convertedTaxAmt =
            _isSameCurrency ? taxAmount : _round2(taxAmount * _exchangeRate);
        await _client.from('tax').insert({
          'expense_id': expenseId,
          'tax_name': tax.nameCtrl.text.trim(),
          'tax_rate': rate,
          'tax_amount': taxAmount,
          'converted_tax_amt': convertedTaxAmt,
        });
      }

      // ── Splits: delete then re-insert ─────────────────────────────────────
      await _client.from('split').delete().eq('expense_id', expenseId);
      for (final s in _splits) {
        if (!s.included) continue;
        final amountOwed = _round2(double.tryParse(s.amountCtrl.text) ?? 0.0);
        if (amountOwed <= 0) continue;
        final convertedAmtOwed =
            _isSameCurrency ? amountOwed : _round2(amountOwed * _exchangeRate);
        await _client.from('split').insert({
          'expense_id': expenseId,
          'debtor_id': s.memberId,
          'creditor_id': _paidByMemberId,
          'amount_owed': amountOwed,
          'converted_amt_owed': convertedAmtOwed,
        });
      }

      // ── Receipt handling ──────────────────────────────────────────────────
      if (_removeReceipt && widget.receiptId != null) {
        await _client
            .from('receipt')
            .delete()
            .eq('receipt_id', widget.receiptId!);
      }
      if (_newReceiptFile != null && _newReceiptLocalPath != null) {
        // Remove old receipt if exists
        if (widget.receiptId != null) {
          await _client
              .from('receipt')
              .delete()
              .eq('receipt_id', widget.receiptId!);
        }
        final fileExt = _newReceiptLocalPath!.split('.').last.toLowerCase();
        final storagePath =
            'receipts/$expenseId/${DateTime.now().millisecondsSinceEpoch}.$fileExt';
        String? onlinePath;
        try {
          final bytes = await _newReceiptFile!.readAsBytes();
          await _client.storage.from('receipts').uploadBinary(
              storagePath, bytes,
              fileOptions:
                  FileOptions(contentType: 'image/$fileExt', upsert: false));
          onlinePath = storagePath;
        } catch (_) {}
        await _client.from('receipt').insert({
          'expense_id': expenseId,
          'local_path': _newReceiptLocalPath,
          'online_path': onlinePath,
        });
      }

      if (mounted) {
        Navigator.pop(context);
        widget.onSaved();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Expense updated')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _generalError = 'Save failed: ${e.toString()}';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.of(context).padding.bottom;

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
                    const Expanded(
                      child: Text(
                        'Edit Expense',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary),
                      ),
                    ),
                    if (_saving)
                      const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppColors.primary))
                    else
                      GestureDetector(
                        onTap: _save,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text('Save',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white)),
                        ),
                      ),
                  ],
                ),
              ),

              const Divider(height: 1, color: AppColors.border),

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_generalError != null) ...[
                        _ErrorBanner(message: _generalError!),
                        const SizedBox(height: 12),
                      ],

                      // Description
                      _FieldLabel(label: 'Description'),
                      const SizedBox(height: 6),
                      _OutlineField(
                        controller: _descCtrl,
                        hint: 'What was this expense for?',
                        errorText: _descError,
                      ),
                      const SizedBox(height: 16),

                      // Date & Category row
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _FieldLabel(label: 'Date'),
                                const SizedBox(height: 6),
                                _TappableTile(
                                  onTap: _pickDate,
                                  child: Row(
                                    children: [
                                      const Icon(Icons.calendar_today_rounded,
                                          size: 14,
                                          color: AppColors.textSecondary),
                                      const SizedBox(width: 8),
                                      Text(
                                        '${_kMonths[_date.month - 1]} ${_date.day}, ${_date.year}',
                                        style: const TextStyle(
                                            fontSize: 13,
                                            color: AppColors.textPrimary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _FieldLabel(label: 'Category'),
                                const SizedBox(height: 6),
                                _EditDropdown<String>(
                                  value: _category,
                                  items: _kCategories,
                                  labelOf: (v) => v,
                                  onChanged: (v) => setState(
                                      () => _category = v ?? _category),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Currency
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _FieldLabel(label: 'Currency'),
                                const SizedBox(height: 6),
                                _EditDropdown<String>(
                                  value: _currency,
                                  items: _kCurrencies,
                                  labelOf: (v) => v,
                                  onChanged: (v) {
                                    setState(() => _currency = v ?? _currency);
                                    _recalcSplits();
                                  },
                                ),
                              ],
                            ),
                          ),
                          if (!_isSameCurrency) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _FieldLabel(
                                      label:
                                          'Rate (1 $_currency → ${widget.baseCurrency})'),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _OutlineField(
                                          controller: _exchangeRateCtrl,
                                          hint: '0.0000',
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          onChanged: (_) => _recalcSplits(),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      GestureDetector(
                                        onTap: _fetchRate,
                                        child: _fetchingRate
                                            ? const SizedBox(
                                                width: 20,
                                                height: 20,
                                                child:
                                                    CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color:
                                                            AppColors.primary))
                                            : Container(
                                                padding:
                                                    const EdgeInsets.all(10),
                                                decoration: BoxDecoration(
                                                  color: AppColors.primary
                                                      .withValues(alpha: 0.1),
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: const Icon(
                                                    Icons.sync_rounded,
                                                    size: 16,
                                                    color: AppColors.primary),
                                              ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Amount mode toggle
                      Row(
                        children: [
                          _FieldLabel(label: 'Items'),
                          const Spacer(),
                          GestureDetector(
                            onTap: () => setState(() => _useTotal = !_useTotal),
                            child: Text(
                              _useTotal
                                  ? 'Switch to itemised'
                                  : 'Enter total instead',
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      if (_useTotal)
                        _OutlineField(
                          controller: _totalAmountCtrl,
                          hint: '0.00',
                          prefixText: '$_currency ',
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          errorText: _amountError,
                          onChanged: (_) => _recalcSplits(),
                        )
                      else ...[
                        ..._items.asMap().entries.map((e) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _EditItemRowWidget(
                                row: e.value,
                                currency: _currency,
                                onRemove: () => setState(() {
                                  _items[e.key].dispose();
                                  _items.removeAt(e.key);
                                  _recalcSplits();
                                }),
                                onChanged: () => _recalcSplits(),
                              ),
                            )),
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _items.add(_EditItemRow.empty());
                              _recalcSplits();
                            });
                          },
                          icon: const Icon(Icons.add_rounded,
                              size: 16, color: AppColors.primary),
                          label: const Text('Add item',
                              style: TextStyle(
                                  fontSize: 13, color: AppColors.primary)),
                          style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        ),
                      ],
                      const SizedBox(height: 16),

                      // Taxes
                      _FieldLabel(label: 'Taxes'),
                      const SizedBox(height: 8),
                      ..._taxes.asMap().entries.map((e) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _EditTaxRowWidget(
                              row: e.value,
                              onRemove: () => setState(() {
                                _taxes[e.key].dispose();
                                _taxes.removeAt(e.key);
                                _recalcSplits();
                              }),
                              onChanged: () => _recalcSplits(),
                            ),
                          )),
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _taxes.add(_EditTaxRow.empty());
                          });
                        },
                        icon: const Icon(Icons.add_rounded,
                            size: 16, color: AppColors.primary),
                        label: const Text('Add tax',
                            style: TextStyle(
                                fontSize: 13, color: AppColors.primary)),
                        style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      ),

                      const SizedBox(height: 16),

                      // Grand total display
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.15)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Total',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary)),
                            Text(
                              '$_currency ${_grandTotal.toStringAsFixed(2)}',
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Paid by
                      _FieldLabel(label: 'Paid by'),
                      const SizedBox(height: 6),
                      _EditDropdown<String>(
                        value: _paidByMemberId,
                        items: widget.memberMap.keys.toList(),
                        labelOf: (k) => widget.memberMap[k] ?? k,
                        hint: 'Select member',
                        onChanged: (v) => setState(() {
                          _paidByMemberId = v;
                          _recalcSplits();
                        }),
                      ),
                      if (_paidByError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4, left: 4),
                          child: Text(_paidByError!,
                              style: const TextStyle(
                                  fontSize: 11, color: AppColors.error)),
                        ),
                      const SizedBox(height: 16),

                      // Split method
                      _FieldLabel(label: 'Split method'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _SplitMethodChip(
                              label: 'Equally',
                              selected: _splitMethod == 'equal',
                              onTap: () => setState(() {
                                    _splitMethod = 'equal';
                                    _recalcSplits();
                                  })),
                          const SizedBox(width: 8),
                          _SplitMethodChip(
                              label: 'By Amount',
                              selected: _splitMethod == 'amount',
                              onTap: () =>
                                  setState(() => _splitMethod = 'amount')),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Split members
                      ..._splits.map((s) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _SplitMemberTile(
                              member: s,
                              currency: _currency,
                              showAmountField: _splitMethod == 'amount',
                              onChanged: () => setState(() {}),
                            ),
                          )),

                      const SizedBox(height: 16),

                      // Receipt
                      _FieldLabel(label: 'Receipt'),
                      const SizedBox(height: 8),
                      _EditReceiptSection(
                        existingLocalPath: widget.receiptLocalPath,
                        existingOnlinePath: widget.receiptOnlinePath,
                        newFile: _newReceiptFile,
                        removed: _removeReceipt,
                        onPick: _pickReceipt,
                        onRemove: () => setState(() {
                          _removeReceipt = true;
                          _newReceiptFile = null;
                          _newReceiptLocalPath = null;
                        }),
                        client: _client,
                      ),

                      const SizedBox(height: 24),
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
// Edit helpers (local data rows)
// ─────────────────────────────────────────────────────────────────────────────

class _EditItemRow {
  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;

  _EditItemRow({
    required this.id,
    required String name,
    required String qty,
    required String price,
  })  : nameCtrl = TextEditingController(text: name),
        qtyCtrl = TextEditingController(text: qty),
        priceCtrl = TextEditingController(text: price);

  factory _EditItemRow.empty() => _EditItemRow(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: '',
      qty: '',
      price: '');

  double get subtotal {
    final q = double.tryParse(qtyCtrl.text) ?? 0;
    final p = double.tryParse(priceCtrl.text) ?? 0;
    return q * p;
  }

  void dispose() {
    nameCtrl.dispose();
    qtyCtrl.dispose();
    priceCtrl.dispose();
  }
}

class _EditTaxRow {
  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController rateCtrl;

  _EditTaxRow({
    required this.id,
    required String name,
    required String rate,
  })  : nameCtrl = TextEditingController(text: name),
        rateCtrl = TextEditingController(text: rate);

  factory _EditTaxRow.empty() => _EditTaxRow(
      id: DateTime.now().millisecondsSinceEpoch.toString(), name: '', rate: '');

  void dispose() {
    nameCtrl.dispose();
    rateCtrl.dispose();
  }
}

class _EditSplitMember {
  final String memberId;
  final String displayName;
  bool included;
  final TextEditingController amountCtrl;

  _EditSplitMember({
    required this.memberId,
    required this.displayName,
    this.included = true,
    String amount = '',
  }) : amountCtrl = TextEditingController(text: amount);

  void dispose() => amountCtrl.dispose();
}

// ─────────────────────────────────────────────────────────────────────────────
// Small reusable edit widgets
// ─────────────────────────────────────────────────────────────────────────────

class _EditItemRowWidget extends StatelessWidget {
  final _EditItemRow row;
  final String currency;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  const _EditItemRowWidget({
    required this.row,
    required this.currency,
    required this.onRemove,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: _SmallField(
                    controller: row.nameCtrl,
                    hint: 'Item name',
                    onChanged: (_) => onChanged()),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SmallField(
                    controller: row.qtyCtrl,
                    hint: 'Qty',
                    keyboardType: TextInputType.number,
                    onChanged: (_) => onChanged()),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SmallField(
                    controller: row.priceCtrl,
                    hint: 'Price',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => onChanged()),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: onRemove,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.remove_circle_outline_rounded,
                      size: 18, color: AppColors.error),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EditTaxRowWidget extends StatelessWidget {
  final _EditTaxRow row;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  const _EditTaxRowWidget({
    required this.row,
    required this.onRemove,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: _SmallField(
                controller: row.nameCtrl,
                hint: 'Tax name',
                onChanged: (_) => onChanged()),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _SmallField(
                controller: row.rateCtrl,
                hint: '0%',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => onChanged()),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.remove_circle_outline_rounded,
                  size: 18, color: AppColors.error),
            ),
          ),
        ],
      ),
    );
  }
}

class _SplitMemberTile extends StatefulWidget {
  final _EditSplitMember member;
  final String currency;
  final bool showAmountField;
  final VoidCallback onChanged;

  const _SplitMemberTile({
    required this.member,
    required this.currency,
    required this.showAmountField,
    required this.onChanged,
  });

  @override
  State<_SplitMemberTile> createState() => _SplitMemberTileState();
}

class _SplitMemberTileState extends State<_SplitMemberTile> {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Checkbox(
            value: widget.member.included,
            onChanged: (v) {
              setState(() => widget.member.included = v ?? false);
              widget.onChanged();
            },
            activeColor: AppColors.primary,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(widget.member.displayName,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textPrimary)),
          ),
          if (widget.showAmountField && widget.member.included)
            SizedBox(
              width: 90,
              child: _SmallField(
                controller: widget.member.amountCtrl,
                hint: '0.00',
                prefixText: '${widget.currency} ',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => widget.onChanged(),
              ),
            )
          else if (!widget.showAmountField && widget.member.included)
            Text(
              '${widget.currency} ${widget.member.amountCtrl.text.isEmpty ? '—' : widget.member.amountCtrl.text}',
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }
}

class _SplitMethodChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SplitMethodChip(
      {required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: selected ? Colors.white : AppColors.textSecondary),
        ),
      ),
    );
  }
}

class _EditReceiptSection extends StatelessWidget {
  final String? existingLocalPath;
  final String? existingOnlinePath;
  final File? newFile;
  final bool removed;
  final VoidCallback onPick;
  final VoidCallback onRemove;
  final SupabaseClient client;

  const _EditReceiptSection({
    required this.existingLocalPath,
    required this.existingOnlinePath,
    required this.newFile,
    required this.removed,
    required this.onPick,
    required this.onRemove,
    required this.client,
  });

  @override
  Widget build(BuildContext context) {
    final hasExisting =
        !removed && (existingLocalPath != null || existingOnlinePath != null);
    final showNew = newFile != null;

    if (showNew) {
      return _ReceiptThumb(file: newFile!, onRemove: onRemove);
    }
    if (hasExisting) {
      return _ExistingReceiptThumb(
        localPath: existingLocalPath,
        onlinePath: existingOnlinePath,
        onRemove: onRemove,
        client: client,
      );
    }
    return GestureDetector(
      onTap: onPick,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border, style: BorderStyle.solid),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_photo_alternate_rounded,
                size: 18, color: AppColors.textHint),
            SizedBox(width: 8),
            Text('Attach receipt',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _ReceiptThumb extends StatelessWidget {
  final File file;
  final VoidCallback onRemove;

  const _ReceiptThumb({required this.file, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(file,
              height: 80, width: double.infinity, fit: BoxFit.cover),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              decoration: const BoxDecoration(
                  color: Colors.black54, shape: BoxShape.circle),
              padding: const EdgeInsets.all(4),
              child: const Icon(Icons.close_rounded,
                  size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExistingReceiptThumb extends StatelessWidget {
  final String? localPath;
  final String? onlinePath;
  final VoidCallback onRemove;
  final SupabaseClient client;

  const _ExistingReceiptThumb({
    required this.localPath,
    required this.onlinePath,
    required this.onRemove,
    required this.client,
  });

  @override
  Widget build(BuildContext context) {
    Widget image;
    if (localPath != null && File(localPath!).existsSync()) {
      image = Image.file(File(localPath!),
          height: 80, width: double.infinity, fit: BoxFit.cover);
    } else if (onlinePath != null) {
      final url = client.storage.from('receipts').getPublicUrl(onlinePath!);
      image = Image.network(url,
          height: 80,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const SizedBox(
              height: 80,
              child: Center(
                  child: Icon(Icons.broken_image_rounded,
                      color: AppColors.textHint))));
    } else {
      image = const SizedBox(
          height: 80,
          child: Center(
              child: Icon(Icons.image_not_supported_rounded,
                  color: AppColors.textHint)));
    }

    return Stack(
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(10), child: image),
        Positioned(
          top: 4,
          right: 4,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              decoration: const BoxDecoration(
                  color: Colors.black54, shape: BoxShape.circle),
              padding: const EdgeInsets.all(4),
              child: const Icon(Icons.close_rounded,
                  size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Detail sheet sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _DetailAmountBlock extends StatelessWidget {
  final _FeedItem item;
  final bool showConverted;

  const _DetailAmountBlock({required this.item, required this.showConverted});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(item.category,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${item.currency} ${item.amount.toStringAsFixed(2)}',
            style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary),
          ),
          if (showConverted)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${item.rawCurrency} ${item.rawAmount.toStringAsFixed(2)}',
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Paid by ${item.paidBy}',
            style:
                const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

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
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: double.infinity,
          height: 160,
          child: image,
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

// ─────────────────────────────────────────────────────────────────────────────
// Shared small widgets
// ─────────────────────────────────────────────────────────────────────────────

class _FieldLabel extends StatelessWidget {
  final String label;
  const _FieldLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(label,
        style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary));
  }
}

class _OutlineField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? prefixText;
  final String? errorText;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  const _OutlineField({
    required this.controller,
    required this.hint,
    this.prefixText,
    this.errorText,
    this.keyboardType,
    this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final isInvalid = errorText != null && errorText!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          onChanged: onChanged,
          style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
          decoration: InputDecoration(
            hintText: hint,
            prefixText: prefixText,
            hintStyle: const TextStyle(fontSize: 14, color: AppColors.textHint),
            prefixStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.border,
                    width: isInvalid ? 1.5 : 1.0)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.border,
                    width: isInvalid ? 1.5 : 1.0)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.charcoal,
                    width: 1.8)),
            filled: true,
            fillColor: enabled ? AppColors.surface : AppColors.surfaceVariant,
          ),
        ),
        if (isInvalid)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 4),
            child: Text(errorText!,
                style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.error,
                    fontWeight: FontWeight.w500)),
          ),
      ],
    );
  }
}

class _SmallField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? prefixText;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;

  const _SmallField({
    required this.controller,
    required this.hint,
    this.prefixText,
    this.keyboardType,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: hint,
        prefixText: prefixText,
        hintStyle: const TextStyle(fontSize: 11, color: AppColors.textHint),
        prefixStyle:
            const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: AppColors.border, width: 1.0)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: AppColors.border, width: 1.0)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide:
                const BorderSide(color: AppColors.charcoal, width: 1.5)),
        filled: true,
        fillColor: AppColors.surface,
      ),
    );
  }
}

class _TappableTile extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;

  const _TappableTile({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      ),
    );
  }
}

class _EditDropdown<T> extends StatelessWidget {
  final T? value;
  final List<T> items;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;
  final String? hint;

  const _EditDropdown({
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: AppColors.surface,
          hint: hint != null
              ? Text(hint!,
                  style:
                      const TextStyle(fontSize: 13, color: AppColors.textHint))
              : null,
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary),
          icon: const Icon(Icons.keyboard_arrow_down_rounded,
              size: 18, color: AppColors.textSecondary),
          items: items
              .map((item) => DropdownMenuItem<T>(
                    value: item,
                    child: Text(labelOf(item), overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
      ),
      child: Row(children: [
        const Icon(Icons.info_outline_rounded,
            size: 15, color: AppColors.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(message,
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.error,
                  fontWeight: FontWeight.w500)),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Constants
// ─────────────────────────────────────────────────────────────────────────────

const _kMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _kCategories = [
  'Food & Beverages',
  'Transport & Petrol',
  'Shopping',
  'Entertainment',
  'Groceries',
  'Utilities',
  'Medical & Health',
  'Travel',
  'Others',
];

const _kCurrencies = [
  'MYR',
  'USD',
  'EUR',
  'GBP',
  'SGD',
  'CHF',
  'CAD',
  'AUD',
  'BND',
  'CNY',
  'JPY',
  'KRW',
  'THB',
  'IDR',
  'VND',
  'HKD',
  'TWD',
  'INR',
  'PHP',
  'PKR',
  'SAR',
  'NPR',
  'AED',
  'MMK',
  'KHR',
  'EGP',
  'NZD',
  'SDR',
];
