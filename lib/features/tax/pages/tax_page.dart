// tax_page.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/tax_relief_model.dart';
import '../controllers/tax_controller.dart';
import '../../../data/services/tax_export_service.dart';
import '../widgets/tax_category_card.dart';

const _kOrange = Color(0xFFE07B2A);

class TaxPage extends StatefulWidget {
  const TaxPage({super.key});

  @override
  State<TaxPage> createState() => _TaxPageState();
}

class _TaxPageState extends State<TaxPage> {
  final _ctrl = TaxController.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _ctrl.load();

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
          IconButton(
            onPressed: () => TaxExportService.export(context),
            icon: const Icon(
              Icons.upload_file_rounded,
              size: 22,
              color: AppColors.textSecondary,
            ),
            padding: const EdgeInsets.all(8),
            constraints: const BoxConstraints(),
            splashRadius: 20,
            tooltip: 'Export PDF',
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
            itemBuilder: (_, i) => TaxCategoryCard(
              group: groups[i],
              imagesLoading: _ctrl.imagesLoading,
            ),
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

  String _fmt(double v) => v
      .toStringAsFixed(2)
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},');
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
