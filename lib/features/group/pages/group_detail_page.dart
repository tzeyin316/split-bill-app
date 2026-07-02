import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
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
          value: _GroupMenuAction.leave,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: const Row(
            children: [
              Icon(Icons.exit_to_app_rounded, size: 16, color: AppColors.error),
              SizedBox(width: 10),
              Text('Leave Group',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.error)),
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
          groupName: widget.groupName,
          baseCurrency: widget.baseCurrency,
          onSaved: () => _activityKey.currentState?.reload(),
        ),
      ),
    );
  }

  void _confirmLeaveGroup() {
    showDialog(
      context: context,
      builder: (_) => _LeaveGroupDialog(
        groupName: widget.groupName,
        onConfirm: () async {
          Navigator.pop(context);
          await _leaveGroup();
        },
      ),
    );
  }

  Future<void> _leaveGroup() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null) return;

      await Supabase.instance.client
          .from('member')
          .update({'status': 'left'})
          .eq('group_id', widget.groupId)
          .eq('user_id', uid);

      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not leave group: ${e.toString()}')),
        );
      }
    }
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
    return Scaffold(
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
          widget.groupName,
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
                  groupName: widget.groupName,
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
                  groupName: widget.groupName,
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
// Group menu action enum
// ─────────────────────────────────────────────────────────────────────────────

enum _GroupMenuAction { edit, leave }

// ─────────────────────────────────────────────────────────────────────────────
// Delete group confirmation sheet
// ─────────────────────────────────────────────────────────────────────────────

class _LeaveGroupDialog extends StatelessWidget {
  final String groupName;
  final VoidCallback onConfirm;
  const _LeaveGroupDialog({required this.groupName, required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.exit_to_app_rounded,
                  color: AppColors.error, size: 24),
            ),
            const SizedBox(height: 16),
            Text(
              'Leave "$groupName"?',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
            const Text(
              'You will no longer be able to view or add expenses in this group.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13, color: AppColors.textSecondary, height: 1.4),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _DialogBtn(
                    label: 'Cancel',
                    onTap: () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _DialogBtn(
                    label: 'Leave',
                    color: AppColors.error,
                    onTap: onConfirm,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogBtn extends StatelessWidget {
  final String label;
  final Color? color;
  final VoidCallback onTap;
  const _DialogBtn({required this.label, this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isSolid = color != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: isSolid ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border:
              isSolid ? null : Border.all(color: AppColors.border, width: 1),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isSolid ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
