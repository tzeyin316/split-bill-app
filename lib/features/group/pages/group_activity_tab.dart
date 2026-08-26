import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/receipt_scan_api.dart';
import '../../../data/services/sync_service.dart';
import '../../../models/receipt_scan_result_model.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../../tax/controllers/tax_controller.dart';
import '../controllers/expense_controller.dart';
import '../controllers/group_controller.dart';
import '../controllers/payment_controller.dart';
import 'expense_sheet.dart';
import 'expense_detail_page.dart';
import 'payment_sheet.dart';
import '../widgets/expense_form_widgets.dart';
import '../../../core/widgets/info_tooltip.dart';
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
  final VoidCallback? onDataChanged;
  // Fires true when the receipt-scan loading overlay appears, false when it
  // clears. Lets the parent (e.g. GroupDetailPage) disable the bottom tab
  // bar for the duration so it can't be tapped mid-scan.
  final ValueChanged<bool>? onLoadingOverlayChanged;
  // Demo-tour hand-off — called once the first-expense step's detail page
  // has been shown and dismissed, so the parent can spotlight the Analysis
  // nav item next. Only ever fires for the demo group.
  final VoidCallback? onContinueTourToAnalysis;

  const GroupActivityTab({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.baseCurrency,
    required this.bottomPadding,
    this.onDataChanged,
    this.onLoadingOverlayChanged,
    this.onContinueTourToAnalysis,
  });

  @override
  State<GroupActivityTab> createState() => GroupActivityTabState();
}

class GroupActivityTabState extends State<GroupActivityTab> {
  bool _loading = true;
  String? _error;

  List<_FeedItem> _feed = [];

  // member_id → display_name (needed for detail/edit sheets)
  Map<String, String> _memberMap = {};

  _ActivityFilter _activeFilter = _ActivityFilter.all;

  // Coach mark targets — see showCoachMarkTutorial() below. Only ever used
  // for the demo group, continuing the tour handed off from
  // GroupHomeTab/GroupDetailPage's earlier steps.
  final _addButtonKey = GlobalKey();
  final _firstExpenseKey = GlobalKey();

  // Add-sheet option keys — only populated while the tour's own copy of the
  // sheet is open (see _showAddSheetForTour), so each row can be spotlighted
  // and explained one at a time.
  final _uploadCameraKey = GlobalKey();
  final _manualOptionKey = GlobalKey();
  final _paymentOptionKey = GlobalKey();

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

  /// "Skip Tutorial" from any step here ends the whole tour and drops
  /// straight back to Group List — not just this one step.
  void _endTourEarly() {
    if (!mounted) return;
    DemoDataController.instance.end();
    CoachMarkController.instance.markSeen(CoachMarkController.groupList);
    // popUntil() reverses the exiting route's AnimationController
    // synchronously, which notifies the Overlay's opacity listeners and
    // tries to rebuild it — fatal if called while TutorialCoachMarkWidget
    // (itself hosted in an Overlay) is still mid-build/mid-teardown from
    // this very onSkip callback. Defer a frame so the coach mark's own
    // build has fully settled first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    });
  }

  // ── Coach mark tutorial (demo group only) ─────────────────────────────────
  void showCoachMarkTutorial() {
    if (widget.groupId != DemoDataController.demoGroupId) return;
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showCoachMark());
  }

  void _showCoachMark() {
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'activity_add',
          keyTarget: _addButtonKey,
          shape: ShapeLightFocus.RRect,
          radius: 16,
          // Tap anywhere — overlay or the button itself — just advances
          // the tour. The button's real onTap never fires from here;
          // opening the sheet happens below in onFinish instead.
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Add New Record',
                description: 'Record a new expense or payment from here.',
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
      // Reaching the end of this step — from a tap anywhere, not a real
      // button press — opens the actual sheet and continues the tour
      // inside it.
      onFinish: () => _showAddSheetForTour(),
      onSkip: () {
        _endTourEarly();
        return true;
      },
    ).show(context: context);
  }

  // ── Tour: walk through the add-sheet options ──────────────────────────────

  /// Opens the real _AddSheet (bypassing the demo-group block that
  /// _showAddSheet applies) purely so its rows exist on screen to spotlight.
  /// Row taps are no-ops here — this step is a walkthrough, not a live
  /// action, so nothing should actually launch the camera/picker/forms
  /// against the demo group.
  void _showAddSheetForTour() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _AddSheet(
        onExpenseTap: (_) {},
        onPaymentTap: () {},
        uploadCameraKey: _uploadCameraKey,
        manualKey: _manualOptionKey,
        paymentKey: _paymentOptionKey,
      ),
    );
    // Same 300ms rule as every other bottom-sheet coach mark in this app —
    // position measurement is unreliable until the sheet's entrance
    // animation settles.
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _showUploadCameraCoachMark();
    });
  }

  // Stage 1 — Upload Image + Take a Photo, spotlighted together as one
  // combined step (they're two ways to the same AI-scan flow, so one
  // explanation covers both). Non-moving: zero-duration focus/unfocus and
  // no pulse, straight cut onto the target.
  void _showUploadCameraCoachMark() {
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'sheet_upload_camera',
          keyTarget: _uploadCameraKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          paddingFocus: 2,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Scan a receipt',
                description:
                    'Upload or take a photo of your receipt. AI will extract the details for you.',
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
      onFinish: () => _showManualOptionCoachMark(),
      onSkip: () {
        _endTourEarly();
        return true;
      },
    ).show(context: context);
  }

  // Stage 2 — Manual Record only. Finishing this spotlight closes the add
  // sheet and pushes the real Add Expense wizard in tour mode (see
  // AddExpensePage's tourMode/onTourFinished/onTourSkip) so it can be
  // explained section-by-section without requiring any real input — see
  // that page for how it drives its own steps. Record Payment is
  // deliberately not chained onto this step anymore; it's resumed
  // separately once the wizard's tour hands control back (see
  // _continueTourToPaymentOption below).
  void _showManualOptionCoachMark() {
    if (!mounted) return;

    // Held in a variable (not constructed inline) so proceed() below
    // can call finish() on it — see the comment there for why.
    late TutorialCoachMark tutorial;

    // Tap anywhere — overlay or the row itself — runs the exact same
    // hand-off, via whichever of onClickTarget/onClickOverlay below fires.
    void proceed() {
      // Pop (closing the add sheet) and push both need to happen after
      // this frame — popping synchronously here hits the same "setState
      // during build" crash as _endTourEarly's popUntil, since we're
      // still inside TutorialCoachMarkWidget's own build/teardown at this
      // point. Deferring only the push (and popping immediately) was the
      // bug — the pop needs deferring too.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Remove this coach mark's overlay BEFORE popping the sheet that
        // contains its own target. After a tap the package keeps the
        // overlay alive for the whole unFocusAnimationDuration (700ms),
        // rebuilding every frame — and each rebuild of its
        // _buildContents() re-measures the target's GlobalKey. The
        // sheet's exit (~250ms) unmounts _manualOptionKey well inside
        // that window, getTargetCurrent() throws
        // NotFoundTargetException, and the package's handler for that
        // during build is skip() — firing onSkip → _endTourEarly() as
        // if the user tapped Skip Tutorial, tearing the whole tour down
        // to Group List. finish() detaches the overlay now, so nothing
        // is left alive to re-measure the dying key. (finish() also
        // invokes onFinish — deliberately not set on this instance, so
        // don't add one without revisiting this.)
        tutorial.finish();
        Navigator.pop(context); // close the add sheet
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AddExpensePage(
              groupId: widget.groupId,
              baseCurrency: widget.baseCurrency,
              entryType: 'manual',
              onSaved: () {},
              tourMode: true,
              onTourFinished: _continueTourToPaymentOption,
              onTourSkip: _endTourEarly,
            ),
          ),
        );
      });
    }

    tutorial = TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'sheet_manual',
          keyTarget: _manualOptionKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          paddingFocus: 2,
          // Tap anywhere — overlay or the row itself — proceeds the same
          // way; the row's real onTap never fires from here.
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Manual Record',
                description: "Fill in the expense manually.",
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
      onClickTarget: (target) {
        if (target.identify == 'sheet_manual') proceed();
      },
      onClickOverlay: (target) {
        if (target.identify == 'sheet_manual') proceed();
      },
      onSkip: () {
        _endTourEarly();
        return true;
      },
    );
    tutorial.show(context: context);
  }

  /// Called once AddExpensePage's own tourMode walkthrough finishes and
  /// pops itself. Reopens the add sheet and jumps straight to Record
  /// Payment, skipping upload/camera/manual since those are already
  /// covered.
  void _continueTourToPaymentOption() {
    if (!mounted) return;
    // This fires as AddExpensePage's onTourFinished callback, which —
    // same as that page's own Navigator.pop() — completes as soon as
    // pop() is *called*, not once its slide transition actually finishes
    // (see _continueTourToAnalysis in group_detail_page.dart for the same
    // issue). Opening a brand new bottom sheet immediately, while that pop
    // is still animating, is what left _paymentOptionKey without a stable
    // position to measure a moment later ("It was not possible to obtain
    // target position (sheet_payment)"). Give the pop time to settle
    // before opening the sheet at all, then the usual 300ms for the
    // sheet's own entrance animation before measuring its row.
    Future.delayed(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => _AddSheet(
          onExpenseTap: (_) {},
          onPaymentTap: () {},
          uploadCameraKey: _uploadCameraKey,
          manualKey: _manualOptionKey,
          paymentKey: _paymentOptionKey,
        ),
      );
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) _showPaymentOptionCoachMark();
      });
    });
  }

  // Stage 3 — Record Payment only, resumed after the Add Expense wizard's
  // own tour hands control back via _continueTourToPaymentOption above.
  // Finishing this step opens AddPaymentPage in its own tour mode (see
  // that page's _showTourCoachMarks) rather than jumping straight to the
  // first-expense spotlight — see onFinish below.
  void _showPaymentOptionCoachMark() {
    if (!mounted) return;

    // Same variable-held pattern as _showManualOptionCoachMark — see the
    // finish() comment in proceed() below.
    late TutorialCoachMark tutorial;

    // Tap anywhere — overlay or the row itself — runs the exact same
    // hand-off, via whichever of onClickTarget/onClickOverlay below fires.
    void proceed() {
      // Same two fixes as Manual Record above: pop and push both
      // deferred past this frame (popping synchronously here, still
      // inside TutorialCoachMarkWidget's own build, crashes), and
      // finish() called first so this coach mark's overlay is gone
      // before the sheet holding _paymentOptionKey unmounts — otherwise
      // the still-animating overlay re-measures the dead key,
      // NotFoundTargetException fires the package's skip() → onSkip →
      // _endTourEarly(), dropping the whole tour back to Group List.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        tutorial.finish();
        Navigator.pop(context); // close the add sheet
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AddPaymentPage(
              groupId: widget.groupId,
              baseCurrency: widget.baseCurrency,
              onSaved: () {},
              tourMode: true,
              // Payment tour's own last-step finish pops itself, landing
              // back here on the Activity tab, then hands off to the
              // next step in this tab's tour — same handoff shape as
              // _continueTourToPaymentOption above.
              onTourFinished: _showFirstExpenseCoachMark,
              onTourSkip: _endTourEarly,
            ),
          ),
        );
      });
    }

    tutorial = TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'sheet_payment',
          keyTarget: _paymentOptionKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          paddingFocus: 2,
          // Tap anywhere — overlay or the row itself — proceeds the same
          // way; the row's real onTap never fires from here.
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Record Payment',
                description: "Record a payment transfer between members.",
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
      onClickTarget: (target) {
        if (target.identify == 'sheet_payment') proceed();
      },
      onClickOverlay: (target) {
        if (target.identify == 'sheet_payment') proceed();
      },
      onSkip: () {
        _endTourEarly();
        return true;
      },
    );
    tutorial.show(context: context);
  }

  // ── Tour: point out the first expense card ────────────────────────────────
  // Purely explanatory now — doesn't navigate into ExpenseDetailPage at
  // all. Tap anywhere (including the card itself) just moves on.

  void _showFirstExpenseCoachMark() async {
    if (!mounted) return;
    final firstExpense = _feed.where((i) => i.isExpense).firstOrNull;
    if (firstExpense == null) {
      widget.onContinueTourToAnalysis?.call();
      return;
    }

    // This step is reached right after a full-page pop (from the payment
    // tour) or a bottom-sheet close — both are still mid-transition on the
    // very next frame. Measuring _firstExpenseKey's position before that
    // settles is what caused the spotlight to render offset; same 300ms
    // rule used everywhere else in this tour.
    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'first_expense',
          keyTarget: _firstExpenseKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: '',
                description: 'Tap a record to view the full details.',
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
      onFinish: () => widget.onContinueTourToAnalysis?.call(),
      onSkip: () {
        _endTourEarly();
        return true;
      },
    ).show(context: context);
  }

  /// Pull-to-refresh handler. [_load] alone only re-reads local SQLite, so
  /// refreshing here would show the same stale rows offline just synced.
  /// Pushes/pulls the expense + payment domain first — not group/member/
  /// profile, this tab's refresh is scoped to the activity feed — then
  /// reloads from local.
  Future<void> _refresh() async {
    await SyncService.instance.syncActivity(widget.groupId);
    if (mounted) await _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // ── Members ───────────────────────────────────────────────────────────
      // All-inclusive (includes 'left') — a departed member's historical
      // activity still needs their name to resolve correctly. They just
      // can't be picked for a *new* expense or payment (enforced in those
      // forms, not here).
      final membersRaw =
          await GroupController.instance.getAllMembersByGroup(widget.groupId);

      final memberMap = <String, String>{};
      for (final m in membersRaw) {
        final mid = m['member_id'] as String;
        memberMap[mid] = (m['display_name'] as String?) ?? 'Unknown';
      }

      // ── Expenses ──────────────────────────────────────────────────────────
      final expensesRaw =
          await ExpenseController.instance.getExpensesByGroup(widget.groupId);

      // ── Payments ──────────────────────────────────────────────────────────
      final paymentsRaw =
          await PaymentController.instance.getPaymentsByGroup(widget.groupId);

      // ── Build feed ────────────────────────────────────────────────────────
      final items = <_FeedItem>[];

      for (final e in expensesRaw) {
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

      for (final p in paymentsRaw) {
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
    bool changed = false;

    final result = await Navigator.push<dynamic>(
      context,
      MaterialPageRoute(
        builder: (_) => ExpenseDetailPage(
          item: args,
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          memberMap: _memberMap,
          onUpdated: () {
            changed = true;
            widget.onDataChanged?.call(); // refresh home + analysis in bg
          },
          onDeleted: () {
            changed = true;
            widget.onDataChanged?.call();
          },
        ),
      ),
    );

    // User is back — now reload activity list if anything changed
    if (changed && mounted) await _load();

    // If the detail page returned an ExpenseEditRequest, push the edit page.
    if (result is ExpenseEditRequest && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AddExpensePage(
            groupId: widget.groupId,
            baseCurrency: widget.baseCurrency,
            entryType: 'manual',
            // Same callback the add flows use (_handleAddExpenseTap) —
            // reloads the activity list, notifies the parent (home +
            // analysis reload), and refreshes TaxController. This used to
            // be its own inline closure that only did the middle one of
            // those three, which is how the tax page ended up missing
            // edits: the two implementations quietly drifted apart.
            onSaved: _onExpenseSaved,
            editSeed: (result).seed,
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

    bool changed = false;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentDetailPage(
          item: args,
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          memberMap: _memberMap,
          onUpdated: () {
            changed = true;
            widget.onDataChanged?.call();
          },
          onDeleted: () {
            changed = true;
            widget.onDataChanged?.call();
          },
        ),
      ),
    );
    if (changed && mounted) await _load();
  }

  // ── Add sheet ────────────────────────────────────────────────────────────────

  void _showAddSheet() {
    if (widget.groupId == DemoDataController.demoGroupId) {
      // Everything past this sheet (image picking, receipt scanning,
      // AddExpensePage's Save) ends in a real write keyed to whatever
      // groupId it's given — which would try to insert against a group
      // that doesn't actually exist. Stopping here, before any of that
      // starts, is simpler and safer than trying to block every exit
      // point of that flow individually.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('This is a demo group — adding isn\'t available here.')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddSheet(
        onExpenseTap: _handleAddExpenseTap,
        onPaymentTap: _handleAddPaymentTap,
      ),
    );
  }

  /// 'manual' skips straight to a blank form. 'upload'/'camera' pick and
  /// scan the receipt right here — while still on the activity tab — and
  /// only push [AddExpensePage] once that's done, already filled in.
  Future<void> _handleAddExpenseTap(String type) async {
    Navigator.pop(context); // close the bottom sheet first

    if (type == 'manual') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AddExpensePage(
            groupId: widget.groupId,
            baseCurrency: widget.baseCurrency,
            entryType: type,
            onSaved: _onExpenseSaved,
          ),
        ),
      );
      if (mounted) await _load();
      return;
    }

    final picker = ImagePicker();
    XFile? file;
    try {
      file = await picker.pickImage(
        source: type == 'camera' ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 85,
      );
    } catch (e, st) {
      // Previously unwrapped — if pickImage threw (permissions, an
      // unsupported format, a not-yet-downloaded iCloud photo, etc.) this
      // failed completely silently: no snackbar, stuck on the activity
      // tab, nothing in the terminal to go on.
      debugPrint('[group_activity_tab] image pick failed: $e\n$st');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Could not open the picker. Please try again.')),
        );
      }
      return;
    }
    if (file == null || !mounted) {
      debugPrint('[group_activity_tab] image pick cancelled by user');
      return; // user cancelled — stay put
    }
    // `file` itself is a mutable local, so the null-check above doesn't
    // stay promoted inside the MaterialPageRoute builder closure below
    // (the analyzer can't prove it isn't reassigned before that runs).
    // Binding it to a final here fixes that at the source instead of
    // sprinkling `!` at each use.
    final XFile receiptFile = file;
    debugPrint(
        '[group_activity_tab] picked receipt image: ${receiptFile.path}');

    // Model picker is hidden for now — go straight to Gemini instead of
    // asking. The picker sheet (_pickScanModel / _ModelPickerSheet) is left
    // in place below, unused, so it's a one-line swap to bring it back:
    //   final ReceiptScanModel? scanModel = await _pickScanModel();
    //   if (scanModel == null || !mounted) {
    //     debugPrint('[group_activity_tab] model selection cancelled by user');
    //     return;
    //   }
    const ReceiptScanModel scanModel = ReceiptScanModel.gemini;

    ReceiptScanResult? scanResult;
    _setAddingExpense(true);
    try {
      final bytes = await File(receiptFile.path).readAsBytes();
      debugPrint('[group_activity_tab] image size: ${bytes.length} bytes');
      final mimeType = _mimeTypeFor(receiptFile.path);
      debugPrint('[group_activity_tab] detected mimeType: $mimeType '
          '(extension: ${receiptFile.path.split('.').last})');
      debugPrint('[group_activity_tab] scanning with model: '
          '${scanModel.value}');
      scanResult = await ReceiptScanApi.scanReceipt(
        imageBytes: bytes,
        mimeType: mimeType,
        model: scanModel,
      );
      debugPrint('[group_activity_tab] scan succeeded — '
          'description="${scanResult.description}", '
          'total=${scanResult.totalAmount}, '
          'items=${scanResult.items.length}, taxes=${scanResult.taxes.length}');
    } on ReceiptScanException catch (e) {
      debugPrint(
          '[group_activity_tab] scan failed (ReceiptScanException): ${e.message}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(e.message), duration: const Duration(seconds: 6)),
        );
      }
    } catch (e, st) {
      debugPrint('[group_activity_tab] scan failed (unexpected): $e\n$st');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Could not read the receipt. Please enter the details manually.'),
            duration: Duration(seconds: 6),
          ),
        );
      }
    } finally {
      _setAddingExpense(false);
    }
    if (!mounted) return;

    debugPrint('[group_activity_tab] navigating to AddExpensePage '
        '(scanResult: ${scanResult != null ? "present" : "null"})');

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddExpensePage(
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          entryType: type,
          // Only attach the picked image when the scan actually succeeded —
          // on failure we don't want a receipt silently carried into Step 3
          // and uploaded despite every field being empty.
          initialReceiptPath: scanResult != null ? receiptFile.path : null,
          initialScan: scanResult,
          onSaved: _onExpenseSaved,
        ),
      ),
    );
    if (mounted) await _load();
  }

  /// Shows the AI-model picker card right after an image is picked/captured.
  /// Returns null if the user dismisses it without choosing — callers treat
  /// that the same as cancelling the image pick itself.
  Future<ReceiptScanModel?> _pickScanModel() {
    return showModalBottomSheet<ReceiptScanModel>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ModelPickerSheet(),
    );
  }

  void _onExpenseSaved() {
    _load();
    widget.onDataChanged?.call();
    TaxController.instance.load();
  }

  Future<void> _handleAddPaymentTap() async {
    Navigator.pop(context); // close the bottom sheet first
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddPaymentPage(
          groupId: widget.groupId,
          baseCurrency: widget.baseCurrency,
          onSaved: () => _load(),
        ),
      ),
    );
  }

  // Notifies the parent (GroupDetailPage) so it can show the loading
  // overlay full-screen — including over the floating nav — rather than
  // drawing one scoped to just this tab's bounds.
  void _setAddingExpense(bool value) {
    if (!mounted) return;
    widget.onLoadingOverlayChanged?.call(value);
  }

  String _mimeTypeFor(String path) {
    final ext = path.split('.').last.toLowerCase();
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator(
          color: AppColors.primary,
          backgroundColor: AppColors.surface,
          onRefresh: _refresh,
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
                          // Coach mark target — the topmost expense card in
                          // the feed (see showCoachMarkTutorial() above),
                          // found fresh each build so it stays correct if
                          // the feed changes.
                          final isFirstExpenseCard = item.isExpense &&
                              item.id ==
                                  filtered
                                      .where((f) => f.isExpense)
                                      .firstOrNull
                                      ?.id;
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
                                key: isFirstExpenseCard
                                    ? _firstExpenseKey
                                    : null,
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
        Positioned(
          right: 20,
          bottom: 16 + 62 + 12 + MediaQuery.of(context).padding.bottom,
          child: KeyedSubtree(
            key: _addButtonKey,
            child: _AddButton(onTap: _showAddSheet),
          ),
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

// ─────────────────────────────────────────────────────────────────────────────
// Add Sheet (moved from group_detail_page.dart — only this tab uses it)
// ─────────────────────────────────────────────────────────────────────────────

class _AddSheet extends StatelessWidget {
  final ValueChanged<String> onExpenseTap; // 'upload' | 'camera' | 'manual'
  final VoidCallback onPaymentTap;
  // Optional — only passed by the tour's _showAddSheetForTour() so these
  // can be spotlighted. Unused (and harmless) otherwise.
  final GlobalKey? uploadCameraKey;
  final GlobalKey? manualKey;
  final GlobalKey? paymentKey;

  const _AddSheet({
    required this.onExpenseTap,
    required this.onPaymentTap,
    this.uploadCameraKey,
    this.manualKey,
    this.paymentKey,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          // Section label
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Add Expense',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                        letterSpacing: 0.4)),
                SizedBox(width: 6),
                InfoTooltip(
                  iconSize: 13,
                  message:
                      'Upload or capture your receipt, AI will extract the details for you.',
                ),
              ],
            ),
          ),
          KeyedSubtree(
            key: uploadCameraKey,
            child: Column(
              children: [
                _SheetRow(
                  icon: Icons.add_photo_alternate_outlined,
                  label: 'Upload Image',
                  onTap: () => onExpenseTap('upload'),
                ),
                const _Divider(),
                _SheetRow(
                  icon: Icons.camera_alt_outlined,
                  label: 'Take a Photo',
                  onTap: () => onExpenseTap('camera'),
                ),
              ],
            ),
          ),
          const _Divider(),
          _SheetRow(
            key: manualKey,
            icon: Icons.edit_outlined,
            label: 'Manual Record',
            onTap: () => onExpenseTap('manual'),
          ),
          // Section label
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text('Add Payment',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.4)),
          ),
          _SheetRow(
            key: paymentKey,
            icon: Icons.edit_outlined,
            label: 'Record Payment',
            onTap: onPaymentTap,
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Model Picker Sheet — shown right after an image is picked/captured, before
// the scan call fires. Testing-only affordance for comparing providers; pops
// with the chosen ReceiptScanModel, or null if dismissed without a choice.
// ─────────────────────────────────────────────────────────────────────────────

class _ModelPickerSheet extends StatelessWidget {
  const _ModelPickerSheet();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          // Section label
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text('Scan With',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.4)),
          ),
          for (final model in ReceiptScanModel.values) ...[
            _SheetRow(
              icon: Icons.auto_awesome_outlined,
              label: model.label,
              onTap: () => Navigator.pop(context, model),
            ),
            if (model != ReceiptScanModel.values.last) const _Divider(),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SheetRow(
      {super.key,
      required this.icon,
      required this.label,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: AppColors.textPrimary, size: 19),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary)),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.textHint, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();
  @override
  Widget build(BuildContext context) => const Divider(
      height: 1,
      thickness: 0.8,
      indent: 20,
      endIndent: 20,
      color: AppColors.border);
}
