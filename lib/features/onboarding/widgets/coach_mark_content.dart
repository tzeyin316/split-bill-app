import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

/// Shared content bubble rendered inside every TutorialCoachMark
/// TargetContent, so all coach marks across the app look consistent
/// instead of each screen styling its own.
class CoachMarkContent extends StatelessWidget {
  final String title;
  final String description;
  final int? step;
  final int? totalSteps;
  final String hint;

  const CoachMarkContent({
    super.key,
    required this.title,
    required this.description,
    this.step,
    this.totalSteps,
    this.hint = 'Tap to continue',
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (step != null && totalSteps != null) ...[
          Text(
            'STEP $step OF $totalSteps',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          description,
          style: TextStyle(
            fontSize: 13,
            color: Colors.white.withValues(alpha: 0.85),
            height: 1.4,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          hint,
          style: TextStyle(
            fontSize: 11,
            fontStyle: FontStyle.italic,
            color: Colors.white.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}
