// lib/features/group/widgets/analysis_pie_chart.dart
//
// Layout: legend list on the left | donut chart on the right
// No connector lines — legend handles label display cleanly.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import '../controllers/analysis_controller.dart';
import '../../../core/theme/app_theme.dart';
import 'analysis_colors.dart';

class _SliceData {
  final String name;
  final double value;
  final double pct;
  final Color color;
  const _SliceData({
    required this.name,
    required this.value,
    required this.pct,
    required this.color,
  });
}

String _shortName(String cat) {
  const map = {
    'Food & Beverages': 'Food & Bev.',
    'Transport & Petrol': 'Transport',
    'Shopping': 'Shopping',
    'Entertainment': 'Entertain.',
    'Groceries': 'Groceries',
    'Utilities': 'Utilities',
    'Medical & Health': 'Medical',
    'Travel': 'Travel',
    'Others': 'Others',
  };
  return map[cat] ?? cat;
}

class AnalysisPieChart extends StatelessWidget {
  final String baseCurrency;
  const AnalysisPieChart({super.key, required this.baseCurrency});

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<AnalysisController>();
    final totals = ctrl.categoryTotals;
    final grand = ctrl.grandTotal;

    if (totals.isEmpty || grand == 0) {
      return const SizedBox(
        height: 140,
        child: Center(
          child: Text('No expenses',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        ),
      );
    }

    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final slices = List.generate(sorted.length, (i) {
      final pct = sorted[i].value / grand * 100;
      return _SliceData(
        name: _shortName(sorted[i].key),
        value: sorted[i].value,
        pct: pct,
        color: rankColor(i),
      );
    });

    return SizedBox(
      height: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // ── Full-width donut ──────────────────────────────────────────────
          SfCircularChart(
            margin: EdgeInsets.zero,
            series: <CircularSeries<_SliceData, String>>[
              DoughnutSeries<_SliceData, String>(
                dataSource: slices,
                xValueMapper: (d, _) => d.name,
                yValueMapper: (d, _) => d.value,
                pointColorMapper: (d, _) => d.color,
                strokeColor: Colors.white,
                strokeWidth: 2,
                innerRadius: '55%',
                radius: '80%',
                animationDuration: 0,
                enableTooltip: false,
                dataLabelSettings: const DataLabelSettings(
                  isVisible: false,
                ),
              ),
            ],
          ),
          // ── Centre label ──────────────────────────────────────────────────
          _CentreLabel(
            baseCurrency: baseCurrency,
            grand: grand,
          ),
        ],
      ),
    );
  }
}

// ── Centre label ──────────────────────────────────────────────────────────────

class _CentreLabel extends StatelessWidget {
  final String baseCurrency;
  final double grand;
  const _CentreLabel({required this.baseCurrency, required this.grand});

  String _fmt(double v) {
    if (v >= 1000) {
      return v
          .toStringAsFixed(0)
          .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
    }
    return v.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Total',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          '$baseCurrency ${_fmt(grand)}',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
