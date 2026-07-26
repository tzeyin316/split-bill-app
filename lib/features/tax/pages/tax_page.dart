// tax_page.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/tax_relief_model.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/controllers/home_shell_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../controllers/tax_controller.dart';
import '../../../data/services/tax_export_service.dart';
import '../widgets/tax_category_card.dart';

const _kOrange = Color(0xFFE07B2A);

String _fmt(double v) => v
    .toStringAsFixed(2)
    .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},');

class TaxPage extends StatefulWidget {
  const TaxPage({super.key});

  // Public so HomePageState can hold a GlobalKey<TaxPageState> and call
  // showCoachMarkTutorial() once the tour switches to this tab.
  @override
  State<TaxPage> createState() => TaxPageState();
}

class TaxPageState extends State<TaxPage> {
  final _ctrl = TaxController.instance;

  // Coach mark targets for the demo tour hand-off — see
  // showCoachMarkTutorial() below.
  final _tourCardKey = GlobalKey();
  final _totalClaimableKey = GlobalKey();
  final _exportKey = GlobalKey();

  // Drives the tour's target card open for real once its intro step is
  // tapped — threaded into TaxCategoryCard as `forceExpanded`.
  bool _tutorialExpandFirst = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    DemoDataController.instance.isActive ? _ctrl.loadDemo() : _ctrl.load();
  }

  // ── Onboarding tour (demo data only) ─────────────────────────────────────
  //
  // Called externally by HomePageState.continueTourToTax() once the demo
  // tour switches to this tab. Walks: card intro → expand it for real →
  // what's inside the expanded card → total claimable → the export icon —
  // then hands off to Profile.
  void showCoachMarkTutorial() {
    if (!mounted) return;
    // TaxPage is built once, as part of HomePage's own _pages list, long
    // before the tour ever starts — so the initState() load above always
    // ran the real Supabase-backed path, not the demo one. Force-swap to
    // demo data now so the tour never shows the user's actual tax-tagged
    // expenses.
    _ctrl.loadDemo();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showCardIntro());
  }

  void _showCardIntro() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'tax_card_intro',
          keyTarget: _tourCardKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Tax Relief Categories',
                description:
                    """Each card shows a tax relief category, how much you've claimed, and the remaining amount available for the year.""",
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      // Tap-anywhere means the tap that advances the tour may have landed
      // on the dimmed overlay rather than the card itself, so the actual
      // expand action lives here in onFinish rather than onClickTarget.
      onFinish: () {
        setState(() => _tutorialExpandFirst = true);
        Future.delayed(
            const Duration(milliseconds: 300), _showExpandedCardStep);
      },
      onSkip: () {
        _endTutorial();
        return true;
      },
    ).show(context: context);
  }

  // Stage 2 — the whole expanded card. _tourCardKey resolves to the same
  // Container TaxCategoryCard always builds (header + expanded rows once
  // _expanded is true), so re-targeting it here — after the 300ms delay
  // above lets the expand animation settle — spotlights the full card,
  // rows included, rather than just the header from Stage 1.
  void _showExpandedCardStep() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'tax_card_expanded',
          keyTarget: _tourCardKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Claimed Expenses',
                description:
                    """Each row shows an expense claimed under this relief category.\n\nTap the receipt icon to view the image; an X means no receipt was attached.""",
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () {
        // Close the card back before advancing so it doesn't stay expanded
        // for the rest of the tour.
        setState(() => _tutorialExpandFirst = false);
        _showTotalClaimableStep();
      },
      onSkip: () {
        _endTutorial();
        return true;
      },
    ).show(context: context);
  }

  // Stage 3 — Total Claimable, at the bottom of the screen. Tap-anywhere is
  // fine for this step and the one after it — unlike the card and the nav
  // spotlight, there's no specific real UI element that has to be tapped
  // to make progress.
  void _showTotalClaimableStep() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'tax_total_claimable',
          keyTarget: _totalClaimableKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Your total relief amount',
                description:
                    'This shows the total claimable amount from receipts across all relief categories.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () => _showExportStep(),
      onSkip: () {
        _endTutorial();
        return true;
      },
    ).show(context: context);
  }

  void _showExportStep() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'tax_export',
          keyTarget: _exportKey,
          shape: ShapeLightFocus.Circle,
          radius: 22,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Export your records',
                description:
                    'Tap the file icon to download your tax relief records as a PDF.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: const Alignment(1.0, -0.85),
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () {
        CoachMarkController.instance.markSeen(CoachMarkController.tax);
        setState(() => _tutorialExpandFirst = false);
        HomeShellController.instance.homeKey.currentState
            ?.continueTourToProfile();
      },
      onSkip: () {
        _endTutorial();
        return true;
      },
    ).show(context: context);
  }

  /// Skip, from any step — marks this tour seen locally (endTour() below
  /// only knows about GroupListPage's own coach mark, not this one), then
  /// hands off to HomePageState.endTour(), the single funnel every tour
  /// ending runs through. That funnel is what actually flips the demo off,
  /// hides the demo group back on the Groups tab (this page never sees
  /// that tab — it's a sibling in the same IndexedStack), and resets this
  /// page's own data via resetAfterTour(), so there's nothing left to do
  /// here directly.
  void _endTutorial() {
    if (!mounted) return;
    CoachMarkController.instance.markSeen(CoachMarkController.tax);
    HomeShellController.instance.homeKey.currentState?.endTour();
  }

  /// Public hook for HomePageState.endTour() — the single funnel every
  /// tour ending (Profile's finish step and the nav-spotlight Skips alike)
  /// now runs through. The happy path deliberately leaves the demo data
  /// showing here when it hands off to Profile (its Tax steps ended with
  /// the tour still running), and since this page lives in HomePage's
  /// IndexedStack its initState never re-runs — so without this call,
  /// TaxController would keep holding the demo groups indefinitely.
  /// Must be called AFTER DemoDataController.end(), or _load() takes the
  /// demo branch again. Safe/idempotent if the Tax leg never ran.
  void resetAfterTour() {
    if (!mounted) return;
    setState(() => _tutorialExpandFirst = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildAppBar(),
        _buildYearRow(),
        Expanded(child: _buildBody()),
      ],
    );
  }

  // ── App bar — title + export, standard height ──────────────────────────────

  Widget _buildAppBar() {
    return Container(
      color: AppColors.background,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top,
        left: 20,
        right: 16,
      ),
      height: MediaQuery.of(context).padding.top + kToolbarHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            'Tax Relief',
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const Spacer(),
          // Export icon
          GestureDetector(
            key: _exportKey,
            onTap: () => TaxExportService.export(context),
            child: const SizedBox(
              width: 36,
              height: 36,
              child: Icon(
                Icons.upload_file_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Info icon — explains what this page is about
          GestureDetector(
            onTap: () => _showAboutCard(context),
            child: const SizedBox(
              width: 36,
              height: 36,
              child: Icon(
                Icons.info_outline_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── About card — explains what this page is about ──────────────────────────

  void _showAboutCard(BuildContext context) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      'About Tax Relief',
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const _AboutInfoRow(
                icon: Icons.pie_chart_outline_rounded,
                title: 'Grouped by category',
                description:
                    "See how much you've claimed against each category's "
                    'yearly limit.',
              ),
              const SizedBox(height: 14),
              const _AboutInfoRow(
                icon: Icons.sell_outlined,
                title: 'Tag as you go',
                description:
                    'Tag an expense with a relief category when adding or '
                    'editing it — it shows up here automatically.',
              ),
              const SizedBox(height: 14),
              const _AboutInfoRow(
                icon: Icons.upload_file_rounded,
                title: 'Export anytime',
                description:
                    'Tap the export icon to download your records as a PDF '
                    'for filing.',
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kOrange,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    'Got it',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Year row — centered < 2025 >, no borders ───────────────────────────────

  Widget _buildYearRow() {
    return ValueListenableBuilder<List<int>>(
      valueListenable: _ctrl.availableYears,
      builder: (_, years, __) {
        return ValueListenableBuilder<int>(
          valueListenable: _ctrl.selectedYear,
          builder: (_, selected, __) {
            final idx = years.indexOf(selected);
            final canPrev = idx > 0;
            final canNext = idx < years.length - 1;

            return Container(
              color: AppColors.background,
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _YearArrowButton(
                    icon: Icons.chevron_left_rounded,
                    enabled: canPrev,
                    onTap: () {
                      _ctrl.selectedYear.value = years[idx - 1];
                      _load();
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      '$selected',
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  _YearArrowButton(
                    icon: Icons.chevron_right_rounded,
                    enabled: canNext,
                    onTap: () {
                      _ctrl.selectedYear.value = years[idx + 1];
                      _load();
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ── Body ───────────────────────────────────────────────────────────────────

  Widget _buildBody() {
    return ValueListenableBuilder<bool>(
      valueListenable: _ctrl.loading,
      builder: (_, loading, __) {
        if (loading) {
          return const Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.textPrimary,
            ),
          );
        }
        return ValueListenableBuilder<String?>(
          valueListenable: _ctrl.error,
          builder: (_, err, __) {
            if (err != null) return _buildError(err);
            return ValueListenableBuilder<List<TaxGroupSummary>>(
              valueListenable: _ctrl.groups,
              builder: (_, groups, __) {
                if (groups.isEmpty) return _buildEmpty();
                return _buildList(groups);
              },
            );
          },
        );
      },
    );
  }

  Widget _buildList(List<TaxGroupSummary> groups) {
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(top: 12, bottom: 24),
            itemCount: groups.length,
            itemBuilder: (_, i) {
              // Cards are sorted by relief-category number (see
              // TaxController._sortByLabelNumber), so the tour's target
              // card isn't reliably at a fixed index — match it by
              // capGroup instead of assuming i == 0. Scoped to demo mode
              // only, so a real user's own genuine Lifestyle category is
              // never mistaken for the tour card outside the tour.
              final isTourCard = DemoDataController.instance.isActive &&
                  groups[i].capGroup == DemoDataController.demoTourCapGroup;
              return TaxCategoryCard(
                key: isTourCard ? _tourCardKey : null,
                group: groups[i],
                imagesLoading: _ctrl.imagesLoading,
                forceExpanded: isTourCard && _tutorialExpandFirst,
              );
            },
          ),
        ),
        _buildFooter(),
      ],
    );
  }

  // ── Footer ─────────────────────────────────────────────────────────────────

  Widget _buildFooter() {
    return ValueListenableBuilder<List<TaxGroupSummary>>(
      valueListenable: _ctrl.groups,
      builder: (_, groups, __) {
        final claimable = _ctrl.totalClaimable;
        return Container(
          key: _totalClaimableKey,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Total Claimable',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
              Text(
                'MYR ${_fmt(claimable)}',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Empty / error ──────────────────────────────────────────────────────────

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.receipt_long_outlined,
              size: 40, color: AppColors.textSecondary),
          const SizedBox(height: 12),
          Text(
            'No tax-tagged expenses',
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tag an expense with a tax relief category\nwhen adding or editing it.',
            textAlign: TextAlign.center,
            style:
                GoogleFonts.inter(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildError(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 36, color: AppColors.error),
            const SizedBox(height: 12),
            Text(
              'Failed to load tax relief data',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                  fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

// ── About card info row ─────────────────────────────────────────────────────

class _AboutInfoRow extends StatelessWidget {
  const _AboutInfoRow({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: const BoxDecoration(
            color: AppColors.background,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 15, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Year arrow button ─────────────────────────────────────────────────────────

class _YearArrowButton extends StatelessWidget {
  const _YearArrowButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Icon(
        icon,
        size: 26,
        color: enabled ? _kOrange : AppColors.textHint,
      ),
    );
  }
}
