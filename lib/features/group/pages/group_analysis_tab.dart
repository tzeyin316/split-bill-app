// lib/features/group/pages/group_analysis_tab.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../controllers/analysis_controller.dart';
import '../widgets/analysis_filter_bar.dart' as filter_bar;
import '../widgets/analysis_pie_chart.dart' as pie_chart;
import '../widgets/analysis_category_breakdown.dart' as breakdown;

class GroupAnalysisTab extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final double bottomPadding;
  // Demo-tour hand-off — called once this tab's own coach mark steps are
  // done, so the parent (GroupDetailPage) can continue into the "more
  // options" explainer. Only ever fires for the demo group.
  final VoidCallback? onTourFinished;

  const GroupAnalysisTab({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.bottomPadding,
    this.onTourFinished,
  });

  @override
  State<GroupAnalysisTab> createState() => GroupAnalysisTabState();
}

// Public state so GroupDetailPage can call reload() via GlobalKey
class GroupAnalysisTabState extends State<GroupAnalysisTab>
    with AutomaticKeepAliveClientMixin {
  late final AnalysisController _ctrl;

  // Coach mark targets — see showCoachMarkTutorial() below. Only ever used
  // for the demo group, continuing the tour handed off from
  // GroupActivityTab/GroupDetailPage's earlier steps. This is the tour's
  // final leg, so it ends the whole tour rather than handing off further.
  final _monthSelectorKey = GlobalKey();
  final _periodDropdownKey = GlobalKey();
  final _personToggleKey = GlobalKey();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ctrl = AnalysisController();
    _ctrl.init(widget.groupId);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// Called by GroupDetailPage whenever data may have changed
  /// (expense added, edited, deleted, or user switches to this tab).
  void reload() => _ctrl.init(widget.groupId);

  // ── Coach mark tutorial (demo group only) ─────────────────────────────────
  void showCoachMarkTutorial() {
    if (widget.groupId != DemoDataController.demoGroupId) return;
    if (!mounted) return;
    // Unlike the chart/breakdown below it, the filter bar is rendered
    // unconditionally (above the loading/error/empty states), so there's
    // no need to wait on _ctrl here.
    WidgetsBinding.instance.addPostFrameCallback((_) => _showCoachMark());
  }

  void _showCoachMark() {
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'analysis_month',
          keyTarget: _monthSelectorKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => CoachMarkContent(
                title: 'Browse by month',
                description: 'Use the arrows, or tap the date itself, to step '
                    'through months and see spending from any period.',
                hint: 'Tap anywhere to continue',
                onClose: controller.skip,
              ),
            ),
          ],
        ),
        TargetFocus(
          identify: 'analysis_period',
          keyTarget: _periodDropdownKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => CoachMarkContent(
                title: 'Change the view',
                description:
                    'Switch between Monthly, Annually, a custom Period, '
                    'or All time.',
                hint: 'Tap anywhere to continue',
                onClose: controller.skip,
              ),
            ),
          ],
        ),
        TargetFocus(
          identify: 'analysis_toggle',
          keyTarget: _personToggleKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => CoachMarkContent(
                title: 'Group vs My Share',
                description:
                    'Group shows everyone\'s spending combined. My Share '
                    'narrows it down to just the portion that\'s yours.',
                hint: 'Tap anywhere to finish',
                onClose: controller.skip,
              ),
            ),
          ],
        ),
      ],
      hideSkip: true,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      onFinish: () => _finishAnalysisSteps(),
      onSkip: () {
        _finishAnalysisSteps();
        return true;
      },
    ).show(context: context);
  }

  /// This tab's own steps are done, but the tour isn't over yet — hand off
  /// to GroupDetailPage so it can spotlight the "more options" menu next.
  void _finishAnalysisSteps() {
    if (!mounted) return;
    widget.onTourFinished?.call();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ChangeNotifierProvider<AnalysisController>.value(
      value: _ctrl,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 10, 16, widget.bottomPadding + 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              filter_bar.AnalysisFilterBar(
                leftSelectorKey: _monthSelectorKey,
                periodDropdownKey: _periodDropdownKey,
                personToggleKey: _personToggleKey,
              ),
              const SizedBox(height: 8),
              Consumer<AnalysisController>(
                builder: (context, ctrl, _) {
                  if (ctrl.loading) return const _LoadingState();
                  if (ctrl.error != null) {
                    return _ErrorState(
                      message: ctrl.error!,
                      onRetry: () => ctrl.init(widget.groupId),
                    );
                  }

                  // Empty state — no card, just icon + message
                  if (ctrl.grandTotal == 0) {
                    return const _EmptyState();
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Pie chart — white card background
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: pie_chart.AnalysisPieChart(
                            baseCurrency: widget.baseCurrency),
                      ),

                      const SizedBox(height: 8),

                      // Category breakdown
                      breakdown.AnalysisCategoryBreakdown(
                          baseCurrency: widget.baseCurrency),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Empty state ───────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 260,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bar_chart_rounded,
              size: 52,
              color: AppColors.textSecondary.withOpacity(0.35),
            ),
            const SizedBox(height: 12),
            const Text(
              'No expenses for this period',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Loading ───────────────────────────────────────────────────────────────────

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 160,
      child: Center(
        child:
            CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
      ),
    );
  }
}

// ── Error ─────────────────────────────────────────────────────────────────────

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 160,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSecondary),
                textAlign: TextAlign.center),
            const SizedBox(height: 10),
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry',
                  style: TextStyle(color: AppColors.primary)),
            ),
          ],
        ),
      ),
    );
  }
}
