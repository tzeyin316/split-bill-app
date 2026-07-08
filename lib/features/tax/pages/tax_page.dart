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
          // Forced tap — tapping elsewhere on the dimmed overlay does
          // nothing; only tapping the card itself opens it and advances.
          enableOverlayTab: false,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Your relief categories',
                description: 'Each card is one tax relief category — how much '
                    'you\'ve claimed against its yearly cap.',
                hint: 'Tap the card to expand it',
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
      // The dimmed overlay intercepts the tap before it reaches the real
      // card header, so open it for real here — same "do the actual
      // action" approach used throughout the group tour.
      onClickTarget: (target) {
        if (target.identify != 'tax_card_intro') return;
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
                title: 'What\'s inside',
                description:
                    'Each row shows the date, description, and amount. '
                    'The receipt column shows an icon you can tap to view '
                    'the image, or an X if none was attached.',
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
      onFinish: () => _showTotalClaimableStep(),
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
                title: 'Your running total',
                description: 'This adds up the claimable amount across every '
                    'category — the figure to cross-check against your '
                    'e-Filing submission.',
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
          enableTargetTab: false,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Export for e-Filing',
                description:
                    'Download everything as a PDF — ready to cross-check '
                    'against LHDN e-Filing / MyTax.',
                hint: 'Tap anywhere to finish',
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

  /// Skip, from any step — flips the demo off, marks this tour seen so it
  /// won't auto-open again, and reloads for real (the demo cards would
  /// otherwise keep showing until the next natural reload).
  void _endTutorial() {
    if (!mounted) return;
    DemoDataController.instance.end();
    CoachMarkController.instance.markSeen(CoachMarkController.tax);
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
        right: 4,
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
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(
                Icons.upload_file_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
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
                  Tooltip(
                    message:
                        'All amounts in MYR.\nVerify totals in e-Filing / MyTax before declaring.',
                    triggerMode: TooltipTriggerMode.tap,
                    preferBelow: false,
                    showDuration: const Duration(seconds: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2D2D2D),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    textStyle:
                        GoogleFonts.inter(fontSize: 12, color: Colors.white),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: const Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ),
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
