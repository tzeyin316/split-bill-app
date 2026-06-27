import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import 'payment_sheet.dart';
import '../widgets/payment_form_widgets.dart' show PaymentEditSeed;

// ─────────────────────────────────────────────────────────────────────────────
// PaymentDetailPage
//
// Full-page Payment Details view. Push via Navigator.push.
// Tapping Edit pushes AddPaymentPage on top with autofill; on save the detail
// reloads in place so the user never leaves this page.
// ─────────────────────────────────────────────────────────────────────────────

class PaymentDetailPage extends StatefulWidget {
  final PaymentDetailArgs item;
  final String groupId;
  final String baseCurrency;
  final Map<String, String> memberMap;
  final VoidCallback onUpdated;
  final VoidCallback onDeleted;

  const PaymentDetailPage({
    super.key,
    required this.item,
    required this.groupId,
    required this.baseCurrency,
    required this.memberMap,
    required this.onUpdated,
    required this.onDeleted,
  });

  @override
  State<PaymentDetailPage> createState() => _PaymentDetailPageState();
}

class _PaymentDetailPageState extends State<PaymentDetailPage> {
  final _client = Supabase.instance.client;

  // Local copy that gets refreshed after an edit.
  late PaymentDetailArgs _item;

  bool _loadingDetail = true;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _loadDetail();
  }

  // Re-fetch the payment row so edited values are reflected immediately.
  Future<void> _loadDetail() async {
    try {
      final row = await _client
          .from('payment')
          .select(
            'payment_id, from_member_id, to_member_id, group_id, description, '
            'ori_amount, converted_amount, currency, exchange_rate, payment_date',
          )
          .eq('payment_id', _item.id)
          .single();

      final data = Map<String, dynamic>.from(row as Map);
      if (mounted) {
        setState(() {
          _item = PaymentDetailArgs.fromRow(data, widget.memberMap);
          _loadingDetail = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  // ── Edit ─────────────────────────────────────────────────────────────────────

  void _openEdit() {
    final seed = PaymentEditSeed(
      paymentId: _item.id,
      fromMemberId: _item.fromMemberId,
      toMemberId: _item.toMemberId,
      currency: _item.rawCurrency,
      oriAmount: _item.rawAmount,
      exchangeRate:
          _item.rawCurrency != widget.baseCurrency ? _item.exchangeRate : null,
      description: _item.description,
      date: _item.date,
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddPaymentPage(
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          editSeed: seed,
          onSaved: () {
            widget.onUpdated();
            setState(() => _loadingDetail = true);
            _loadDetail();
          },
        ),
      ),
    );
  }

  // ── Delete ───────────────────────────────────────────────────────────────────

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
        content: const Text(
          'This will permanently remove the payment record.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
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

    try {
      await _client.from('payment').delete().eq('payment_id', _item.id);

      if (mounted) {
        widget.onDeleted();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment deleted')),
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

  // ── PopupMenu ────────────────────────────────────────────────────────────────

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
              child: const Row(
                children: [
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
              child: const Row(
                children: [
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

  // ── Build ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final showConverted = item.rawCurrency != widget.baseCurrency &&
        item.convertedAmount != item.rawAmount;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: CustomScrollView(
        slivers: [
          // ── App Bar ──────────────────────────────────────────────────────────
          SliverAppBar(
            backgroundColor: AppColors.background,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            pinned: true,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded,
                  color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            title: const Text(
              'Payment Details',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary),
            ),
            centerTitle: false,
            actions: [_buildMoreMenu()],
          ),

          // ── Loading ──────────────────────────────────────────────────────────
          if (_loadingDetail)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(
                    color: AppColors.primary, strokeWidth: 2),
              ),
            )

          // ── Content ──────────────────────────────────────────────────────────
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 32, 20, 40),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // ── Hero ────────────────────────────────────────────────────
                  _HeroSection(
                    fromName: widget.memberMap[item.fromMemberId] ?? 'Unknown',
                    toName: widget.memberMap[item.toMemberId] ?? 'Unknown',
                  ),
                  const SizedBox(height: 40),

                  // ── Overview ─────────────────────────────────────────────────
                  const _SectionHeader(label: 'OVERVIEW'),
                  const SizedBox(height: 8),
                  _InfoCard(children: [
                    _InfoRow(label: 'Date', value: _formatFullDate(item.date)),
                    _InfoRow(
                        label: 'From',
                        value:
                            widget.memberMap[item.fromMemberId] ?? 'Unknown'),
                    _InfoRow(
                        label: 'To',
                        value: widget.memberMap[item.toMemberId] ?? 'Unknown'),
                    if (item.description != null &&
                        item.description!.isNotEmpty)
                      _InfoRow(label: 'Description', value: item.description!),
                  ]),
                  const SizedBox(height: 20),

                  // ── Payment Breakdown ────────────────────────────────────────
                  const _SectionHeader(label: 'PAYMENT BREAKDOWN'),
                  const SizedBox(height: 8),
                  _InfoCard(children: [
                    // Currency & exchange rate (foreign payments only)
                    if (showConverted) ...[
                      _InfoRow(label: 'Currency', value: item.rawCurrency),
                      _InfoRow(
                        label: 'Exchange Rate',
                        value:
                            '1 ${item.rawCurrency} = ${item.exchangeRate.toStringAsFixed(4)} ${widget.baseCurrency}',
                      ),
                    ],
                    // Amount total row
                    _TotalRow(
                      label: 'Amount',
                      value: showConverted
                          ? '${widget.baseCurrency} ${item.convertedAmount.toStringAsFixed(2)}'
                          : '${item.rawCurrency} ${item.rawAmount.toStringAsFixed(2)}',
                      subValue: showConverted
                          ? '${item.rawCurrency} ${item.rawAmount.toStringAsFixed(2)}'
                          : null,
                    ),
                  ]),
                  const SizedBox(height: 20),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  String _formatFullDate(DateTime d) {
    const months = [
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
    return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Menu action enum
// ─────────────────────────────────────────────────────────────────────────────

enum _MenuAction { edit, delete }

// ─────────────────────────────────────────────────────────────────────────────
// Hero Section
// ─────────────────────────────────────────────────────────────────────────────

class _HeroSection extends StatelessWidget {
  final String fromName;
  final String toName;

  const _HeroSection({
    required this.fromName,
    required this.toName,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // From
          SizedBox(
            width: 110,
            child: Column(
              children: [
                _MemberAvatar(name: fromName, size: 64),
                const SizedBox(height: 10),
                Text(
                  fromName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Paid',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),

          // Arrow
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Icon(Icons.arrow_forward_rounded,
                color: AppColors.textHint, size: 22),
          ),

          // To
          SizedBox(
            width: 110,
            child: Column(
              children: [
                _MemberAvatar(name: toName, size: 64),
                const SizedBox(height: 10),
                Text(
                  toName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Received',
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberAvatar extends StatelessWidget {
  final String name;
  final double size;
  const _MemberAvatar({required this.name, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
              fontSize: size * 0.38,
              fontWeight: FontWeight.w700,
              color: AppColors.primary),
        ),
      ),
    );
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
    return Text(
      label,
      style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.textHint,
          letterSpacing: 0.8),
    );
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
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: valueColor ?? AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Total row — heavier weight, primary colour amount, optional sub-line
// ─────────────────────────────────────────────────────────────────────────────

class _TotalRow extends StatelessWidget {
  final String label;
  final String value;
  final String? subValue;

  const _TotalRow({
    required this.label,
    required this.value,
    this.subValue,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(13)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Text(
            'Amount',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary),
              ),
              if (subValue != null)
                Text(
                  subValue!,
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
// Data contracts
// ─────────────────────────────────────────────────────────────────────────────

class PaymentDetailArgs {
  final String id;
  final String fromMemberId;
  final String toMemberId;
  final String? description;
  final double rawAmount;
  final String rawCurrency;
  final double convertedAmount;
  final double exchangeRate;
  final DateTime date;

  const PaymentDetailArgs({
    required this.id,
    required this.fromMemberId,
    required this.toMemberId,
    this.description,
    required this.rawAmount,
    required this.rawCurrency,
    required this.convertedAmount,
    required this.exchangeRate,
    required this.date,
  });

  /// Convenience constructor — hydrates directly from a Supabase row.
  factory PaymentDetailArgs.fromRow(
    Map<String, dynamic> row,
    Map<String, String> memberMap,
  ) {
    return PaymentDetailArgs(
      id: row['payment_id'] as String,
      fromMemberId: row['from_member_id'] as String,
      toMemberId: row['to_member_id'] as String,
      description: row['description'] as String?,
      rawAmount: (row['ori_amount'] as num).toDouble(),
      rawCurrency: row['currency'] as String,
      convertedAmount: (row['converted_amount'] as num).toDouble(),
      exchangeRate: (row['exchange_rate'] as num).toDouble(),
      date: DateTime.parse(row['payment_date'] as String).toLocal(),
    );
  }
}

/// Seed passed to [AddPaymentPage] when editing an existing payment.
/// Defined in payment_form_template.dart and imported here.
