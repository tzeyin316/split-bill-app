import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

class GroupAnalysisTab extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, bottomPadding),
        child: const Center(
          child: Text('Analysis — coming soon',
              style: TextStyle(
                  fontSize: 14, color: AppColors.textSecondary)),
        ),
      ),
    );
  }
}
