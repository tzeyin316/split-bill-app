import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// A small "i" affordance that reveals a short explanation on tap, staying
/// open until the user taps anywhere on screen to dismiss it (no
/// auto-hide timer). Place next to a label or field whose behavior isn't
/// obvious at a glance — this is the permanent, on-demand counterpart to
/// the one-time coach marks in features/onboarding.
class InfoTooltip extends StatefulWidget {
  final String message;
  final double iconSize;

  const InfoTooltip({
    super.key,
    required this.message,
    this.iconSize = 14,
  });

  @override
  State<InfoTooltip> createState() => _InfoTooltipState();
}

class _InfoTooltipState extends State<InfoTooltip> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _entry;

  // Max width the bubble is allowed to grow to (matches the ConstrainedBox
  // below) and the minimum breathing room kept from the screen edges.
  static const double _bubbleMaxWidth = 220;
  static const double _edgePadding = 12;
  static const double _gap = 6;
  // Rough space needed above the icon for the bubble to fit comfortably;
  // below that, we flip the bubble to open downward instead.
  static const double _minSpaceAbove = 90;

  void _show() {
    if (_entry != null) return;
    final overlay = Overlay.of(context);

    // Where the icon actually sits on screen right now, so the bubble can
    // be kept clear of the screen edges instead of always centering on it.
    final renderBox = context.findRenderObject() as RenderBox;
    final iconTopLeft = renderBox.localToGlobal(Offset.zero);
    final iconSize = renderBox.size;
    final iconCenterX = iconTopLeft.dx + iconSize.width / 2;
    final screenSize = MediaQuery.of(context).size;

    // Horizontal: center on the icon unless that would push the bubble
    // past the left/right edge, in which case hug that edge instead.
    double xAlign = 0;
    if (iconCenterX - _bubbleMaxWidth / 2 < _edgePadding) {
      xAlign = -1;
    } else if (iconCenterX + _bubbleMaxWidth / 2 >
        screenSize.width - _edgePadding) {
      xAlign = 1;
    }

    // Vertical: open above the icon by default, but flip below if there
    // isn't enough room above (e.g. the icon sits near the top of screen).
    final showBelow = iconTopLeft.dy < _minSpaceAbove;
    final targetAnchor = Alignment(xAlign, showBelow ? 1.0 : -1.0);
    final followerAnchor = Alignment(xAlign, showBelow ? -1.0 : 1.0);
    final offset = Offset(0, showBelow ? _gap : -_gap);

    _entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          // Full-screen, invisible barrier — a tap anywhere (including
          // back on the icon itself) dismisses the bubble. No timer.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _remove,
              child: const SizedBox.shrink(),
            ),
          ),
          CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: targetAnchor,
            followerAnchor: followerAnchor,
            offset: offset,
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _bubbleMaxWidth),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.textPrimary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    widget.message,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(_entry!);
  }

  void _remove() {
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: GestureDetector(
        onTap: _show,
        child: Icon(
          Icons.info_outline_rounded,
          size: widget.iconSize,
          color: AppColors.charcoalLight,
        ),
      ),
    );
  }
}
