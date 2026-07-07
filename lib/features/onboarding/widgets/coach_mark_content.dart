import 'package:flutter/material.dart';

/// Shared content bubble rendered inside every TutorialCoachMark
/// TargetContent, so all coach marks across the app look consistent
/// instead of each screen styling its own. No step counter, no separate
/// "advance" control — just the title and a short explanation.
///
/// Skipping the tutorial is handled by TutorialCoachMark's own native skip
/// button (alignSkip: Alignment.topRight on every instance), not by this
/// widget — keeps "skip" in one consistent, predictable spot on screen
/// instead of wherever a given bubble happens to land.
class CoachMarkContent extends StatelessWidget {
  final String title;
  final String description;
  final String hint;

  const CoachMarkContent({
    super.key,
    required this.title,
    required this.description,
    this.hint = 'Tap to continue',
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
