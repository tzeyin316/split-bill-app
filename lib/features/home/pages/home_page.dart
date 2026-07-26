import 'package:flutter/material.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../group/pages/group_list_page.dart';
import '../../tax/pages/tax_page.dart';
import '../../profile/pages/profile_page.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  // Public so HomeShellController can hold a GlobalKey<HomePageState> and
  // reach in from outside this widget's own subtree (see
  // lib/features/onboarding/controllers/home_shell_controller.dart).
  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> {
  int _currentIndex = 0;

  static const _tabs = ['Groups', 'Tax Relief', 'Profile'];
  static const _icons = [
    Icons.group_rounded,
    Icons.receipt_long_rounded,
    Icons.person_rounded,
  ];

  // Coach mark hand-off targets — let the demo tour reach into a specific
  // tab's own tutorial once it's been switched to, same idea as
  // GroupDetailPage's _homeKey/_activityKey/_analysisKey.
  final _groupListKey = GlobalKey<GroupListPageState>();
  final _taxKey = GlobalKey<TaxPageState>();
  final _profileKey = GlobalKey<ProfilePageState>();

  // Coach mark target — the Tax Relief item in the bottom nav. Spotlighted
  // as the hand-off step from GroupDetailPage's tour once it pops back out
  // to Group List — see continueTourToTax() below.
  final _taxNavKey = GlobalKey();

  // Coach mark target — the Profile item in the bottom nav. Spotlighted as
  // the hand-off step from TaxPage's own tour once it finishes — see
  // continueTourToProfile() below.
  final _profileNavKey = GlobalKey();

  late final List<Widget> _pages = [
    GroupListPage(key: _groupListKey),
    TaxPage(key: _taxKey),
    ProfilePage(key: _profileKey),
  ];

  // ── Tour hand-off (demo group only) ─────────────────────────────────────
  //
  // Called by GroupDetailPage once the Analysis tab's tour (and the More
  // Options explainer after it) finishes and it has popped back out to
  // Group List — see _continueTourToTax in group_detail_page.dart. Rather
  // than switching tabs for the user, this spotlights the Tax Relief item
  // in the bottom nav and waits for a real tap — same "require the actual
  // action" pattern GroupDetailPage uses for its own Activity/Analysis nav
  // hand-offs.
  void continueTourToTax() {
    if (!mounted) return;
    // Mirrors GroupActivityTab → GroupAnalysisTab's own hand-off: the pop
    // that got us back here is still settling, so measuring _taxNavKey's
    // position immediately can grab a stale spot. Give it a beat first.
    Future.delayed(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      TutorialCoachMark(
        targets: [
          TargetFocus(
            identify: 'tax_nav',
            keyTarget: _taxNavKey,
            shape: ShapeLightFocus.RRect,
            radius: 16,
            paddingFocus: 6,
            // Tap anywhere — overlay or the nav item itself — just
            // advances the tour. The nav item's real onTap never fires
            // from here; switching tabs happens below in onFinish instead.
            enableOverlayTab: true,
            enableTargetTab: true,
            contents: [
              TargetContent(
                align: ContentAlign.top,
                builder: (context, controller) => const CoachMarkContent(
                  title: 'Tax Relief',
                  description:
                      'The Tax Relief tab shows expenses tagged with relief categories, ready for e-Filing.',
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
        // Reaching the end of this step — from a tap anywhere, not a real
        // nav press — does the exact same tab switch a real tap would,
        // then hands off to TaxPage's own tour.
        onFinish: () {
          setState(() => _currentIndex = 1);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _taxKey.currentState?.showCoachMarkTutorial();
          });
        },
        onSkip: () {
          endTour();
          return true;
        },
      ).show(context: context);
    });
  }

  /// The single funnel every tour ending runs through — the nav-spotlight
  /// Skips here and ProfilePage's finish/skip (via HomeShellController)
  /// alike. Reaches into GroupListPage to hide the demo group and mark the
  /// tour seen (falling back to ending the demo data directly if that page
  /// somehow isn't mounted), resets TaxPage back onto real data, then
  /// drops the visible tab back to Groups.
  void endTour() {
    if (!mounted) return;
    final listState = _groupListKey.currentState;
    if (listState != null) {
      listState.endTutorial();
    } else {
      DemoDataController.instance.end();
      CoachMarkController.instance.markSeen(CoachMarkController.groupList);
    }
    // After the demo has been ended above — TaxPage lives in the
    // IndexedStack, so its initState never re-runs and TaxController would
    // otherwise keep holding the demo tax groups it loaded for the tour.
    // Ordering matters: resetAfterTour()'s _load() branches on
    // DemoDataController.isActive, so it must run after end().
    _taxKey.currentState?.resetAfterTour();
    setState(() => _currentIndex = 0);
  }

  // ── Tour hand-off (demo group only), part 2 ─────────────────────────────
  //
  // Called by TaxPageState once its own tour finishes — see
  // _showExportStep's onFinish in tax_page.dart. Same "require a real tap"
  // treatment as continueTourToTax() above: spotlight the Profile item in
  // the bottom nav and wait for a real tap, rather than switching tabs for
  // the user.
  void continueTourToProfile() {
    if (!mounted) return;
    // No navigation/pop involved getting here (TaxPageState calls this
    // directly), so — unlike continueTourToTax() above — there's no
    // transition to wait out before measuring _profileNavKey.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      TutorialCoachMark(
        targets: [
          TargetFocus(
            identify: 'profile_nav',
            keyTarget: _profileNavKey,
            shape: ShapeLightFocus.RRect,
            radius: 16,
            paddingFocus: 6,
            // Tap anywhere — overlay or the nav item itself — just
            // advances the tour. The nav item's real onTap never fires
            // from here; switching tabs happens below in onFinish instead.
            enableOverlayTab: true,
            enableTargetTab: true,
            contents: [
              TargetContent(
                align: ContentAlign.top,
                builder: (context, controller) => const CoachMarkContent(
                  title: 'Your Account',
                  description:
                      'Manage your profile, settings, and preferences from here.',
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
        // Reaching the end of this step — from a tap anywhere, not a real
        // nav press — does the exact same tab switch a real tap would,
        // then hands off to ProfilePage's own tour.
        onFinish: () {
          setState(() => _currentIndex = 2);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _profileKey.currentState?.showCoachMarkTutorial();
          });
        },
        onSkip: () {
          endTour();
          return true;
        },
      ).show(context: context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(
        index: _currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border, width: 0.8)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: List.generate(_tabs.length, (i) {
                final selected = i == _currentIndex;
                final item = GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _currentIndex = i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _icons[i],
                        size: 22,
                        color:
                            selected ? AppColors.charcoal : AppColors.textHint,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _tabs[i],
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected
                              ? AppColors.charcoal
                              : AppColors.textHint,
                        ),
                      ),
                      const SizedBox(height: 2),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: selected ? 18 : 0,
                        height: 2,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ],
                  ),
                );
                // Coach mark targets — Tax Relief (index 1) for
                // continueTourToTax()'s nav spotlight, Profile (index 2)
                // for continueTourToProfile()'s.
                final GlobalKey? navKey =
                    i == 1 ? _taxNavKey : (i == 2 ? _profileNavKey : null);
                final wrapped = navKey == null
                    ? item
                    : KeyedSubtree(key: navKey, child: item);
                return Expanded(child: wrapped);
              }),
            ),
          ),
        ),
      ),
    );
  }
}
