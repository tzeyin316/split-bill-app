import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../controllers/group_controller.dart';
import 'group_activity_tab.dart';
import 'group_home_tab.dart';
import 'group_analysis_tab.dart';
import 'edit_group_page.dart';

class GroupDetailPage extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String baseCurrency;

  const GroupDetailPage({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.baseCurrency,
  });

  @override
  State<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage> {
  int _tabIndex = 0;

  // Mutable copy of the group name — widget.groupName is a constructor
  // param and never changes after this page is pushed, so editing the
  // group name needs somewhere to actually land for the AppBar (and the
  // tabs below) to pick up.
  late String _groupName;

  @override
  void initState() {
    super.initState();
    _groupName = widget.groupName;
  }

  // True while GroupActivityTab is showing its receipt-scan loading overlay.
  // Used to lock the floating bottom nav so it can't be tapped mid-scan.
  bool _activityOverlayLoading = false;

  static const _tabs = ['Home', 'Activity', 'Analysis'];
  static const _icons = [
    Icons.home_rounded,
    Icons.receipt_long_rounded,
    Icons.bar_chart_rounded,
  ];

  // Keys let us call refresh from outside the tab widgets
  final _homeKey = GlobalKey<GroupHomeTabState>();
  final _activityKey = GlobalKey<GroupActivityTabState>();
  final _analysisKey = GlobalKey<GroupAnalysisTabState>();
  final _menuKey = GlobalKey();

  // ── More options popup ─────────────────────────────────────────────────────

  void _showMoreMenu(BuildContext buttonContext) async {
    final renderBox = _menuKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;

    final offset = renderBox != null
        ? renderBox.localToGlobal(Offset.zero, ancestor: overlay)
        : Offset(MediaQuery.of(context).size.width - 16, kToolbarHeight);

    final action = await showMenu<_GroupMenuAction>(
      context: context,
      color: Colors.white,
      elevation: 4,
      shadowColor: Colors.black.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: const BorderSide(color: AppColors.border, width: 0.6),
      ),
      position: RelativeRect.fromLTRB(
        offset.dx - 140,
        offset.dy + (renderBox?.size.height ?? 40) + 4,
        MediaQuery.of(context).size.width -
            offset.dx -
            (renderBox?.size.width ?? 0) +
            8,
        0,
      ),
      items: [
        PopupMenuItem<_GroupMenuAction>(
          value: _GroupMenuAction.edit,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: const Row(
            children: [
              Icon(Icons.edit_outlined, size: 16, color: AppColors.textPrimary),
              SizedBox(width: 10),
              Text('Edit Group',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary)),
            ],
          ),
        ),
        PopupMenuItem<_GroupMenuAction>(
          enabled: false,
          height: 1,
          padding: EdgeInsets.zero,
          child:
              const Divider(height: 1, thickness: 0.6, color: AppColors.border),
        ),
        PopupMenuItem<_GroupMenuAction>(
          value: _GroupMenuAction.invite,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: const Row(
            children: [
              Icon(Icons.person_add_alt_1_rounded,
                  size: 16, color: AppColors.textPrimary),
              SizedBox(width: 10),
              Text('Invite Members',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary)),
            ],
          ),
        ),
        PopupMenuItem<_GroupMenuAction>(
          enabled: false,
          height: 1,
          padding: EdgeInsets.zero,
          child:
              const Divider(height: 1, thickness: 0.6, color: AppColors.border),
        ),
        PopupMenuItem<_GroupMenuAction>(
          value: _GroupMenuAction.leave,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: const Row(
            children: [
              Icon(Icons.exit_to_app_rounded,
                  size: 16, color: AppColors.textPrimary),
              SizedBox(width: 10),
              Text('Leave Group',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary)),
            ],
          ),
        ),
      ],
    );

    if (action == null || !mounted) return;
    switch (action) {
      case _GroupMenuAction.edit:
        _openEditGroup();
        break;
      case _GroupMenuAction.invite:
        _showInviteDialog();
        break;
      case _GroupMenuAction.leave:
        _confirmLeaveGroup();
        break;
    }
  }

  void _openEditGroup() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditGroupPage(
          groupId: widget.groupId,
          groupName: _groupName,
          baseCurrency: widget.baseCurrency,
          onSaved: (newName) {
            setState(() => _groupName = newName);
            _activityKey.currentState?.reload();
          },
        ),
      ),
    );
  }

  Future<void> _showInviteDialog() async {
    // Local-first read — the group row (and its code) is already synced
    // locally by the time this page can even be open.
    final group = await GroupController.instance.getGroup(widget.groupId);
    final code = group?['group_code'] as String?;

    if (!mounted) return;

    if (code == null || code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Could not load the group code. Please try again.')),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (_) => _InviteCodeDialog(groupName: _groupName, code: code),
    );
  }

  Future<void> _confirmLeaveGroup() async {
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: 'Leave "${_groupName}"?',
      message:
          'You will no longer be able to view or add expenses in this group.',
      confirmLabel: 'Leave',
    );

    if (confirmed) await _leaveGroup();
  }

  Future<void> _leaveGroup() async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return;

    // GroupRepository already falls back to a local-only pending write if
    // the remote update fails, so this always "succeeds" from here —
    // leaving takes effect immediately either way.
    await GroupController.instance
        .leaveGroup(groupId: widget.groupId, userId: uid);

    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Widget _buildMoreMenuButton() {
    return GestureDetector(
      key: _menuKey,
      onTapDown: (details) => _showMoreMenu(context),
      child: const Padding(
        padding: EdgeInsets.all(8),
        child: Icon(Icons.more_vert_rounded,
            color: AppColors.textPrimary, size: 22),
      ),
    );
  }

  // ── Add sheet ───────────────────────────────────────────────────────────────
  // Moved to GroupActivityTab — it's the only page that used this, and it
  // now handles picking/scanning the receipt itself before navigating.

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvoked: (didPop) {
        if (widget.groupId == DemoDataController.demoGroupId) {
          DemoDataController.instance.end();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded,
                color: AppColors.textPrimary),
            onPressed: () => Navigator.pop(context),
          ),
          centerTitle: true,
          title: Text(
            _groupName,
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary),
            overflow: TextOverflow.ellipsis,
          ),
          actions: [_buildMoreMenuButton()],
        ),
        body: Stack(
          children: [
            // ── Tab body — padded at bottom for floating nav ────────────────
            Positioned.fill(
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  GroupHomeTab(
                    key: _homeKey,
                    groupId: widget.groupId,
                    groupName: _groupName,
                    baseCurrency: widget.baseCurrency,
                    bottomPadding: 96,
                    onDataChanged: () {
                      _activityKey.currentState?.reload();
                      _analysisKey.currentState?.reload();
                    },
                  ),
                  GroupActivityTab(
                    key: _activityKey,
                    groupId: widget.groupId,
                    groupName: _groupName,
                    baseCurrency: widget.baseCurrency,
                    bottomPadding: 96,
                    onDataChanged: () {
                      _homeKey.currentState?.reload();
                      _analysisKey.currentState?.reload();
                    },
                    onLoadingOverlayChanged: (loading) {
                      if (mounted) {
                        setState(() => _activityOverlayLoading = loading);
                      }
                    },
                  ),
                  GroupAnalysisTab(
                    key: _analysisKey,
                    groupId: widget.groupId,
                    baseCurrency: widget.baseCurrency,
                    bottomPadding: 96,
                  ),
                ],
              ),
            ),

            // ── Floating bottom nav ─────────────────────────────────────────
            Positioned(
              left: 20,
              right: 20,
              bottom: 16 + MediaQuery.of(context).padding.bottom,
              child: IgnorePointer(
                ignoring: _activityOverlayLoading,
                child: _FloatingNav(
                  currentIndex: _tabIndex,
                  tabs: _tabs,
                  icons: _icons,
                  onTap: (i) => setState(() => _tabIndex = i),
                ),
              ),
            ),

            // ── Receipt-scan loading overlay ─────────────────────────────────
            // Drawn last so it sits above the floating nav too, dimming and
            // blocking the whole screen (not just the tab body) while active.
            if (_activityOverlayLoading)
              Positioned.fill(
                child: Container(
                  // Same lighter scrim used behind a bottom sheet / pop-up card.
                  color: Colors.black54,
                  child: Center(
                    child: Card(
                      color: Colors.grey.shade800,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 32, vertical: 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: Colors.orange),
                            SizedBox(height: 16),
                            Text(
                              'Reading your receipt…',
                              style: TextStyle(
                                color: Colors.orange,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Floating Nav Bar ──────────────────────────────────────────────────────────

class _FloatingNav extends StatelessWidget {
  final int currentIndex;
  final List<String> tabs;
  final List<IconData> icons;
  final ValueChanged<int> onTap;

  const _FloatingNav({
    required this.currentIndex,
    required this.tabs,
    required this.icons,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 62,
      decoration: BoxDecoration(
        color: AppColors.charcoal,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: List.generate(tabs.length, (i) {
          final selected = i == currentIndex;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(i),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icons[i],
                    size: 20,
                    color: selected ? AppColors.primary : Colors.white38,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tabs[i],
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? AppColors.primary : Colors.white38,
                    ),
                  ),
                  const SizedBox(height: 2),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: selected ? 16 : 0,
                    height: 2,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Invite code dialog
// ─────────────────────────────────────────────────────────────────────────────

class _InviteCodeDialog extends StatelessWidget {
  final String groupName;
  final String code;

  const _InviteCodeDialog({required this.groupName, required this.code});

  Future<void> _copyCode(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Code copied to clipboard')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 12, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Close (X) button, top-right
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.close_rounded,
                        size: 16, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.10),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.group_add_rounded,
                        color: AppColors.primary, size: 24),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Invite members to "$groupName"',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Share this code so others can join the group.',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      code,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        letterSpacing: 6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _copyCode(context),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy Code'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Group menu action enum
// ─────────────────────────────────────────────────────────────────────────────

enum _GroupMenuAction { edit, invite, leave }
