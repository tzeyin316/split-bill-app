// lib/features/group/widgets/analysis_pie_chart.dart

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

    final labelCount = slices.where((s) => s.pct >= 1.5).length;
    // Taller canvas = more room for Syncfusion to shift labels vertically
    final chartHeight = 280.0 + ((labelCount - 4).clamp(0, 5) * 16.0);

    return SizedBox(
      height: chartHeight,
      child: SfCircularChart(
        margin: EdgeInsets.zero,
        series: <CircularSeries<_SliceData, String>>[
          PieSeries<_SliceData, String>(
            dataSource: slices,
            xValueMapper: (d, _) => d.name,
            yValueMapper: (d, _) => d.value,
            pointColorMapper: (d, _) => d.color,
            // No stroke — removes white borders between slices
            strokeWidth: 0,
            // Slightly bigger pie than before
            radius: '48%',
            startAngle: 0,
            endAngle: 360,
            animationDuration: 0,
            enableTooltip: false,
            // Use dataLabelMapper so Syncfusion owns the label layout —
            // avoids the builder-widget-collapse issue that hides labels.
            // Label text = "Name\nX.X%" — Syncfusion wraps on \n naturally.
            dataLabelMapper: (d, _) {
              if (d.pct < 1.5) return '';
              return '${d.name}\n${d.pct.toStringAsFixed(1)}%';
            },
            dataLabelSettings: DataLabelSettings(
              isVisible: true,
              labelPosition: ChartDataLabelPosition.outside,
              connectorLineSettings: const ConnectorLineSettings(
                type: ConnectorType.curve,
                length: '25%',
              ),
              labelIntersectAction: LabelIntersectAction.shift,
              overflowMode: OverflowMode.none,
              useSeriesColor: false,
              textStyle: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: Color(0xFF333333),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
