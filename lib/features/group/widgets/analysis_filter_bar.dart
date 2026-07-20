// lib/features/group/widgets/analysis_filter_bar.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../controllers/analysis_controller.dart';
import '../../../models/analysis_filter.dart';
import '../../../core/theme/app_theme.dart';

class AnalysisFilterBar extends StatelessWidget {
  // Optional — only passed by GroupAnalysisTab's tour so the left
  // date/month selector, the right period dropdown, and the Group/My
  // Share toggle can each be spotlighted individually. Unused (and
  // harmless) otherwise.
  final GlobalKey? leftSelectorKey;
  final GlobalKey? periodDropdownKey;
  final GlobalKey? personToggleKey;

  const AnalysisFilterBar({
    super.key,
    this.leftSelectorKey,
    this.periodDropdownKey,
    this.personToggleKey,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<AnalysisController>();
    final filter = ctrl.filter;
    final isPeriod = filter.type == DateFilterType.period;
    final showArrows = filter.type == DateFilterType.month ||
        filter.type == DateFilterType.year;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Top row ──────────────────────────────────────────────────────────
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Left: compact nav OR period fields
            KeyedSubtree(
              key: leftSelectorKey,
              child: isPeriod
                  ? _PeriodRow(filter: filter, ctrl: ctrl)
                  : filter.type == DateFilterType.all
                      ? const SizedBox.shrink()
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _NavArrow(
                              icon: Icons.chevron_left,
                              enabled: showArrows && filter.canStepBackward,
                              onTap: () => ctrl.step(-1),
                            ),
                            GestureDetector(
                              onTap: filter.type == DateFilterType.month
                                  ? () => _pickMonth(context, ctrl, filter)
                                  : null,
                              child: Text(
                                filter.label,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            _NavArrow(
                              icon: Icons.chevron_right,
                              enabled: showArrows && filter.canStepForward,
                              onTap: () => ctrl.step(1),
                            ),
                          ],
                        ),
            ),
            // Right: dropdown
            KeyedSubtree(
              key: periodDropdownKey,
              child: _FilterDropdown(
                current: filter.type,
                onSelected: (type) =>
                    _onTypeSelected(context, ctrl, type, filter),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // ── Group / My share toggle — full width, no amounts ─────────────────
        KeyedSubtree(
          key: personToggleKey,
          child: _PersonToggle(
            myShareOnly: filter.myShareOnly,
            onChanged: ctrl.setMyShareOnly,
          ),
        ),
      ],
    );
  }

  Future<void> _onTypeSelected(
    BuildContext context,
    AnalysisController ctrl,
    DateFilterType type,
    AnalysisFilter current,
  ) async {
    final now = DateTime.now();
    switch (type) {
      case DateFilterType.month:
        ctrl.setDateFilter(DateFilterType.month,
            month: DateTime(now.year, now.month));
        break;
      case DateFilterType.year:
        ctrl.setDateFilter(DateFilterType.year, year: now.year);
        break;
      case DateFilterType.all:
        ctrl.setDateFilter(DateFilterType.all);
        break;
      case DateFilterType.period:
        final defaultStart = DateTime(now.year, now.month, 1);
        final defaultEnd = DateTime(now.year, now.month + 1, 0);
        ctrl.setDateFilter(
          DateFilterType.period,
          periodStart: defaultStart,
          periodEnd: defaultEnd,
        );
        break;
    }
  }

  Future<void> _pickMonth(
    BuildContext context,
    AnalysisController ctrl,
    AnalysisFilter filter,
  ) async {
    final initial = filter.month ?? DateTime.now();
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFF5F5F5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _MonthPickerSheet(
        initial: initial,
        onSelected: (dt) => ctrl.setDateFilter(DateFilterType.month, month: dt),
      ),
    );
  }
}

// ── Period row ────────────────────────────────────────────────────────────────

class _PeriodRow extends StatelessWidget {
  final AnalysisFilter filter;
  final AnalysisController ctrl;
  const _PeriodRow({required this.filter, required this.ctrl});

  String _fmt(DateTime? d) {
    if (d == null) return '--/--/----';
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/'
        '${d.year}';
  }

  Future<void> _pick(BuildContext context, bool isStart) async {
    final now = DateTime.now();
    final firstAllowed =
        isStart ? DateTime(2020) : (filter.periodStart ?? DateTime(2020));
    final lastAllowed = isStart ? (filter.periodEnd ?? now) : now;
    final fallback = isStart
        ? DateTime(now.year, now.month, 1)
        : DateTime(now.year, now.month + 1, 0);
    final initial = isStart
        ? (filter.periodStart ?? fallback)
        : (filter.periodEnd ?? fallback);
    final safeInitial = initial.isBefore(firstAllowed)
        ? firstAllowed
        : (initial.isAfter(lastAllowed) ? lastAllowed : initial);

    final picked = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: firstAllowed,
      lastDate: lastAllowed,
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: AppColors.primary),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    ctrl.setDateFilter(
      DateFilterType.period,
      periodStart: isStart ? picked : filter.periodStart,
      periodEnd: isStart ? filter.periodEnd : picked,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Start date — tappable
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _pick(context, true),
          child: _DateField(label: _fmt(filter.periodStart)),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 5),
          child: Text('~',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ),
        // End date — tappable
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _pick(context, false),
          child: _DateField(label: _fmt(filter.periodEnd)),
        ),
      ],
    );
  }
}

class _DateField extends StatelessWidget {
  final String label;
  const _DateField({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F0F0),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: const Color(0xFFDDDDDD)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.calendar_today_outlined,
              size: 11, color: AppColors.textSecondary),
        ],
      ),
    );
  }
}

// ── Nav arrow ─────────────────────────────────────────────────────────────────

class _NavArrow extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;
  const _NavArrow(
      {required this.icon, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Icon(icon,
            size: 22,
            color: enabled
                ? AppColors.primary
                : AppColors.textSecondary.withValues(alpha: 0.25)),
      ),
    );
  }
}

// ── Filter dropdown ───────────────────────────────────────────────────────────

class _FilterDropdown extends StatelessWidget {
  final DateFilterType current;
  final ValueChanged<DateFilterType> onSelected;
  const _FilterDropdown({required this.current, required this.onSelected});

  static const _labels = {
    DateFilterType.month: 'Monthly',
    DateFilterType.year: 'Annually',
    DateFilterType.all: 'All',
    DateFilterType.period: 'Period',
  };

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _showMenu(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFDDDDDD)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _labels[current] ?? 'Monthly',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 3),
            const Icon(Icons.keyboard_arrow_down_rounded,
                size: 16, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }

  void _showMenu(BuildContext context) {
    final RenderBox button = context.findRenderObject() as RenderBox;
    final RenderBox overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final Offset offset = button.localToGlobal(Offset.zero, ancestor: overlay);
    showMenu<DateFilterType>(
      context: context,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 4,
      position: RelativeRect.fromLTRB(
        offset.dx,
        offset.dy + button.size.height + 4,
        offset.dx + button.size.width,
        offset.dy + button.size.height + 204,
      ),
      items: DateFilterType.values.map((type) {
        final isSel = type == current;
        return PopupMenuItem<DateFilterType>(
          value: type,
          child: Text(_labels[type] ?? '',
              style: TextStyle(
                fontSize: 14,
                fontWeight: isSel ? FontWeight.w600 : FontWeight.w400,
                color: isSel ? AppColors.primary : AppColors.textPrimary,
              )),
        );
      }).toList(),
    ).then((v) {
      if (v != null) onSelected(v);
    });
  }
}

// ── Person toggle — full width, labels only ───────────────────────────────────

class _PersonToggle extends StatelessWidget {
  final bool myShareOnly;
  final ValueChanged<bool> onChanged;
  const _PersonToggle({required this.myShareOnly, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: const Color(0xFFE8E8E8),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ToggleTab(
              label: 'Group',
              selected: !myShareOnly,
              onTap: () => onChanged(false),
            ),
          ),
          Expanded(
            child: _ToggleTab(
              label: 'My share',
              selected: myShareOnly,
              onTap: () => onChanged(true),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ToggleTab(
      {required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.07),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  )
                ]
              : null,
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Month picker sheet ────────────────────────────────────────────────────────

class _MonthPickerSheet extends StatefulWidget {
  final DateTime initial;
  final ValueChanged<DateTime> onSelected;
  const _MonthPickerSheet({required this.initial, required this.onSelected});

  @override
  State<_MonthPickerSheet> createState() => _MonthPickerSheetState();
}

class _MonthPickerSheetState extends State<_MonthPickerSheet> {
  late int _year;
  late int _selectedMonth;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  void initState() {
    super.initState();
    _year = widget.initial.year;
    _selectedMonth = widget.initial.month;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: const Color(0xFFCCCCCC),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                color: _year > 2020
                    ? AppColors.textPrimary
                    : AppColors.textSecondary.withValues(alpha: 0.3),
                onPressed: _year > 2020 ? () => setState(() => _year--) : null,
              ),
              Text('$_year',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600)),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                color: _year < now.year
                    ? AppColors.textPrimary
                    : AppColors.textSecondary.withValues(alpha: 0.3),
                onPressed:
                    _year < now.year ? () => setState(() => _year++) : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 2.2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: List.generate(12, (i) {
              final m = i + 1;
              final isFuture = _year == now.year && m > now.month;
              final isSelected =
                  m == _selectedMonth && _year == widget.initial.year;
              return GestureDetector(
                onTap: isFuture
                    ? null
                    : () {
                        Navigator.pop(context);
                        widget.onSelected(DateTime(_year, m));
                      },
                child: Container(
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.primary
                        : const Color(0xFFEEEEEE),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Text(_months[i],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: isFuture
                            ? AppColors.textSecondary.withValues(alpha: 0.35)
                            : isSelected
                                ? Colors.white
                                : AppColors.textPrimary,
                      )),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
