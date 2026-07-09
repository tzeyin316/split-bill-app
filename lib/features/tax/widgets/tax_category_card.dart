// tax_category_card.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/expense_utils.dart';
import '../../../models/tax_relief_model.dart';
import '../controllers/tax_controller.dart';
import 'tax_receipt_viewer.dart';

// Same orange as the export icon on the Tax Relief app bar
const _kPillColor = Color(0xFFE07B2A);
const _kHeaderBg = Color(0xFFF2F2F2); // master col header grey
const _kDivider = Color(0xFFEEEEEE); // thin divider between sub-groups
const _kRedLight = Color(0xFFFFEDED);
const _kRedText = Color(0xFFCC3333);
const _kOrangeWarn = Color(0xFFE07B2A);

class TaxCategoryCard extends StatefulWidget {
  const TaxCategoryCard({
    super.key,
    required this.group,
    required this.imagesLoading,
    this.receiptIconKey,
    this.forceExpanded = false,
  });

  final TaxGroupSummary group;
  final ValueNotifier<bool> imagesLoading;

  /// Set only by the onboarding tour, on the one card it spotlights, so a
  /// coach mark step can target a receipt icon inside without needing to
  /// know which sub-category or row it ends up in.
  final GlobalKey? receiptIconKey;

  /// Set only by the onboarding tour to expand this card for real (as if
  /// tapped) once its intro step finishes.
  final bool forceExpanded;

  @override
  State<TaxCategoryCard> createState() => _TaxCategoryCardState();
}

class _TaxCategoryCardState extends State<TaxCategoryCard>
    with SingleTickerProviderStateMixin {
  bool _expanded = false;
  late final AnimationController _chevronCtrl;
  late final Animation<double> _chevronTurn;

  @override
  void initState() {
    super.initState();
    _chevronCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _chevronTurn = Tween(begin: 0.0, end: 0.5).animate(
      CurvedAnimation(parent: _chevronCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void didUpdateWidget(covariant TaxCategoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Onboarding tour driving this card open for real, same as a tap.
    if (widget.forceExpanded && !_expanded) {
      setState(() => _expanded = true);
      _chevronCtrl.forward();
    }
    // Onboarding tour closing the card back once its expanded-card step is
    // done, so it doesn't stay open for the rest of the tour.
    if (!widget.forceExpanded && oldWidget.forceExpanded && _expanded) {
      setState(() => _expanded = false);
      _chevronCtrl.reverse();
    }
  }

  @override
  void dispose() {
    _chevronCtrl.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _expanded = !_expanded);
    _expanded ? _chevronCtrl.forward() : _chevronCtrl.reverse();
  }

  // ── Cap lookup ─────────────────────────────────────────────────────────────

  TaxReliefCap? get _cap => kTaxReliefCaps
      .where((c) => c.capGroup == widget.group.capGroup)
      .firstOrNull;

  double? _subCapFor(String code) {
    final subCaps = _cap?.subCaps;
    if (subCaps == null) return null;
    final v = subCaps[code];
    if (v == null || code == '7' || code == '8') return null;
    return v;
  }

  String get _headerCode {
    final mainCode = widget.group.mainCode;
    if (mainCode != null) return mainCode;
    final cap = _cap;
    if (cap == null) return widget.group.capGroup;
    if (cap.codes.length == 1) return cap.codes.first;
    return cap.capGroup;
  }

  String _labelFor(String code) =>
      kTaxReliefEntries.where((e) => e.code == code).firstOrNull?.label ?? code;

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final g = widget.group;

    // Collapsed shadow — subtle lift
    // Expanded shadow — stronger bottom shadow to separate from content below
    final shadows = _expanded
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.10),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.07),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            _buildHeader(g),
            if (_expanded) _buildExpanded(g),
          ],
        ),
      ),
    );
  }

  // ── Header ─────────────────────────────────────────────────────────────────

  Widget _buildHeader(TaxGroupSummary g) {
    final limit = g.limit;
    final limitStr = limit != null ? _fmtLimit(limit) : null;

    return GestureDetector(
      onTap: _toggle,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: RotationTransition(
                turns: _chevronTurn,
                child: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$_headerCode – ${g.label}',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  if (limitStr != null)
                    // Claimable pill — same colour as img receipt icon
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _kPillColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Claimable  ',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: _kPillColor.withValues(alpha: 0.75),
                            ),
                          ),
                          Text(
                            'RM ${_fmt(g.claimable)} / RM $limitStr',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: _kPillColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (g.poolLimit != null) ...[
                    if (limitStr != null) const SizedBox(height: 4),
                    // Pooled limit pill — same style, shared across this
                    // category's pool (e.g. categories 6, 7 & 8)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _kPillColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Pooled limit  ',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: _kPillColor.withValues(alpha: 0.75),
                            ),
                          ),
                          Text(
                            'RM ${_fmt(g.poolClaimable ?? 0)} / RM ${_fmtLimit(g.poolLimit!)}',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: _kPillColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Expanded — white bg, grey master header ────────────────────────────────

  Widget _buildExpanded(TaxGroupSummary g) {
    final codeOrder = _cap?.codes ?? [];
    final byCode = <String, List<TaxExpenseRow>>{};
    for (final e in g.expenses) {
      byCode.putIfAbsent(e.incomeTaxCategory, () => []).add(e);
    }
    // Collect sub-groups that have expenses, in order
    final activeCodes = codeOrder.where(byCode.containsKey).toList();

    return Container(
      color: AppColors.surface, // white bg for expanded
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Thin separator between white header and grey col header
          Container(height: 1, color: _kDivider),

          // Master col header — grey bg
          _buildColHeaders(),

          // Sub-groups with dividers between them
          for (int i = 0; i < activeCodes.length; i++) ...[
            // Thin divider between sub-groups (not before the first)
            if (i > 0)
              Container(
                  height: 1,
                  color: _kDivider,
                  margin: const EdgeInsets.symmetric(horizontal: 14)),
            _buildSubCategoryHeader(activeCodes[i]),
            ...byCode[activeCodes[i]]!.map(_buildExpenseRow),
          ],

          const SizedBox(height: 8),
        ],
      ),
    );
  }

  // ── Master col header — grey bg ────────────────────────────────────────────

  Widget _buildColHeaders() {
    return Container(
      color: _kHeaderBg,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        children: [
          SizedBox(width: 52, child: Text('Date', style: _colHeaderStyle)),
          Expanded(child: Text('Description', style: _colHeaderStyle)),
          SizedBox(
            width: 76,
            child: Text('Amount',
                textAlign: TextAlign.right, style: _colHeaderStyle),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 56,
            child: Text('Receipt',
                textAlign: TextAlign.center, style: _colHeaderStyle),
          ),
        ],
      ),
    );
  }

  // ── Sub-category header ────────────────────────────────────────────────────

  Widget _buildSubCategoryHeader(String code) {
    final subCap = _subCapFor(code);
    final label = _labelFor(code);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$code – $label',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          if (subCap != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: _kRedLight,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'capped RM ${_fmtLimit(subCap)}',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: _kRedText,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Expense row ────────────────────────────────────────────────────────────

  Widget _buildExpenseRow(TaxExpenseRow e) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    _fmtDate(e.date),
                    style: GoogleFonts.inter(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
                Expanded(
                  child: Text(
                    e.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                        fontSize: 12, color: AppColors.textPrimary),
                  ),
                ),
                SizedBox(
                  width: 76,
                  child: Text(
                    'RM ${_fmt(e.myrAmount)}',
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 56,
                  child: Center(child: _buildReceiptIcon(e)),
                ),
              ],
            ),
          ),
          // "Receipt required" warning under the full row
          if (!e.hasReceipt)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 11, color: _kOrangeWarn.withValues(alpha: 0.85)),
                  const SizedBox(width: 4),
                  Text(
                    'Receipt required',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: _kOrangeWarn.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReceiptIcon(TaxExpenseRow e) {
    if (e.hasReceipt) {
      return AnimatedBuilder(
        animation: Listenable.merge(
            [widget.imagesLoading, TaxController.instance.imageCacheTick]),
        builder: (_, __) {
          final loading = widget.imagesLoading.value;
          final cached =
              TaxController.instance.imageCache.containsKey(e.expenseId);

          // Still fetching and not yet cached — show tiny spinner
          if (loading && !cached) {
            return SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: _kPillColor.withValues(alpha: 0.6),
              ),
            );
          }

          // Cached or done — tappable image icon
          final icon = GestureDetector(
            onTap: () => TaxReceiptViewer.show(context, e),
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: _kPillColor.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(Icons.image_outlined,
                  size: 16, color: _kPillColor),
            ),
          );
          // Only ever non-null on the one card + row the tour spotlights.
          return widget.receiptIconKey != null
              ? KeyedSubtree(key: widget.receiptIconKey, child: icon)
              : icon;
        },
      );
    }
    return const Icon(Icons.close_rounded, size: 18, color: AppColors.textHint);
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  TextStyle get _colHeaderStyle => GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      );

  String _fmtDate(DateTime d) => '${d.day} ${kExpenseMonths[d.month - 1]}';

  String _fmt(double v) => v
      .toStringAsFixed(2)
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},');

  String _fmtLimit(double v) => v == v.truncateToDouble()
      ? v
          .toInt()
          .toString()
          .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')
      : _fmt(v);
}
