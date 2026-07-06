import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/sync_service.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../../profile/controllers/profile_controller.dart';
import '../controllers/group_controller.dart';
import 'create_group_page.dart';
import 'group_detail_page.dart';
import 'join_group_page.dart';

class GroupListPage extends StatefulWidget {
  const GroupListPage({super.key});

  @override
  State<GroupListPage> createState() => _GroupListPageState();
}

class _GroupListPageState extends State<GroupListPage> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = true;

  // Coach mark target — see _maybeShowCoachMark().
  final _fabKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // The router's redirect kicks off SyncService.instance.syncAll() in the
    // background (fire-and-forget, so login navigation isn't delayed). This
    // is normally the very first thing to run after login/app-open, so this
    // initial load waits for that same sync (SyncService now shares the
    // in-flight Future) instead of racing it and reading SQLite too early.
    _loadGroups(awaitPendingSync: true);
    // Populates ProfileController.username from local SQLite. The header
    // below listens to that notifier directly, so it also picks up any
    // later change made from ProfilePage without needing a manual refresh.
    ProfileController.instance.loadProfile();
  }

  Future<void> _loadGroups({bool awaitPendingSync = false}) async {
    setState(() => _loading = true);
    if (awaitPendingSync) {
      await SyncService.instance.syncAll();
    }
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
    final seen = await CoachMarkController.instance
        .hasSeen(CoachMarkController.groupList);
    if (seen || !mounted) return;
    _showCoachMarkTutorial();
  }

  /// Builds and shows the group-list tutorial unconditionally — used both
  /// by the first-time auto-check above and by the manual "bulb" button,
  /// so tapping the bulb always replays it regardless of hasSeen.
  void _showCoachMarkTutorial() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      TutorialCoachMark(
        targets: [
          TargetFocus(
            identify: 'add_group_fab',
            keyTarget: _fabKey,
            shape: ShapeLightFocus.RRect,
            radius: 14,
            // Only tapping the button itself advances — not tapping
            // elsewhere on the dimmed overlay.
            enableOverlayTab: false,
            enableTargetTab: true,
            contents: [
              TargetContent(
                align: ContentAlign.top,
                child: const CoachMarkContent(
                  title: 'Create or join a group',
                  description:
                      'Tap the button below to start a new group, or join '
                      'one using a code shared by a friend.',
                  hint: 'Tap the button to continue',
                ),
              ),
            ],
          ),
        ],
        colorShadow: Colors.black,
        opacityShadow: 0.8,
        // Tapping the spotlighted FAB doesn't reach the real InkWell
        // underneath (the overlay intercepts it), so open the actual sheet
        // here — "like usual" — and continue the tour inside it.
        onClickTarget: (_) => _showAddGroupSheet(showTutorial: true),
        onFinish: () => CoachMarkController.instance
            .markSeen(CoachMarkController.groupList),
        onSkip: () {
          CoachMarkController.instance.markSeen(CoachMarkController.groupList);
          return true;
        },
      ).show(context: context);
    });
  }

  void _showAddGroupSheet({bool showTutorial = false}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddGroupSheet(
        showTutorial: showTutorial,
        onCreateTap: () {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => CreateGroupPage(showTutorial: showTutorial),
            ),
          ).then((_) => _loadGroups());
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

  @override
  Widget build(BuildContext context) {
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
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(
                            color: AppColors.primary, strokeWidth: 2))
                    : _groups.isEmpty
                        ? _EmptyState(onAddTap: _showAddGroupSheet)
                        : RefreshIndicator(
                            color: AppColors.primary,
                            backgroundColor: AppColors.surface,
                            onRefresh: () async {
                              await SyncService.instance.syncAll();
                              await _loadGroups();
                            },
                            child: ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 16, 20, 100),
                              itemCount: _groups.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, i) => _GroupCard(
                                group: _groups[i],
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => GroupDetailPage(
                                        groupId:
                                            _groups[i]['group_id'] as String,
                                        groupName:
                                            _groups[i]['group_name'] as String,
                                        baseCurrency: _groups[i]
                                            ['base_currency'] as String,
                                      ),
                                    ),
                                  ).then((_) => _loadGroups());
                                },
                              ),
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
  const _GroupHeader({
    required this.firstName,
    required this.groupCount,
    required this.onHelpTap,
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
  const _GroupCard({required this.group, required this.onTap});

  @override
  Widget build(BuildContext context) {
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
                      Text(
                        group['group_name'] as String? ?? '',
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary),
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
  const _AddGroupSheet({
    required this.onCreateTap,
    required this.onJoinTap,
    this.showTutorial = false,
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        TutorialCoachMark(
          targets: [
            // Join is explained first, informationally — tapping the row
            // or tapping elsewhere both just advance, neither navigates.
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
                  child: const CoachMarkContent(
                    step: 1,
                    totalSteps: 2,
                    title: 'Already in a group?',
                    description:
                        'Use a code shared by a friend to join a group '
                        'they\'ve already created.',
                    hint: 'Tap anywhere to continue',
                  ),
                ),
              ],
            ),
            // Create is last and actionable — only tapping the real row
            // advances, and that tap is forwarded to the real onCreateTap.
            TargetFocus(
              identify: 'create_option',
              keyTarget: _createKey,
              shape: ShapeLightFocus.RRect,
              radius: 12,
              enableOverlayTab: false,
              enableTargetTab: true,
              contents: [
                TargetContent(
                  align: ContentAlign.top,
                  child: const CoachMarkContent(
                    step: 2,
                    totalSteps: 2,
                    title: 'Starting fresh?',
                    description: 'Create a new group and add everyone you\'re '
                        'splitting expenses with.',
                    hint: 'Tap to create your group',
                  ),
                ),
              ],
            ),
          ],
          colorShadow: Colors.black,
          opacityShadow: 0.8,
          // The overlay intercepts the real tap, so forward it manually —
          // only for the Create step, which is the one meant to navigate.
          onClickTarget: (target) {
            if (target.identify == 'create_option') {
              widget.onCreateTap();
            }
          },
          onFinish: () => CoachMarkController.instance
              .markSeen(CoachMarkController.groupList),
          onSkip: () {
            CoachMarkController.instance
                .markSeen(CoachMarkController.groupList);
            return true;
          },
        ).show(context: context);
      });
    }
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
