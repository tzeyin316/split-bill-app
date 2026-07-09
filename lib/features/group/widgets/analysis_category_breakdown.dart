// lib/features/group/widgets/analysis_category_breakdown.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../controllers/analysis_controller.dart';
import '../../../core/theme/app_theme.dart';
import 'analysis_colors.dart';

class AnalysisCategoryBreakdown extends StatelessWidget {
  final String baseCurrency;
  const AnalysisCategoryBreakdown({super.key, required this.baseCurrency});

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<AnalysisController>();
    final totals = ctrl.categoryTotals;
    final grand = ctrl.grandTotal;

    if (totals.isEmpty || grand == 0) return const SizedBox.shrink();

    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: List.generate(sorted.length, (i) {
          final e = sorted[i];
          final pct = grand > 0 ? e.value / grand : 0.0;
          final isLast = i == sorted.length - 1;
          return _CategoryRow(
            rank: i,
            category: e.key,
            amount: e.value,
            pct: pct,
            currency: baseCurrency,
            showDivider: !isLast,
          );
        }),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final int rank;
  final String category;
  final double amount;
  final double pct;
  final String currency;
  final bool showDivider;

  const _CategoryRow({
    required this.rank,
    required this.category,
    required this.amount,
    required this.pct,
    required this.currency,
    required this.showDivider,
  });

  @override
  Widget build(BuildContext context) {
    final color = rankColor(rank);
    final pctInt = (pct * 100).round();

    return Column(
      children: [
        Padding(
          // Tighter vertical padding
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              // Percentage badge — smaller
              Container(
                width: 40,
                height: 22,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(5),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$pctInt%',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Category name — smaller font
              Expanded(
                child: Text(
                  category,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),

              // Amount — bold
              Text(
                '$currency ${_fmt(amount)}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        if (showDivider)
          const Divider(
            height: 1,
            thickness: 1,
            indent: 14,
            endIndent: 14,
            color: Color(0xFFF2F2F2),
          ),
      ],
    );
  }

  String _fmt(double v) {
    final s = v.toStringAsFixed(2);
    final parts = s.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (m) => ',',
    );
    return '$intPart.${parts[1]}';
  }
}
