import 'package:flutter/material.dart';

/// Shared content bubble rendered inside every TutorialCoachMark
/// TargetContent, so all coach marks across the app look consistent
/// instead of each screen styling its own. No step counter, no separate
/// "advance" control — just the title, a short explanation, and a way to
/// end the whole tutorial.
///
/// [onClose] ("Skip Tutorial") always available — sits on its own line,
/// anchored to the bottom-right corner, below the hint. Ends the whole
/// tutorial immediately.
class CoachMarkContent extends StatelessWidget {
  final String title;
  final String description;
  final String hint;
  final VoidCallback? onClose;

  const CoachMarkContent({
    super.key,
    required this.title,
    required this.description,
    this.hint = 'Tap to continue',
    this.onClose,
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
        if (onClose != null) ...[
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.bottomRight,
            child: GestureDetector(
              onTap: onClose,
              behavior: HitTestBehavior.opaque,
              child: Text(
                'Skip Tutorial',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
