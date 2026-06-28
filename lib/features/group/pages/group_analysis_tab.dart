// lib/features/group/pages/group_analysis_tab.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../controllers/analysis_controller.dart';
import '../widgets/analysis_filter_bar.dart' as filter_bar;
import '../widgets/analysis_pie_chart.dart' as pie_chart;
import '../widgets/analysis_category_breakdown.dart' as breakdown;

class GroupAnalysisTab extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final double bottomPadding;

  const GroupAnalysisTab({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.bottomPadding,
  });

  @override
  State<GroupAnalysisTab> createState() => GroupAnalysisTabState();
}

// Public state so GroupDetailPage can call reload() via GlobalKey
class GroupAnalysisTabState extends State<GroupAnalysisTab>
    with AutomaticKeepAliveClientMixin {
  late final AnalysisController _ctrl;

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
              filter_bar.AnalysisFilterBar(),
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
