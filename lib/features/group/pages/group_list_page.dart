import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/sync_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../../profile/controllers/profile_controller.dart';
import '../controllers/group_controller.dart';
import 'create_group_page.dart';
import 'group_detail_page.dart';
import 'join_group_page.dart';

class GroupListPage extends StatefulWidget {
  const GroupListPage({super.key});

  // Public so HomePageState can hold a GlobalKey<GroupListPageState> and
  // call endTutorial() directly — needed when the Tax Relief nav coach
  // mark's Skip is tapped, since this page sits underneath HomePage's
  // Groups tab at that point with no route to pop back through.
  @override
  State<GroupListPage> createState() => GroupListPageState();
}

class GroupListPageState extends State<GroupListPage> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = true;

  // Coach mark targets — see _showCoachMarkTutorial() / _showDemoCardCoachMark().
  final _fabKey = GlobalKey();
  final _demoCardKey = GlobalKey();
  final _bulbKey = GlobalKey();
  // Invisible, zero-size, centered on screen — the intro step has nothing
  // to actually spotlight (it's pure welcome text), so this anchors it to
  // the middle of the screen instead of highlighting a real widget.
  final _introAnchorKey = GlobalKey();

  // True for the whole intro→bulb→FAB sequence. The coach mark's cutout
  // exposes the real bulb button underneath its own spotlight step, so a
  // tap there still reaches the real onPressed regardless of
  // enableTargetTab — this guard is what actually stops
  // _showCoachMarkTutorial() from re-firing and restarting itself mid-tour.
  bool _introTourShowing = false;

  @override
  void initState() {
    super.initState();
    // SyncingPage (see app_router.dart) already awaits the full sync before
    // Home is ever built, so local SQLite is guaranteed fresh by the time
    // this page's initState runs. Just read — no need to sync again here.
    _loadGroups();
    // Populates ProfileController.username from local SQLite. The header
    // below listens to that notifier directly, so it also picks up any
    // later change made from ProfilePage without needing a manual refresh.
    ProfileController.instance.loadProfile();
  }

  Future<void> _loadGroups() async {
    setState(() => _loading = true);
    final userId = Supabase.instance.client.auth.currentUser?.id ?? '';
    final groups = await GroupController.instance.loadMyGroups(userId);
    if (mounted) {
      setState(() {
        _groups = groups;
        _loading = false;
      });
      if (_groups.isEmpty) _maybeShowCoachMark();
    }
  }

  Future<void> _maybeShowCoachMark() async {
    if (!mounted) return;
    if (!AuthController.instance.consumeJustSignedUp()) return;
    _showCoachMarkTutorial();
  }

  /// Builds and shows steps 1-3 (intro + bulb + FAB) unconditionally — used
  /// both by the first-time auto-check above and by the manual "bulb"
  /// button, so tapping the bulb always replays the whole tour regardless
  /// of hasSeen.
  void _showCoachMarkTutorial() {
    if (_introTourShowing) return;
    _introTourShowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showIntroCoachMark();
    });
  }

  void _showIntroCoachMark() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'intro',
          keyTarget: _introAnchorKey,
          shape: ShapeLightFocus.Circle,
          // Zero-size anchor + zero padding — no visible cutout, so the
          // dim covers the whole screen with nothing highlighted.
          radius: 0,
          paddingFocus: 0,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Welcome to KongsiLah!',
                description:
                    "Let's take a quick tour of KongsiLah's key features.",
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
      onFinish: () => _showBulbCoachMark(),
      onSkip: () {
        _endTutorialEarly();
        return true;
      },
    ).show(context: context);
  }

  void _showBulbCoachMark() {
    if (!mounted) return;
    // The package's default alignSkip: Alignment.topRight sits in the same
    // corner as the bulb's real tap target (48x48 IconButton hit area), so
    // a tap meant for the bulb was actually landing on Skip and closing the
    // tour. Push Skip below the bulb's real on-screen position instead of
    // hardcoding a guessed offset — derived from the bulb's own RenderBox
    // so it stays correct if the header layout ever changes.
    final bulbBox = _bulbKey.currentContext?.findRenderObject() as RenderBox?;
    final screenHeight = MediaQuery.of(context).size.height;
    final bulbBottom = bulbBox != null
        ? bulbBox.localToGlobal(Offset.zero).dy + bulbBox.size.height
        : MediaQuery.of(context).padding.top + 80;
    // Alignment.y spans [-1, 1] over the full screen height — convert the
    // bulb's bottom edge (plus a small gap) into that space.
    final skipY = ((bulbBottom + 12) / screenHeight) * 2 - 1;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'bulb_icon',
          keyTarget: _bulbKey,
          shape: ShapeLightFocus.Circle,
          radius: 20,
          enableOverlayTab: true,
          // Unlike other steps, the bulb's real onPressed is the actual
          // replay function — tapping through here would restart the
          // tour mid-tour. Tap-anywhere-else still advances normally.
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              // Extra top padding on top of the package's default gap —
              // now that Skip also sits just below the bulb, this keeps
              // the explanation box from crowding it.
              builder: (context, controller) => const Padding(
                padding: EdgeInsets.only(top: 28),
                child: CoachMarkContent(
                  title: 'Replay the tutorial',
                  description: 'Tap this bulb anytime to replay the tutorial.',
                  hint: 'Tap anywhere to continue',
                ),
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment(1.0, skipY.clamp(-1.0, 1.0)),
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () => _showFabCoachMark(),
      onSkip: () {
        _endTutorialEarly();
        return true;
      },
    ).show(context: context);
  }

  void _showFabCoachMark() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'add_group_fab',
          keyTarget: _fabKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          // Tap anywhere — the dimmed overlay or the FAB itself — just
          // advances the tour. The FAB's real onPressed never fires from
          // here; opening the sheet happens below in onFinish instead.
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Create / Join New Group',
                description: 'Tap here to create or join a group.',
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
      // FAB press — opens the actual sheet and continues the tour inside it.
      onFinish: () {
        _introTourShowing = false;
        _showAddGroupSheet(showTutorial: true);
      },
      onSkip: () {
        _endTutorialEarly();
        return true;
      },
    ).show(context: context);
  }

  void _showAddGroupSheet({bool showTutorial = false}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddGroupSheet(
        showTutorial: showTutorial,
        onSheetTutorialDone: _onSheetTutorialDone,
        onSkipTutorial: _endTutorialEarly,
        onCreateTap: () {
          Navigator.pop(context);
          Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const CreateGroupPage()))
              .then((_) => _loadGroups());
        },
        onJoinTap: () {
          Navigator.pop(context);
          Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const JoinGroupPage()))
              .then((_) => _loadGroups());
        },
      ),
    );
  }

  /// Called once the sheet's own Create/Join explanation (steps 3-4)
  /// finishes and the sheet has closed itself. Reveals the demo group and
  /// spotlights it as the final step.
  void _onSheetTutorialDone() {
    DemoDataController.instance.start();
    setState(() {});
    // Anchor to the frame that setState above just scheduled — this is
    // the one guaranteed upcoming frame at this point. Waiting via
    // Future.delayed and THEN registering a fresh addPostFrameCallback
    // (as this used to) doesn't work: with no rebuild happening in
    // between, there's no pending frame for that second callback to
    // attach to, so it just sits queued until something unrelated
    // finally triggers a frame — which was the tap into the card itself,
    // making the spotlight appear to show up only after tapping in.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // Give the sheet's closing animation time to finish before
      // measuring the demo card's position, or the highlight lands
      // somewhere different every run.
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      _showDemoCardCoachMark();
    });
  }

  void _showDemoCardCoachMark() {
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'demo_group_card',
          keyTarget: _demoCardKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          // Tap anywhere — overlay or the card itself — advances the same
          // way. The card's real onTap never fires from here; opening the
          // group happens below in onFinish instead, same pattern as the
          // FAB step.
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'This is a sample group',
                description:
                    """Take a look inside to explore expenses, activity, analysis, and tax tracking. This sample group will be removed after the tutorial.""",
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
      // card tap — marks the tour seen and opens the demo group.
      onFinish: () {
        CoachMarkController.instance.markSeen(CoachMarkController.groupList);
        _openGroup(DemoDataController.instance.demoGroup);
      },
      onSkip: () {
        _endTutorialEarly();
        return true;
      },
    ).show(context: context);
  }

  /// The single handler behind every "Skip Tutorial" tap, no matter which
  /// of the three coach-mark sequences it's tapped from — always ends the
  /// whole tour, drops the demo group, and marks it seen so it won't
  /// auto-open again.
  void _endTutorialEarly() {
    _introTourShowing = false;
    DemoDataController.instance.end();
    CoachMarkController.instance.markSeen(CoachMarkController.groupList);
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {});
    }
  }

  /// Public hook for HomePageState's own Tax Relief nav coach mark — its
  /// Skip needs to end the tour and hide the demo group from here directly,
  /// since at that point the tour has already popped back to this page and
  /// there's no further route to unwind. Same teardown as every other Skip
  /// Tutorial tap in this file.
  void endTutorial() => _endTutorialEarly();

  void _openGroup(Map<String, dynamic> group) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GroupDetailPage(
          groupId: group['group_id'] as String,
          groupName: group['group_name'] as String,
          baseCurrency: group['base_currency'] as String,
        ),
      ),
    ).then((_) => _loadGroups());
  }

  @override
  Widget build(BuildContext context) {
    final displayGroups = DemoDataController.instance.isActive
        ? [DemoDataController.instance.demoGroup, ..._groups]
        : _groups;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          Column(
            children: [
              ValueListenableBuilder<String?>(
                valueListenable: ProfileController.instance.username,
                builder: (_, username, __) => _GroupHeader(
                  firstName: username ?? '',
                  groupCount: _loading ? 0 : _groups.length,
                  onHelpTap: _showCoachMarkTutorial,
                  bulbKey: _bulbKey,
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(
                            color: AppColors.primary, strokeWidth: 2))
                    : displayGroups.isEmpty
                        ? _EmptyState(onAddTap: _showAddGroupSheet)
                        : RefreshIndicator(
                            color: AppColors.primary,
                            backgroundColor: AppColors.surface,
                            onRefresh: () async {
                              // syncGroups() (not syncAll()) — a refresh
                              // here only needs group/member data current,
                              // not every group's full expense/payment
                              // history. Same narrowing as syncActivity on
                              // the activity tab.
                              await SyncService.instance.syncGroups();
                              await _loadGroups();
                            },
                            child: ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 16, 20, 100),
                              itemCount: displayGroups.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, i) {
                                final group = displayGroups[i];
                                final isDemo = group['is_demo'] == true;
                                return _GroupCard(
                                  key: isDemo ? _demoCardKey : null,
                                  group: group,
                                  onTap: () => _openGroup(group),
                                );
                              },
                            ),
                          ),
              ),
            ],
          ),

          // ── + button bottom-right ─────────────────────────────────────
          Positioned(
            right: 20,
            bottom: 24,
            child: Material(
              key: _fabKey,
              color: AppColors.primary,
              elevation: 4,
              shadowColor: AppColors.primary.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: _showAddGroupSheet,
                borderRadius: BorderRadius.circular(14),
                child: const SizedBox(
                  width: 54,
                  height: 54,
                  child: Icon(Icons.add_rounded, color: Colors.white, size: 28),
                ),
              ),
            ),
          ),

          // Invisible anchor for the intro coach mark step — centers it on
          // screen since that step has no real widget to spotlight.
          Center(
            child: IgnorePointer(
              child: SizedBox(key: _introAnchorKey, width: 0, height: 0),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Header ────────────────────────────────────────────────────────────────────

class _GroupHeader extends StatelessWidget {
  final String firstName;
  final int groupCount;
  final VoidCallback onHelpTap;
  final GlobalKey? bulbKey;
  const _GroupHeader({
    required this.firstName,
    required this.groupCount,
    required this.onHelpTap,
    this.bulbKey,
  });

  @override
  Widget build(BuildContext context) {
    final name = firstName.isNotEmpty ? firstName : 'there';
    return Container(
      color: AppColors.background,
      width: double.infinity,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 20,
        left: 20,
        right: 8,
        bottom: 16,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hey $name !',
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  groupCount == 0
                      ? 'No groups yet — create one to get started.'
                      : groupCount == 1
                          ? 'You have 1 active group.'
                          : 'You have $groupCount active groups.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: bulbKey,
            onPressed: onHelpTap,
            tooltip: 'Show tips',
            icon: const Icon(
              Icons.lightbulb_outline_rounded,
              color: AppColors.textSecondary,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Group Card ────────────────────────────────────────────────────────────────

class _GroupCard extends StatelessWidget {
  final Map<String, dynamic> group;
  final VoidCallback onTap;
  const _GroupCard({super.key, required this.group, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDemo = group['is_demo'] == true;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              group['group_name'] as String? ?? '',
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isDemo) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: Colors.amber.withValues(alpha: 0.6)),
                              ),
                              child: Text(
                                'DEMO',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                  color: Colors.amber.shade800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        group['base_currency'] as String? ?? '',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: AppColors.textHint, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Empty State ───────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final VoidCallback onAddTap;
  const _EmptyState({required this.onAddTap});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GestureDetector(
        onTap: onAddTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.group_add_rounded,
                  color: AppColors.primary, size: 28),
            ),
            const SizedBox(height: 16),
            const Text('No groups yet',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            const Text(
              'Create or join a group to start\nsplitting bills with friends.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13, color: AppColors.textSecondary, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Bottom Sheet ──────────────────────────────────────────────────────────────

class _AddGroupSheet extends StatefulWidget {
  final VoidCallback onCreateTap;
  final VoidCallback onJoinTap;
  final bool showTutorial;
  final VoidCallback? onSheetTutorialDone;
  final VoidCallback? onSkipTutorial;
  const _AddGroupSheet({
    required this.onCreateTap,
    required this.onJoinTap,
    this.showTutorial = false,
    this.onSheetTutorialDone,
    this.onSkipTutorial,
  });

  @override
  State<_AddGroupSheet> createState() => _AddGroupSheetState();
}

class _AddGroupSheetState extends State<_AddGroupSheet> {
  // Coach mark targets — only used when widget.showTutorial is true.
  final _createKey = GlobalKey();
  final _joinKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.showTutorial) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        // The first post-frame callback fires while the sheet's entrance
        // transition is still sliding up, so measuring GlobalKey positions
        // here catches it at a random point mid-animation — different
        // every run. Give the transition time to settle first.
        await Future.delayed(const Duration(milliseconds: 300));
        if (!mounted) return;
        _showCreateOptionCoachMark();
      });
    }
  }

  // Stage 1 — Create a New Group. Normal focus/unfocus transition, since
  // this is the first thing shown once the sheet settles.
  void _showCreateOptionCoachMark() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'create_option',
          keyTarget: _createKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Starting fresh?',
                description:
                    "Create a new group and add the people you're splitting expenses with.",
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
      onFinish: () => _showJoinOptionCoachMark(),
      onSkip: () {
        Navigator.of(context).pop();
        widget.onSkipTutorial?.call();
        return true;
      },
    ).show(context: context);
  }

  // Stage 2 — Join an Existing Group. Straight cut in, no transition —
  // doesn't need its own focus/unfocus animation.
  void _showJoinOptionCoachMark() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'join_option',
          keyTarget: _joinKey,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          // Tighter than the default 10 — the row's own internal
          // padding already makes the target tall, so this keeps the
          // highlight hugging the row instead of spilling further down.
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Already in a group?',
                description:
                    'Join an existing group using a code shared by a friend.',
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
      // Neither step navigates for real anymore, so there's nothing to
      // forward here — just close the sheet and hand back to the list
      // page to reveal the demo group.
      onFinish: () {
        Navigator.of(context).pop();
        widget.onSheetTutorialDone?.call();
      },
      onSkip: () {
        Navigator.of(context).pop();
        widget.onSkipTutorial?.call();
        return true;
      },
    ).show(context: context);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
          color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            key: _createKey,
            child: _SheetOption(
                icon: Icons.add_circle_outline_rounded,
                label: 'Create a New Group',
                onTap: widget.onCreateTap),
          ),
          const Divider(
              height: 1,
              thickness: 0.8,
              indent: 16,
              endIndent: 16,
              color: AppColors.border),
          Container(
            key: _joinKey,
            child: _SheetOption(
                icon: Icons.group_add_outlined,
                label: 'Join an Existing Group',
                onTap: widget.onJoinTap),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _SheetOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SheetOption(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: AppColors.textPrimary, size: 20),
              ),
              const SizedBox(width: 16),
              Expanded(
                  child: Text(label,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary))),
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.textHint, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
