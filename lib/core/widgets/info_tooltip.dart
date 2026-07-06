import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// A small "i" affordance that reveals a short explanation on long-press,
/// using Flutter's native [Tooltip]. Place next to a label or field whose
/// behavior isn't obvious at a glance — this is the permanent, on-demand
/// counterpart to the one-time coach marks in features/onboarding.
class InfoTooltip extends StatelessWidget {
  final String message;
  final double iconSize;

  const InfoTooltip({
    super.key,
    required this.message,
    this.iconSize = 14,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      preferBelow: true,
      triggerMode: TooltipTriggerMode.longPress,
      textStyle: const TextStyle(
        fontSize: 12,
        color: Colors.white,
        height: 1.4,
      ),
      decoration: BoxDecoration(
        color: AppColors.textPrimary,
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      margin: const EdgeInsets.symmetric(horizontal: 20),
      child: Icon(
        Icons.info_outline_rounded,
        size: iconSize,
        color: AppColors.textHint,
      ),
    );
  }
}
