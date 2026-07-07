import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/expense_utils.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../controllers/expense_controller.dart';
import '../../tax/controllers/tax_controller.dart';
import 'expense_sheet.dart';
import '../widgets/expense_form_widgets.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ExpenseDetailPage
//
// Full-page Bill Details view. Push via Navigator.push.
// Tapping Edit pushes AddExpensePage on top; on save the detail reloads
// in place so the user never leaves this page.
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseDetailPage extends StatefulWidget {
  final ExpenseDetailArgs item;
  final String groupId;
  final String baseCurrency;
  final Map<String, String> memberMap;
  final VoidCallback onUpdated;
  final VoidCallback onDeleted;

  const ExpenseDetailPage({
    super.key,
    required this.item,
    required this.groupId,
    required this.baseCurrency,
    required this.memberMap,
    required this.onUpdated,
    required this.onDeleted,
  });

  @override
  State<ExpenseDetailPage> createState() => _ExpenseDetailPageState();
}

class _ExpenseDetailPageState extends State<ExpenseDetailPage> {
  final _client = Supabase.instance.client;

  bool _loadingDetail = true;
  // Mutable copy of the expense header — updated after each edit
  late ExpenseDetailArgs _item;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _taxes = [];
  List<Map<String, dynamic>> _splits = [];
  // item_id → member_id → quantity_assigned (loaded alongside detail)
  Map<String, Map<String, double>> _itemAssignments = {};
  String? _receiptOnlinePath;
  String? _receiptLocalPath;

  // Coach mark target — the hero amount/description block at the top of
  // the page. Only ever spotlighted as the tour's final step, continuing
  // the tour handed off from GroupActivityTab's first-expense step.
  final _heroKey = GlobalKey();
  // Coach mark target — the AppBar's back arrow, spotlighted as a forced
  // real tap once the hero explainer is dismissed, so the user learns
  // where to go back from rather than being auto-popped.
  final _backButtonKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    try {
      final detail =
          await ExpenseController.instance.getExpenseDetail(widget.item.id);
      final expenseRow = detail['expense'] as Map<String, dynamic>?;
      final fetchedItems =
          List<Map<String, dynamic>>.from(detail['items'] as List);
      final fetchedTaxes =
          List<Map<String, dynamic>>.from(detail['taxes'] as List);
      final fetchedSplits =
          List<Map<String, dynamic>>.from(detail['splits'] as List);
      final receipt = detail['receipt'] as Map<String, dynamic>?;
      final assignments =
          detail['item_assignments'] as Map<String, Map<String, double>>;

      if (mounted) {
        setState(() {
          // Update header fields from the local row (kept fresh by
          // SyncService's expense pull).
          if (expenseRow != null) {
            final e = expenseRow;
            final paidById = e['paid_by'] as String? ?? _item.paidById;
            _item = ExpenseDetailArgs(
              id: _item.id,
              date: DateTime.tryParse(e['date'] as String? ?? '') ?? _item.date,
              description: e['description'] as String? ?? _item.description,
              category: e['category'] as String? ?? _item.category,
              amount: ((e['converted_amount'] ?? e['total_amount']) as num)
                  .toDouble(),
              currency: _item.currency,
              paidBy: widget.memberMap[paidById] ?? _item.paidBy,
              paidById: paidById,
              rawCurrency: e['currency'] as String? ?? _item.rawCurrency,
              rawAmount: (e['total_amount'] as num).toDouble(),
              splitMethod: e['split_method'] as String? ?? _item.splitMethod,
              exchangeRate: (e['exchange_rate'] as num?)?.toDouble() ??
                  _item.exchangeRate,
              incomeTaxCategory: e['income_tax_category'] as String?,
              incomeTaxMemberId: e['income_tax_member_id'] as String?,
              discount: (e['discount'] as num?)?.toDouble() ?? 0.0,
              rounding: (e['rounding'] as num?)?.toDouble() ?? 0.0,
            );
          }
          _items = fetchedItems;
          _taxes = fetchedTaxes;
          _splits = fetchedSplits;
          _itemAssignments = assignments;
          _receiptOnlinePath = receipt?['online_path'] as String?;
          _receiptLocalPath = receipt?['local_path'] as String?;
          _loadingDetail = false;
        });
        _maybeShowTourCoachMark();
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  // ── Coach mark tutorial (demo group only) ─────────────────────────────────

  void _maybeShowTourCoachMark() {
    if (widget.groupId != DemoDataController.demoGroupId) return;
    if (!DemoDataController.instance.isActive) return;
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showTourCoachMark());
  }

  void _showTourCoachMark() {
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'expense_detail_overview',
          keyTarget: _heroKey,
          shape: ShapeLightFocus.RRect,
          radius: 20,
          paddingFocus: 6,
          enableOverlayTab: true,
          enableTargetTab: false,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => CoachMarkContent(
                title: 'Bill Details',
                description:
                    'Everything about this expense lives here — who paid, '
                    'how it\'s split between members, plus any items, tax, '
                    'and receipt attached to it.',
                hint: 'Tap anywhere to continue',
                onClose: controller.skip,
              ),
            ),
          ],
        ),
        TargetFocus(
          identify: 'expense_detail_back',
          keyTarget: _backButtonKey,
          shape: ShapeLightFocus.RRect,
          radius: 16,
          paddingFocus: 4,
          enableOverlayTab: false,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => CoachMarkContent(
                title: 'Head back',
                description:
                    'Tap the arrow any time to return to the Activity list.',
                hint: 'Tap the arrow to continue',
                onClose: controller.skip,
              ),
            ),
          ],
        ),
      ],
      hideSkip: true,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      onClickTarget: (target) {
        if (target.identify == 'expense_detail_back') {
          _endTourStepAndReturn();
        }
      },
      onSkip: () {
        _endTourStepAndReturn();
        return true;
      },
    ).show(context: context);
  }

  void _endTourStepAndReturn() {
    if (mounted) Navigator.pop(context);
  }

  // ── Edit ────────────────────────────────────────────────────────────────────

  void _openEdit() {
    final item = _item;

    // Build a per-member item-assignment map:
    // member_id → { item_id → assignedQty }
    final memberAssignments = <String, Map<String, double>>{};
    for (final entry in _itemAssignments.entries) {
      final itemId = entry.key;
      for (final memberEntry in entry.value.entries) {
        memberAssignments.putIfAbsent(memberEntry.key, () => {})[itemId] =
            memberEntry.value;
      }
    }

    final splitSeeds = _splits.map((s) {
      final memberId = s['debtor_id'] as String;
      return SplitSeed(
        memberId: memberId,
        amountOwed: (s['amount_owed'] as num).toDouble(),
        itemAssignments: memberAssignments[memberId] ?? {},
      );
    }).toList();

    final itemSeeds = _items
        .map((i) => ItemSeed(
              itemId: i['item_id'] as String,
              name: i['item_name'] as String? ?? '',
              quantity: (i['quantity'] as num).toDouble(),
              unitPrice: (i['unit_price'] as num).toDouble(),
            ))
        .toList();

    final taxSeeds = _taxes
        .map((t) => TaxSeed(
              taxId: t['tax_id'] as String,
              name: t['tax_name'] as String? ?? '',
              // DB stores tax_rate as a decimal fraction (0.06 = 6%);
              // TaxSeed.rate / the edit form's rateCtrl expect the
              // percentage form (6), matching AddExpensePage's live
              // calc (`_itemsSubtotal * rate / 100`).
              rate: (t['tax_rate'] as num).toDouble() * 100,
              // The stored tax_amount, passed straight through so the edit
              // form seeds ExpenseTaxRow.amountCtrl with the exact DB value
              // rather than re-deriving it from rate * current subtotal —
              // avoids a float round-trip on every edit-open.
              amount: (t['tax_amount'] as num).toDouble(),
            ))
        .toList();

    // When the expense was entered via "Enter Subtotal", the stored
    // total_amount IS the grand total (subtotal + taxes − discount + rounding).
    // Back-derive the subtotal for the form field using the stored tax_amounts.
    final storedTaxSum = _taxes.fold<double>(
        0.0, (s, t) => s + (t['tax_amount'] as num).toDouble());
    final subtotalForSeed = _items.isEmpty
        ? (item.rawAmount - storedTaxSum + item.discount - item.rounding)
        : null;

    final seed = ExpenseEditSeed(
      expenseId: item.id,
      description: item.description,
      date: item.date,
      category: item.category,
      currency: item.rawCurrency,
      exchangeRate: item.exchangeRate != 1.0 ? item.exchangeRate : null,
      useTotal: _items.isEmpty,
      totalAmount: subtotalForSeed,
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

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddExpensePage(
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          entryType: 'manual',
          editSeed: seed,
          onSaved: () {
            widget.onUpdated();
            TaxController.instance.load();
            _loadDetail();
          },
        ),
      ),
    );
  }

  // ── Delete ──────────────────────────────────────────────────────────────────

  Future<void> _confirmDelete() async {
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: 'Delete Expense',
      message:
          'This will permanently remove the expense and all associated data.',
    );

    if (!confirmed || !mounted) return;

    try {
      // ExpenseRepository handles the whole cascade (item_assignment → item
      // → tax → split → receipt → expense) locally, and pushes a single
      // delete for the expense row remotely — Supabase's own FK cascade
      // takes care of the rest there. Works offline too: the delete is
      // recorded locally immediately and retried by the next sync if the
      // push fails.
      await ExpenseController.instance.deleteExpense(widget.item.id);

      if (mounted) {
        widget.onDeleted();
        TaxController.instance.load();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Expense deleted')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Something went wrong. Please try again.')),
        );
      }
    }
  }

  // ── PopupMenu ───────────────────────────────────────────────────────────────

  Widget _buildMoreMenu() {
    return GestureDetector(
      onTapDown: (details) async {
        final offset = details.globalPosition;
        final action = await showMenu<_MenuAction>(
          context: context,
          color: Colors.white,
          elevation: 4,
          shadowColor: Colors.black.withValues(alpha: 0.10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
            side: BorderSide(color: AppColors.border, width: 0.6),
          ),
          position: RelativeRect.fromLTRB(
            offset.dx - 120,
            offset.dy + 4,
            offset.dx,
            0,
          ),
          items: [
            PopupMenuItem<_MenuAction>(
              value: _MenuAction.edit,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: const [
                  Icon(Icons.edit_outlined,
                      size: 16, color: AppColors.textPrimary),
                  SizedBox(width: 10),
                  Text('Edit',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary)),
                ],
              ),
            ),
            PopupMenuItem<_MenuAction>(
              enabled: false,
              height: 1,
              padding: EdgeInsets.zero,
              child: Divider(
                height: 1,
                thickness: 0.6,
                color: AppColors.border,
              ),
            ),
            PopupMenuItem<_MenuAction>(
              value: _MenuAction.delete,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: const [
                  Icon(Icons.delete_outline_rounded,
                      size: 16, color: AppColors.textPrimary),
                  SizedBox(width: 10),
                  Text('Delete',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary)),
                ],
              ),
            ),
          ],
        );
        if (action == null) return;
        switch (action) {
          case _MenuAction.edit:
            if (!_loadingDetail) _openEdit();
            break;
          case _MenuAction.delete:
            _confirmDelete();
            break;
        }
      },
      child: const Padding(
        padding: EdgeInsets.all(8),
        child: Icon(Icons.more_vert_rounded, color: AppColors.textPrimary),
      ),
    );
  }

  // ── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final showConverted =
        item.rawCurrency != item.currency && item.rawAmount != item.amount;

    // Discount and rounding come directly from the DB columns via args.
    final double discount = item.discount;
    final double rounding = item.rounding;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: CustomScrollView(
        slivers: [
          // ── App Bar ────────────────────────────────────────────────────────
          SliverAppBar(
            backgroundColor: AppColors.background,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            pinned: true,
            leading: KeyedSubtree(
              key: _backButtonKey,
              child: IconButton(
                icon: const Icon(Icons.arrow_back_rounded,
                    color: AppColors.textPrimary),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            title: const Text(
              'Bill Details',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary),
            ),
            centerTitle: false,
            actions: [
              if (widget.groupId != DemoDataController.demoGroupId)
                _buildMoreMenu(),
            ],
          ),

          // ── Loading ────────────────────────────────────────────────────────
          if (_loadingDetail)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(
                    color: AppColors.primary, strokeWidth: 2),
              ),
            )

          // ── Content ────────────────────────────────────────────────────────
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // ── Hero ───────────────────────────────────────────────────
                  KeyedSubtree(key: _heroKey, child: _HeroSection(item: item)),
                  const SizedBox(height: 28),

                  // ── Overview ───────────────────────────────────────────────
                  const _SectionHeader(label: 'OVERVIEW'),
                  const SizedBox(height: 8),
                  _InfoCard(children: [
                    _InfoRow(label: 'Category', value: item.category),
                    _InfoRow(label: 'Date', value: _formatFullDate(item.date)),
                    _InfoRow(label: 'Paid By', value: item.paidBy),
                    _InfoRow(
                        label: 'Split Method',
                        value: _splitLabel(item.splitMethod)),
                  ]),
                  const SizedBox(height: 20),

                  // ── Items ──────────────────────────────────────────────────
                  // Shown only when there are line items; no subtotal here.
                  if (_items.isNotEmpty) ...[
                    const _SectionHeader(label: 'ITEMS'),
                    const SizedBox(height: 8),
                    _InfoCard(
                      children: _items
                          .map((it) => _ItemRow(
                                name: it['item_name'] as String? ?? '',
                                qty: (it['quantity'] as num).toInt(),
                                unitPrice: (it['unit_price'] as num).toDouble(),
                                currency: item.rawCurrency,
                                convertedPrice: it['converted_price'] != null
                                    ? (it['converted_price'] as num).toDouble()
                                    : null,
                                baseCurrency: widget.baseCurrency,
                                showConverted: showConverted,
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // ── Bill Breakdown ─────────────────────────────────────────
                  // Always shown. Contains currency/rate, subtotal (when items),
                  // taxes, discount, rounding, and grand total.
                  const _SectionHeader(label: 'BILL BREAKDOWN'),
                  const SizedBox(height: 8),
                  _InfoCard(children: [
                    // Currency & exchange rate (foreign expenses only)
                    if (showConverted) ...[
                      _InfoRow(label: 'Currency', value: item.rawCurrency),
                      _InfoRow(
                          label: 'Exchange Rate',
                          value:
                              '1 ${item.rawCurrency} = ${item.exchangeRate.toStringAsFixed(4)} ${widget.baseCurrency}'),
                    ],
                    // Subtotal (only when items exist)
                    if (_items.isNotEmpty)
                      _TotalRow(
                          label: 'Subtotal',
                          value: '${item.rawCurrency} '
                              '${_computeRawSubtotal().toStringAsFixed(2)}',
                          isSub: true),
                    // Tax rows — always show original-currency tax_amount
                    ..._taxes.map((t) => _InfoRow(
                          label: '${t['tax_name']} '
                              '(${((t['tax_rate'] as num).toDouble() * 100).toStringAsFixed(1)}%)',
                          value:
                              '${item.rawCurrency} ${(t['tax_amount'] as num).toStringAsFixed(2)}',
                        )),
                    // Discount
                    if (discount > 0.005)
                      _InfoRow(
                        label: 'Discount',
                        value:
                            '- ${item.rawCurrency} ${discount.toStringAsFixed(2)}',
                      ),
                    // Rounding
                    if (rounding.abs() > 0.005)
                      _InfoRow(
                        label: 'Rounding',
                        value:
                            '${rounding >= 0 ? '+' : '-'} ${item.rawCurrency} ${rounding.abs().toStringAsFixed(2)}',
                      ),
                    // Grand total — dual line: converted primary, ori secondary
                    _TotalRow(
                      label: 'Total',
                      value: showConverted
                          ? '${widget.baseCurrency} ${item.amount.toStringAsFixed(2)}'
                          : '${item.rawCurrency} ${item.rawAmount.toStringAsFixed(2)}',
                      subValue: showConverted
                          ? '${item.rawCurrency} ${item.rawAmount.toStringAsFixed(2)}'
                          : null,
                      isSub: false,
                    ),
                  ]),
                  const SizedBox(height: 20),

                  // ── Tax Relief ─────────────────────────────────────────────
                  if (item.incomeTaxCategory != null) ...[
                    const _SectionHeader(label: 'TAX RELIEF'),
                    const SizedBox(height: 8),
                    _InfoCard(children: [
                      _InfoRow(
                          label: 'Category',
                          value: _taxReliefLabel(item.incomeTaxCategory!)),
                      _InfoRow(
                          label: 'Claimed By',
                          value: item.incomeTaxMemberId != null
                              ? (widget.memberMap[item.incomeTaxMemberId!] ??
                                  'Unknown')
                              : '—'),
                    ]),
                    const SizedBox(height: 20),
                  ],

                  // ── Participants ────────────────────────────────────────────
                  if (_splits.isNotEmpty) ...[
                    const _SectionHeader(label: 'PARTICIPANTS'),
                    const SizedBox(height: 8),
                    _InfoCard(
                      children: _splits
                          .map((s) => _ParticipantRow(
                                name: widget
                                        .memberMap[s['debtor_id'] as String?] ??
                                    'Unknown',
                                splitLabel: _splitLabel(item.splitMethod),
                                convertedAmount: showConverted
                                    ? (s['converted_amt_owed'] as num)
                                        .toDouble()
                                    : null,
                                convertedCurrency:
                                    showConverted ? widget.baseCurrency : null,
                                rawAmount: (s['amount_owed'] as num).toDouble(),
                                rawCurrency: item.rawCurrency,
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // ── Receipt ────────────────────────────────────────────────
                  if (_receiptLocalPath != null ||
                      _receiptOnlinePath != null) ...[
                    const _SectionHeader(label: 'RECEIPT'),
                    const SizedBox(height: 8),
                    _ReceiptPreview(
                      localPath: _receiptLocalPath,
                      onlinePath: _receiptOnlinePath,
                      client: _client,
                    ),
                  ],
                ]),
              ),
            ),
        ],
      ),
    );
  }

  // ── Helpers ─────────────────────────────────────────────────────────────────

  /// Always returns the subtotal in original currency (unit_price × quantity).
  double _computeRawSubtotal() {
    return _items.fold(
        0.0,
        (sum, i) =>
            sum +
            (i['quantity'] as num).toInt() *
                (i['unit_price'] as num).toDouble());
  }

  double _computeConvertedSubtotal(bool showConverted, ExpenseDetailArgs item) {
    if (!showConverted) {
      return _items.fold(
          0.0,
          (sum, i) =>
              sum +
              (i['quantity'] as num).toInt() *
                  (i['unit_price'] as num).toDouble());
    }
    return _items.fold(
        0.0,
        (sum, i) =>
            sum +
            (i['quantity'] as num).toInt() *
                ((i['converted_price'] as num?)?.toDouble() ??
                    (i['unit_price'] as num).toDouble() * item.exchangeRate));
  }

  String _formatFullDate(DateTime d) =>
      '${kExpenseMonths[d.month - 1]} ${d.day}, ${d.year}';

  String _splitLabel(String method) {
    switch (method) {
      case 'equal':
        return 'Equally';
      case 'amount':
        return 'By Amount';
      case 'item':
        return 'By Item';
      default:
        return method;
    }
  }

  String _taxReliefLabel(String code) {
    final entry = kTaxReliefEntries.where((e) => e.code == code).firstOrNull;
    return entry != null ? entry.label : code;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Menu action enum
// ─────────────────────────────────────────────────────────────────────────────

enum _MenuAction { edit, delete }

// ─────────────────────────────────────────────────────────────────────────────
// Hero Section — icon + name + date only, no amount
// ─────────────────────────────────────────────────────────────────────────────

class _HeroSection extends StatelessWidget {
  final ExpenseDetailArgs item;
  const _HeroSection({required this.item});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 8),
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(_categoryIcon(item.category),
              color: AppColors.primary, size: 34),
        ),
        const SizedBox(height: 14),
        Text(
          item.description.isNotEmpty ? item.description : item.category,
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary),
        ),
        const SizedBox(height: 4),
        Text(
          '${kExpenseMonths[item.date.month - 1]} ${item.date.day}, ${item.date.year}',
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ],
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
        return Icons.directions_car_rounded;
      case 'travel':
        return Icons.flight_rounded;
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

// ─────────────────────────────────────────────────────────────────────────────
// Section header
// ─────────────────────────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String label;
  const _SectionHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(label,
        style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.textHint,
            letterSpacing: 0.8));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Card container
// ─────────────────────────────────────────────────────────────────────────────

class _InfoCard extends StatelessWidget {
  final List<Widget> children;
  const _InfoCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(
        children: children
            .asMap()
            .entries
            .map((e) => Column(children: [
                  e.value,
                  if (e.key < children.length - 1)
                    const Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: AppColors.border),
                ]))
            .toList(),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Standard info row
// ─────────────────────────────────────────────────────────────────────────────

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  const _InfoRow({
    required this.label,
    required this.value,
    this.bold = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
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
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                    color: valueColor ?? AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Total / subtotal row — slightly heavier than _InfoRow
// ─────────────────────────────────────────────────────────────────────────────

class _TotalRow extends StatelessWidget {
  final String label;
  final String value;

  /// Optional secondary line shown below [value] — used for the original-
  /// currency amount when the grand total has been converted.
  final String? subValue;

  /// true = subtotal (medium weight, secondary label), false = grand total
  final bool isSub;

  const _TotalRow({
    required this.label,
    required this.value,
    required this.isSub,
    this.subValue,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: isSub
            ? null
            : const BorderRadius.vertical(bottom: Radius.circular(13)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSub ? FontWeight.w500 : FontWeight.w700,
                  color:
                      isSub ? AppColors.textSecondary : AppColors.textPrimary)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(value,
                  style: TextStyle(
                      fontSize: isSub ? 13 : 16,
                      fontWeight: isSub ? FontWeight.w600 : FontWeight.w800,
                      color:
                          isSub ? AppColors.textPrimary : AppColors.primary)),
              if (subValue != null)
                Text(subValue!,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textHint)),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Item row
// ─────────────────────────────────────────────────────────────────────────────

class _ItemRow extends StatelessWidget {
  final String name;
  final int qty;
  final double unitPrice;
  final String currency;
  final double? convertedPrice;
  final String baseCurrency;
  final bool showConverted;

  const _ItemRow({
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
    final displayTotal = showConverted && convertedPrice != null
        ? qty * convertedPrice!
        : lineTotal;
    final displayCurrency =
        showConverted && convertedPrice != null ? baseCurrency : currency;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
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
              Text('$displayCurrency ${displayTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary)),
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

// ─────────────────────────────────────────────────────────────────────────────
// Participant row
// ─────────────────────────────────────────────────────────────────────────────

class _ParticipantRow extends StatelessWidget {
  final String name;
  final String splitLabel;

  /// Primary display amount. When the expense was converted this is the
  /// baseCurrency converted amount; otherwise it equals [rawAmount].
  final double? convertedAmount;
  final String? convertedCurrency;

  /// Original-currency amount — always shown as a secondary line when a
  /// conversion is in play.
  final double rawAmount;
  final String rawCurrency;

  const _ParticipantRow({
    required this.name,
    required this.splitLabel,
    required this.convertedAmount,
    required this.convertedCurrency,
    required this.rawAmount,
    required this.rawCurrency,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    final showConverted = convertedAmount != null && convertedCurrency != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(initial,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary)),
                Text(splitLabel,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textSecondary)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                showConverted
                    ? '$convertedCurrency ${convertedAmount!.toStringAsFixed(2)}'
                    : '$rawCurrency ${rawAmount.toStringAsFixed(2)}',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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

// ─────────────────────────────────────────────────────────────────────────────
// Receipt preview
// ─────────────────────────────────────────────────────────────────────────────

class _ReceiptPreview extends StatelessWidget {
  final String? localPath;
  final String? onlinePath;
  final SupabaseClient client;

  const _ReceiptPreview({
    required this.localPath,
    required this.onlinePath,
    required this.client,
  });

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
          child: Stack(children: [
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
          ]),
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border, width: 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Stack(children: [
            SizedBox(width: double.infinity, height: 200, child: image),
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
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    Icon(Icons.zoom_in_rounded, size: 16, color: Colors.white),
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
          ]),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Data contracts
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseDetailArgs {
  final String id;
  final DateTime date;
  final String description;
  final String category;
  final double amount; // converted amount in baseCurrency
  final String currency; // baseCurrency
  final String paidBy;
  final String paidById;
  final String rawCurrency;
  final double rawAmount;
  final String splitMethod;
  final double exchangeRate;
  final String? incomeTaxCategory;
  final String? incomeTaxMemberId;

  /// From the `expense.discount` DB column (original currency, always ≥ 0).
  final double discount;

  /// From the `expense.rounding` DB column (original currency, may be negative).
  final double rounding;

  const ExpenseDetailArgs({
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
    this.incomeTaxCategory,
    this.incomeTaxMemberId,
    this.discount = 0.0,
    this.rounding = 0.0,
  });
}

/// Returned from Navigator.pop when the user taps Edit.
class ExpenseEditRequest {
  final ExpenseEditSeed seed;
  const ExpenseEditRequest({required this.seed});
}
