// tax_receipt_viewer.dart

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/tax_relief_model.dart';
import '../controllers/tax_controller.dart';

/// Fullscreen receipt viewer.
/// Reads from TaxController.imageCache first (instant).
/// Falls back to on-demand fetch if not yet cached.
class TaxReceiptViewer extends StatefulWidget {
  const TaxReceiptViewer({super.key, required this.expense});

  final TaxExpenseRow expense;

  static Future<void> show(BuildContext context, TaxExpenseRow expense) {
    return showDialog(
      context: context,
      barrierColor: Colors.black87,
      builder: (_) => TaxReceiptViewer(expense: expense),
    );
  }

  @override
  State<TaxReceiptViewer> createState() => _TaxReceiptViewerState();
}

class _TaxReceiptViewerState extends State<TaxReceiptViewer> {
  final _ctrl = TaxController.instance;
  late Future<Uint8List?> _imagesFuture;

  @override
  void initState() {
    super.initState();
    _imagesFuture = _ctrl.getOrFetchImage(widget.expense);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Stack(
        children: [
          FutureBuilder<Uint8List?>(
            future: _imagesFuture,
            builder: (_, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return _placeholder();
              }
              final bytes = snap.data;
              if (bytes == null || bytes.isEmpty) {
                return _errorWidget();
              }
              return ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: InteractiveViewer(
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => _errorWidget(),
                  ),
                ),
              );
            },
          ),

          // Close button
          Positioned(
            top: 8,
            right: 8,
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.close, size: 18, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeholder() => Container(
        width: double.infinity,
        height: 300,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Center(
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );

  Widget _errorWidget() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined,
                size: 48, color: AppColors.textSecondary),
            const SizedBox(height: 16),
            Text(
              'Could not load receipt',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'The file may have been deleted or is unavailable.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                  fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
      );
}
