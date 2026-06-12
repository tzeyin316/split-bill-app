import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import 'group_activity_tab.dart';
import 'group_balance_tab.dart';
import 'group_analysis_tab.dart';
import 'add_expense_sheet.dart';
import 'add_payment_sheet.dart';

class GroupDetailPage extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String groupEmoji;
  final String baseCurrency;

  const GroupDetailPage({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.groupEmoji,
    required this.baseCurrency,
  });

  @override
  State<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage> {
  int _tabIndex = 0;

  static const _tabs = ['Activity', 'Balance', 'Analysis'];
  static const _icons = [
    Icons.receipt_long_rounded,
    Icons.account_balance_wallet_rounded,
    Icons.bar_chart_rounded,
  ];

  // Key lets us call refresh from outside the tab widget
  final _activityKey = GlobalKey<GroupActivityTabState>();

  void _showAddSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddSheet(
        onExpenseTap: (type) {
          Navigator.pop(context);
          showModalBottomSheet(
            context: context,
            backgroundColor: Colors.transparent,
            isScrollControlled: true,
            builder: (_) => AddExpenseSheet(
              groupId: widget.groupId,
              baseCurrency: widget.baseCurrency,
              entryType: type,
              onSaved: () => _activityKey.currentState?.reload(),
            ),
          );
        },
        onPaymentTap: () {
          Navigator.pop(context);
          showModalBottomSheet(
            context: context,
            backgroundColor: Colors.transparent,
            isScrollControlled: true,
            builder: (_) => AddPaymentSheet(
              groupId: widget.groupId,
              baseCurrency: widget.baseCurrency,
              onSaved: () => _activityKey.currentState?.reload(),
            ),
          );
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
          // ── Tab body — padded at bottom for floating nav ────────────────
          Positioned.fill(
            child: IndexedStack(
              index: _tabIndex,
              children: [
                GroupActivityTab(
                  key: _activityKey,
                  groupId: widget.groupId,
                  groupName: widget.groupName,
                  groupEmoji: widget.groupEmoji,
                  baseCurrency: widget.baseCurrency,
                  bottomPadding: 96,
                ),
                GroupBalanceTab(
                  groupId: widget.groupId,
                  baseCurrency: widget.baseCurrency,
                  bottomPadding: 96,
                ),
                GroupAnalysisTab(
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
            child: _FloatingNav(
              currentIndex: _tabIndex,
              tabs: _tabs,
              icons: _icons,
              onTap: (i) => setState(() => _tabIndex = i),
            ),
          ),

          // ── Floating + button ───────────────────────────────────────────
          Positioned(
            right: 20,
            bottom: 80 + MediaQuery.of(context).padding.bottom,
            child: Material(
              color: AppColors.primary,
              elevation: 4,
              shadowColor: AppColors.primary.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: _showAddSheet,
                borderRadius: BorderRadius.circular(14),
                child: const SizedBox(
                  width: 52,
                  height: 52,
                  child: Icon(Icons.add_rounded,
                      color: Colors.white, size: 26),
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
                      fontWeight: selected
                          ? FontWeight.w600
                          : FontWeight.w400,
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

// ── Add Sheet ─────────────────────────────────────────────────────────────────

class _AddSheet extends StatelessWidget {
  final ValueChanged<String> onExpenseTap; // 'upload' | 'camera' | 'manual'
  final VoidCallback onPaymentTap;

  const _AddSheet({required this.onExpenseTap, required this.onPaymentTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          // Section label
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text('Add Expense',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.4)),
          ),
          _SheetRow(
            icon: Icons.add_photo_alternate_outlined,
            label: 'Upload Image',
            onTap: () => onExpenseTap('upload'),
          ),
          const _Divider(),
          _SheetRow(
            icon: Icons.camera_alt_outlined,
            label: 'Take a Photo',
            onTap: () => onExpenseTap('camera'),
          ),
          const _Divider(),
          _SheetRow(
            icon: Icons.edit_outlined,
            label: 'Manual Record',
            onTap: () => onExpenseTap('manual'),
          ),
          // Section label
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text('Add Payment',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.4)),
          ),
          _SheetRow(
            icon: Icons.edit_outlined,
            label: 'Record Payment',
            onTap: onPaymentTap,
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SheetRow(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: AppColors.textPrimary, size: 19),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary)),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.textHint, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();
  @override
  Widget build(BuildContext context) => const Divider(
      height: 1,
      thickness: 0.8,
      indent: 20,
      endIndent: 20,
      color: AppColors.border);
}
