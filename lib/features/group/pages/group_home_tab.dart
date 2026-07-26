import 'package:flutter/material.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../controllers/group_home_controller.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/sync_service.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../../../core/widgets/info_tooltip.dart';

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
  // Fires once the demo tour's final step here (the "Mark as Paid" coach
  // mark) is dismissed by tapping through it. Lets GroupDetailPage close
  // the sheet and hand the tour off to the Activity tab. Unused outside
  // the demo group's tour.
  final VoidCallback? onTutorialFinished;

  const GroupHomeTab({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.baseCurrency,
    required this.bottomPadding,
    this.onDataChanged,
    this.onTutorialFinished,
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

  // Coach mark targets — see _maybeShowCoachMark() / _showCoachMarkTutorial().
  // Only ever used for the demo group, continuing the tour handed off from
  // GroupListPage's demo-card step.
  final _metricsKey = GlobalKey();
  final _firstDebtKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _controller.loadBalances(widget.groupId).then((_) {
      if (!mounted) return;
      // Wait for the frame the notifiers above just triggered, so the
      // metric cards and (if any) the first balance tile are actually
      // laid out before TutorialCoachMark measures their GlobalKeys.
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _maybeShowCoachMark());
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> reload() => _controller.loadBalances(widget.groupId);

  /// Pull-to-refresh only — unlike [reload] (a pure local recompute used
  /// after local edits, e.g. from GroupDetailPage), this actually fetches
  /// from Supabase first. The 4 metrics and balances shown here are derived
  /// entirely from local split/payment rows, so a plain reload() can't see
  /// another member's expense or payment made on a different device.
  /// syncActivity (not syncAll) — same expense/payment-only scope as the
  /// Activity tab's own refresh, since that's all this tab's numbers
  /// depend on; no need to also pull group/member/profile here.
  Future<void> _onPullToRefresh() async {
    await SyncService.instance.syncActivity(widget.groupId);
    await reload();
  }

  /// "Skip Tutorial" from any step here ends the whole tour and drops
  /// straight back to Group List — not just this one step.
  void _endTourEarly() {
    if (!mounted) return;
    DemoDataController.instance.end();
    CoachMarkController.instance.markSeen(CoachMarkController.groupList);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  // ── Coach mark tutorial (demo group only) ─────────────────────────────────
  //
  // Picks up right where GroupListPage's demo-card step left off. Two steps:
  //   1. The four overview cards, spotlighted together.
  //   2. The first balance in the list — described, not auto-opened. The
  //      user has to actually tap it themselves, same as any real balance,
  //      which is what surfaces the genuine "Mark as Paid" sheet (already
  //      demo-safe via _recordPayment's isDemo check above) rather than a
  //      simulated stand-in for it.
  //
  // No "seen" flag here (unlike GroupListPage's tour) — the demo group only
  // ever exists in the list while DemoDataController.isActive is true, which
  // itself only happens mid-tour, so there's no everyday-revisit case to
  // guard against. It's meant to replay every time someone lands here.

  void _maybeShowCoachMark() {
    if (widget.groupId != DemoDataController.demoGroupId) return;
    if (!mounted) return;
    _showCoachMarkTutorial();
  }

  void _showCoachMarkTutorial() {
    _showOverviewCoachMark();
  }

  void _showOverviewCoachMark() {
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'overview_metrics',
          keyTarget: _metricsKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          // Shrunk from the default (10) — the four cards span close to
          // the full width, so the default padding was spilling past
          // them left/right.
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Your overview at a glance',
                description:
                    'See your spending, the group total, and your final balance with the group.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () => _showFirstBalanceCoachMark(),
      onSkip: () {
        _endTourEarly();
        return true;
      },
    ).show(context: context);
  }

  void _showFirstBalanceCoachMark() {
    final debts = _controller.debts.value;
    if (debts.isEmpty) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'first_balance',
          keyTarget: _firstDebtKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          // Tap anywhere — overlay or the balance tile itself — just
          // advances the tour. The tile's real onTap never fires from
          // here; opening the sheet happens below in onFinish instead,
          // same pattern as GroupListPage's FAB/demo-card steps.
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Settling up',
                description:
                    'Tap a balance to view details and mark it as paid once the payment is completed.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      // Straight cut onto this step, but pulses in place once there.
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: true,
      // Reaching the end of this step — from a tap anywhere, not a real
      // tile tap — opens the exact same sheet a real balance would,
      // nothing about it is mocked up. showTutorial: true carries the
      // tour into the sheet's own "Mark as Paid" step.
      onFinish: () => _openDebtDetail(debts.first, showTutorial: true),
      onSkip: () {
        _endTourEarly();
        return true;
      },
    ).show(context: context);
  }

  void _openDebtDetail(DebtEdge debt, {bool showTutorial = false}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DebtDetailSheet(
        debt: debt,
        baseCurrency: widget.baseCurrency,
        myMemberId: _controller.myMemberId.value,
        onSettled: _recordPayment,
        onRemind: _sendReminder,
        showTutorial: showTutorial,
        onTutorialFinished: widget.onTutorialFinished,
      ),
    );
  }

  Future<void> _recordPayment(DebtEdge debt, double amount) async {
    if (widget.groupId == DemoDataController.demoGroupId) {
      // Demo group — the whole "Mark as Paid" flow above (sheet, dialog,
      // confirm) runs exactly like the real thing so it's clear how it
      // works, but nothing is actually written anywhere.
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('This is a demo — no payment was actually recorded.')),
        );
      }
      return;
    }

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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Payment recorded')),
          );
        }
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

  /// Sends the "you owe me" reminder email via the send-debt-reminder edge
  /// function. Doesn't close the sheet — unlike settling, sending a
  /// reminder isn't a terminal action, someone might send it then still
  /// want to look at the balance a moment longer.
  ///
  /// No snackbar here on success or failure — the Remind button itself
  /// shows the sent/failed state inline (see
  /// _DebtDetailSheetState._sendReminder), so errors are left to propagate
  /// rather than being caught and surfaced here.
  Future<void> _sendReminder(DebtEdge debt) async {
    if (widget.groupId == DemoDataController.demoGroupId) {
      // Demo group — same "nothing was actually sent" pattern as
      // _recordPayment above. Returns normally (i.e. treated as a
      // successful send), so the Remind button shows the same "Sent"
      // state a real reminder would.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('This is a demo — no email was actually sent.')),
        );
      }
      return;
    }

    await _controller.sendDebtReminder(
      groupId: widget.groupId,
      debt: debt,
      currency: widget.baseCurrency,
    );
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
          onRefresh: _onPullToRefresh,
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
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 10),
                    child: Text(
                      'Overview',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                          letterSpacing: 0.3),
                    ),
                  ),
                ),

                // ── Overview metrics — all four cards live under one key so
                // the tutorial can spotlight them together as a single step.
                SliverToBoxAdapter(
                  child: Container(
                    key: _metricsKey,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                    child: Column(
                      children: [
                        Row(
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
                        const SizedBox(height: 12),
                        Row(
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
                      ],
                    ),
                  ),
                ),

                // ── Debts section ────────────────────────────────────────────
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 24, 20, 10),
                    child: Text(
                      'Balances',
                      style: TextStyle(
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
                            key: i == 0 ? _firstDebtKey : null,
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
        border: Border.all(color: Colors.grey.shade200),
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
        border: Border.all(color: Colors.grey.shade200),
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
                          maxLines: 1,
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
                          maxLines: 1,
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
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

/// Local, transient states for the Remind button — never persisted.
/// A fresh _DebtDetailSheetState starts at [idle] every time the sheet is
/// opened, so "sent" never carries over to the next open even for the same
/// debt; it only lasts as long as this sheet instance stays alive.
enum _ReminderStatus { idle, sending, sent, failed }

class _DebtDetailSheet extends StatefulWidget {
  final DebtEdge debt;
  final String baseCurrency;
  final String? myMemberId;
  final Future<void> Function(DebtEdge debt, double amount) onSettled;
  final Future<void> Function(DebtEdge debt) onRemind;
  final bool showTutorial;
  final VoidCallback? onTutorialFinished;

  const _DebtDetailSheet({
    required this.debt,
    required this.baseCurrency,
    required this.myMemberId,
    required this.onSettled,
    required this.onRemind,
    this.showTutorial = false,
    this.onTutorialFinished,
  });

  @override
  State<_DebtDetailSheet> createState() => _DebtDetailSheetState();
}

class _DebtDetailSheetState extends State<_DebtDetailSheet> {
  bool _submitting = false;
  _ReminderStatus _reminderStatus = _ReminderStatus.idle;

  // Coach mark targets — see _showMarkAsPaidCoachMark() below. Only used
  // when this sheet was opened as the final step of the group-home tour.
  final _heroKey = GlobalKey();
  final _markAsPaidKey = GlobalKey();

  bool get _iAmCreditor => widget.debt.creditorId == widget.myMemberId;

  /// Hides Remind only for a pending (never joined) debtor — there's no
  /// resolvable contact info for someone who hasn't joined yet. Left
  /// (departed) members can still be reminded, same as active ones, since
  /// they may still owe money from before they left. The Postgres function
  /// re-checks this server-side too; this is a UI convenience, not the
  /// security boundary.
  bool get _canRemind => widget.debt.debtorStatus != 'pending';

  // ── Remind button appearance, driven by _reminderStatus ─────────────────

  String get _reminderLabel => switch (_reminderStatus) {
        _ReminderStatus.sent => 'Sent',
        _ReminderStatus.failed => 'Failed',
        _ReminderStatus.sending || _ReminderStatus.idle => 'Remind',
      };

  IconData get _reminderIcon => switch (_reminderStatus) {
        _ReminderStatus.sent => Icons.check_rounded,
        _ReminderStatus.failed => Icons.error_outline_rounded,
        _ReminderStatus.sending ||
        _ReminderStatus.idle =>
          Icons.notifications_rounded,
      };

  Color get _reminderColor => switch (_reminderStatus) {
        _ReminderStatus.sent => AppColors.success,
        _ReminderStatus.failed => AppColors.error,
        _ReminderStatus.sending || _ReminderStatus.idle => AppColors.primary,
      };

  /// "Skip Tutorial" here ends the whole tour and drops straight back to
  /// Group List — popUntil first also closes this sheet along the way,
  /// since it's a route on the same Navigator stack.
  void _endTourEarly() {
    if (!mounted) return;
    DemoDataController.instance.end();
    CoachMarkController.instance.markSeen(CoachMarkController.groupList);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  void initState() {
    super.initState();
    if (widget.showTutorial) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        // Let the sheet's entrance transition settle before measuring the
        // button's position — same reasoning as GroupListPage's own
        // sheet-tour steps.
        await Future.delayed(const Duration(milliseconds: 300));
        if (!mounted) return;
        _showMarkAsPaidCoachMark();
      });
    }
  }

  void _showMarkAsPaidCoachMark() {
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'balance_hero',
          keyTarget: _heroKey,
          shape: ShapeLightFocus.RRect,
          radius: 16,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: "Settlement summary",
                description:
                    'It shows who should pay, who should receive, and the amount involved.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
        TargetFocus(
          identify: 'mark_as_paid',
          keyTarget: _markAsPaidKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          // Purely explanatory this time — tap anywhere (including the
          // button itself) just dismisses. The dimmed overlay intercepts
          // the tap regardless, so the real settle flow never fires here.
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: '',
                description:
                    'Tap to confirm the payment. It will be recorded and the balance updated automatically.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      // Straight cut between steps, no grow/shrink, no pulse.
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      // Tapping through (rather than skipping) is the tour's "next" —
      // close this sheet and hand off to GroupDetailPage, which spotlights
      // the Activity tab in the bottom nav next.
      onFinish: () {
        if (mounted) Navigator.of(context).pop();
        widget.onTutorialFinished?.call();
      },
      onSkip: () {
        _endTourEarly();
        return true;
      },
    ).show(context: context);
  }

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

  /// Drives the Remind button through sending → sent/failed. "Sent" is
  /// sticky — it stays until this sheet closes (a fresh sheet always
  /// starts back at idle). "Failed" is shown briefly in red, then reverts
  /// to idle on its own so the user can try again.
  Future<void> _sendReminder() async {
    setState(() => _reminderStatus = _ReminderStatus.sending);
    try {
      await widget.onRemind(widget.debt);
      if (!mounted) return;
      setState(() => _reminderStatus = _ReminderStatus.sent);
    } catch (_) {
      if (!mounted) return;
      setState(() => _reminderStatus = _ReminderStatus.failed);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && _reminderStatus == _ReminderStatus.failed) {
          setState(() => _reminderStatus = _ReminderStatus.idle);
        }
      });
    }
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

            // ── Info tooltip, top-right above the hero section ─────────
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 20, 0),
              child: Align(
                alignment: Alignment.centerRight,
                child: InfoTooltip(
                    message:
                        'Tap Mark as Paid to record that this payment has been completed.',
                    iconSize: 15),
              ),
            ),

            // ── Hero container ────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Container(
                key: _heroKey,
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
                  if (_iAmCreditor && _canRemind) ...[
                    Expanded(
                      child: _OutlineButton(
                        label: _reminderLabel,
                        icon: _reminderIcon,
                        backgroundColor: _reminderColor,
                        loading: _reminderStatus == _ReminderStatus.sending,
                        // Disabled once sent (stays that way until the
                        // sheet closes) and disabled during the brief
                        // "Failed" display too — not just while sending.
                        onPressed: (_submitting ||
                                _reminderStatus != _ReminderStatus.idle)
                            ? null
                            : _sendReminder,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    key: _markAsPaidKey,
                    child: _SolidButton(
                      label: 'Mark as Paid',
                      loading: _submitting,
                      onPressed: (_submitting ||
                              _reminderStatus == _ReminderStatus.sending)
                          ? null
                          : _confirmAndSettle,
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
  final bool loading;
  final VoidCallback? onPressed;
  // Lets callers (e.g. the Remind button) swap in green/red for
  // sent/failed states instead of always being AppColors.primary.
  final Color? backgroundColor;
  const _OutlineButton({
    required this.label,
    this.icon,
    this.loading = false,
    this.onPressed,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 48,
        decoration: BoxDecoration(
          color: backgroundColor ?? AppColors.primary,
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
            : Row(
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
