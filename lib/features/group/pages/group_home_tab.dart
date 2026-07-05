import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import '../controllers/group_home_controller.dart';
import '../../../core/theme/app_theme.dart';
import '../widgets/payment_form_widgets.dart'
    show PaymentEditSeed, PaymentFormTemplate;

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
  final VoidCallback? onDataChanged;

  const GroupHomeTab({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.baseCurrency,
    required this.bottomPadding,
    this.onDataChanged,
  });

  @override
  State<GroupHomeTab> createState() => GroupHomeTabState();
}

class GroupHomeTabState extends State<GroupHomeTab> {
  // Per-widget, not a shared singleton — this holds one specific group's
  // balances, and a previous group's page can stay mounted-but-invisible
  // on the Navigator stack, so sharing a controller across instances would
  // risk showing the wrong group's data when navigating back to it.
  late final _controller = GroupHomeController();

  @override
  void initState() {
    super.initState();
    _controller.loadBalances(widget.groupId);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> reload() => _controller.loadBalances(widget.groupId);

  void _openDebtDetail(DebtEdge debt) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DebtDetailSheet(
        debt: debt,
        baseCurrency: widget.baseCurrency,
        myMemberId: _controller.myMemberId.value,
        onSettled: _recordPayment,
      ),
    );
  }

  Future<void> _recordPayment(DebtEdge debt, double amount) async {
    try {
      await _controller.recordSettlementPayment(
        debt: debt,
        amount: amount,
        groupId: widget.groupId,
        currency: widget.baseCurrency,
      );

      if (mounted) {
        Navigator.pop(context);
        // Notify other tabs immediately so they refresh in parallel
        widget.onDataChanged?.call();
        await _controller.loadBalances(widget.groupId);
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
    return AnimatedBuilder(
      animation: Listenable.merge([
        _controller.loading,
        _controller.error,
        _controller.debts,
        _controller.myMemberId,
        _controller.myExpenses,
        _controller.groupExpenses,
        _controller.iAmOwed,
        _controller.iOwe,
      ]),
      builder: (context, _) {
        final loading = _controller.loading.value;
        final error = _controller.error.value;
        final debts = _controller.debts.value;
        final myMemberId = _controller.myMemberId.value;
        final myExpenses = _controller.myExpenses.value;
        final groupExpenses = _controller.groupExpenses.value;
        final iAmOwed = _controller.iAmOwed.value;
        final iOwe = _controller.iOwe.value;

        return RefreshIndicator(
          color: AppColors.primary,
          backgroundColor: AppColors.surface,
          onRefresh: reload,
          child: CustomScrollView(
            slivers: [
              if (loading)
                const SliverFillRemaining(
                  child: Center(
                    child: CircularProgressIndicator(
                        color: AppColors.primary, strokeWidth: 2),
                  ),
                )
              else if (error != null)
                SliverFillRemaining(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wifi_off_rounded,
                            color: AppColors.textHint, size: 32),
                        const SizedBox(height: 12),
                        Text(error,
                            style: const TextStyle(
                                color: AppColors.textSecondary, fontSize: 13)),
                        const SizedBox(height: 16),
                        TextButton(
                          onPressed: reload,
                          child: const Text('Try again',
                              style: TextStyle(color: AppColors.primary)),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                // ── Overview label ───────────────────────────────────────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                    child: Text(
                      'Overview',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                          letterSpacing: 0.3),
                    ),
                  ),
                ),

                // ── Expense Metrics ───────────────────────────────────────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: _MetricCard(
                            label: 'My Expenses',
                            amount: myExpenses,
                            currency: widget.baseCurrency,
                            icon: Icons.person_rounded,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MetricCard(
                            label: 'Group Total',
                            amount: groupExpenses,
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
                            amount: iAmOwed,
                            currency: widget.baseCurrency,
                            icon: Icons.call_received_rounded,
                            color: AppColors.success,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _BalanceMetricCard(
                            label: 'You Owe',
                            amount: iOwe,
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

                if (debts.isEmpty)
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
                          final debt = debts[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _DebtTile(
                              debt: debt,
                              baseCurrency: widget.baseCurrency,
                              myMemberId: myMemberId,
                              onTap: () => _openDebtDetail(debt),
                            ),
                          );
                        },
                        childCount: debts.length,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Data models
// ─────────────────────────────────────────────────────────────────────────────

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
              color: color,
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
  final DebtEdge debt;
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
        : (iAmDebtor ? AppColors.error : AppColors.primary);

    return GestureDetector(
      onTap: onTap,
      child: Container(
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
  final DebtEdge debt;
  final String baseCurrency;
  final String? myMemberId;
  final Future<void> Function(DebtEdge debt, double amount) onSettled;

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

    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 12 + safeBottom),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── drag-handle strip, pill ─────────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: const BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.textHint,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),

            // ── Hero container ────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _SheetAvatar(name: debt.debtorName),
                        const SizedBox(width: 16),
                        const Icon(Icons.arrow_forward_rounded,
                            size: 18, color: AppColors.primary),
                        const SizedBox(width: 16),
                        _SheetAvatar(name: debt.creditorName),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '${debt.debtorName} owes ${debt.creditorName}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${widget.baseCurrency} ${debt.amount.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Action buttons ─────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Row(
                children: [
                  if (_iAmCreditor) ...[
                    Expanded(
                      child: _OutlineButton(
                        label: 'Remind',
                        icon: Icons.notifications_rounded,
                        onPressed: _submitting ? null : _requestPayment,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: _SolidButton(
                      label: 'Mark as Paid',
                      loading: _submitting,
                      onPressed: _submitting ? null : _confirmAndSettle,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Debt detail sheet sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _SheetAvatar extends StatelessWidget {
  final String name;
  const _SheetAvatar({required this.name});

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          initial,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }
}

class _OutlineButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  const _OutlineButton({required this.label, this.icon, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SolidButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onPressed;
  const _SolidButton(
      {required this.label, this.loading = false, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: onPressed == null
              ? AppColors.charcoal.withValues(alpha: 0.4)
              : AppColors.charcoal,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }
}
