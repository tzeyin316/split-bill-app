import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';

/// Primary navigation Tab[1] — replaces the Activity placeholder in HomePage.
/// Full tax calculation UI to be built here.
class TaxPage extends StatelessWidget {
  const TaxPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          color: AppColors.background,
          width: double.infinity,
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top + 14,
            left: 20,
            right: 20,
            bottom: 14,
          ),
          child: Center(
            child: Text(
              'Tax Relief',
              style: GoogleFonts.inter(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
        const Expanded(
          child: Center(
            child: Text(
              'Tax Relief — coming soon',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ),
        ),
      ],
    );
  }
}
