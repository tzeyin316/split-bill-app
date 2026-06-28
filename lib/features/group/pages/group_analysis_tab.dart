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
  State<GroupAnalysisTab> createState() => _GroupAnalysisTabState();
}

class _GroupAnalysisTabState extends State<GroupAnalysisTab>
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ChangeNotifierProvider<AnalysisController>.value(
      value: _ctrl,
      child: SafeArea(
        child: SingleChildScrollView(
          // Tighter top/bottom padding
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
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Pie chart — tighter top gap
                      pie_chart.AnalysisPieChart(
                          baseCurrency: widget.baseCurrency),

                      const SizedBox(height: 4),

                      // Total spend
                      _TotalCard(
                        baseCurrency: widget.baseCurrency,
                        grand: ctrl.grandTotal,
                        myShareOnly: ctrl.filter.myShareOnly,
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

// ── Total spend card ──────────────────────────────────────────────────────────

class _TotalCard extends StatelessWidget {
  final String baseCurrency;
  final double grand;
  final bool myShareOnly;

  const _TotalCard({
    required this.baseCurrency,
    required this.grand,
    required this.myShareOnly,
  });

  String _fmt(double v) {
    final s = v.toStringAsFixed(2);
    final parts = s.split('.');
    final intPart =
        parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
    return '$intPart.${parts[1]}';
  }

  @override
  Widget build(BuildContext context) {
    if (grand == 0) return const SizedBox.shrink();

    // Light orange tint background, orange border, no shadow
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.primaryLight, width: 1.2),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            myShareOnly ? 'My total spend' : 'Total spend',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.primaryDark,
            ),
          ),
          Text(
            '$baseCurrency ${_fmt(grand)}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDark,
            ),
          ),
        ],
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
