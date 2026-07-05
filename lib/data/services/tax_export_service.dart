// tax_export_service.dart
// Location: lib/features/tax/services/tax_export_service.dart
// If placed elsewhere, adjust the relative import paths below.
//
// Required packages (add to pubspec.yaml if not already present):
//   path_provider: ^2.1.0
//   permission_handler: ^11.0.0
//
// Android — add to AndroidManifest.xml (inside <manifest>):
//   <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"
//       android:maxSdkVersion="28"/>
//   <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"
//       android:maxSdkVersion="32"/>
//
// Android — add to android/app/build.gradle under android {}:
//   compileSdkVersion 34  (or higher)
//
// iOS — add to Info.plist (not strictly required for app sandbox, but good practice):
//   No special key needed; files saved to app Documents are accessible via Files app
//   if UIFileSharingEnabled and LSSupportsOpeningDocumentsInPlace are set to YES.

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/repositories/tax_repository.dart';
import '../../features/tax/controllers/tax_controller.dart';
import 'tax_pdf_generator.dart';

class TaxExportService {
  TaxExportService._();

  static final _repo = TaxRepository.instance;
  static final _ctrl = TaxController.instance;

  static Future<void> export(BuildContext context) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    final overlay = _showLoadingOverlay(context);

    try {
      final profile = await _repo.fetchUserProfile(userId: userId);

      // Guarantee the data matches the currently selected year before
      // generating — selectedYear updates synchronously the moment the
      // user taps a year arrow, but the actual fetch is async. Without
      // this, tapping export right after switching years could generate a
      // PDF labelled with the new year but still showing the previous
      // year's data. load() is local-first and near-instant, so re-running
      // it here even when nothing's actually stale costs effectively
      // nothing.
      await _ctrl.load();

      // load() kicks off the receipt-image prefetch in the background
      // without awaiting it — wait for that to finish too, so images are
      // actually in imageCache before generating.
      if (_ctrl.imagesLoading.value) {
        await Future.doWhile(() async {
          await Future.delayed(const Duration(milliseconds: 200));
          return _ctrl.imagesLoading.value;
        });
      }

      final pdfBytes = await TaxPdfGenerator.generate(
        groups: _ctrl.groups.value,
        year: _ctrl.selectedYear.value,
        userName: profile.name,
        userEmail: profile.email,
        imageCache: _ctrl.imageCache,
      );

      final safeName = profile.name.trim().isEmpty
          ? 'tax_relief'
          : profile.name.trim().replaceAll(RegExp(r'[^\w]'), '_');
      final filename = 'tax_relief_${_ctrl.selectedYear.value}_$safeName.pdf';

      final savedPath = await _saveToDevice(pdfBytes, filename);

      overlay.remove();

      if (context.mounted) {
        if (savedPath != null) {
          _showSuccessSnackbar(context, savedPath);
        } else {
          _showErrorSnackbar(
              context, 'Could not save file — storage permission denied.');
        }
      }
    } catch (e) {
      overlay.remove();
      if (context.mounted) {
        _showErrorSnackbar(context, 'Failed to generate PDF: $e');
      }
      debugPrint('[TaxExportService] export error: $e');
    }
  }

  // ── Save to device ────────────────────────────────────────────────────────

  /// Saves [bytes] to the most appropriate public or app-scoped directory.
  /// Returns the saved file path on success, null if permission was denied.
  static Future<String?> _saveToDevice(
    List<int> bytes,
    String filename,
  ) async {
    if (Platform.isAndroid) {
      return _saveAndroid(bytes, filename);
    } else if (Platform.isIOS) {
      return _saveIos(bytes, filename);
    }
    // Fallback for other platforms (desktop etc.)
    return _saveFallback(bytes, filename);
  }

  /// Android: save to Downloads folder.
  ///
  /// API 29+ (Android 10+): scoped storage means no runtime permission is
  ///   needed to write to the public Downloads directory via direct path.
  /// API <= 28 (Android 9): WRITE_EXTERNAL_STORAGE runtime permission required.
  static Future<String?> _saveAndroid(
    List<int> bytes,
    String filename,
  ) async {
    final sdkInt = await _androidSdkInt();

    if (sdkInt <= 28) {
      // Android 9 and below only — request legacy WRITE permission
      final granted = await _requestLegacyStoragePermission();
      if (!granted) return null;
    }
    // Android 10+ — no permission needed, write directly

    // Public Downloads directory — always present on physical devices
    const downloadsPath = '/storage/emulated/0/Download';
    try {
      final dir = Directory(downloadsPath);
      if (await dir.exists()) {
        final file = File('$downloadsPath/$filename');
        await file.writeAsBytes(bytes, flush: true);
        return file.path;
      }
    } catch (_) {
      // Fall through to app-scoped external dir
    }

    // Fallback: app-scoped external files directory (always accessible)
    final extDir = await getExternalStorageDirectory();
    if (extDir != null) {
      final file = File('${extDir.path}/$filename');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    }

    return null;
  }

  /// iOS: save to the app's Documents directory, which is accessible via the
  /// Files app when UIFileSharingEnabled = YES in Info.plist.
  static Future<String?> _saveIos(
    List<int> bytes,
    String filename,
  ) async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// Fallback for other platforms.
  static Future<String?> _saveFallback(
    List<int> bytes,
    String filename,
  ) async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  // ── Permission ────────────────────────────────────────────────────────────

  /// Returns the Android SDK int by reading the system property.
  /// Falls back to 30 (Android 11) if detection fails -- safe default
  /// that skips the legacy permission request.
  static Future<int> _androidSdkInt() async {
    try {
      final result = await Process.run('getprop', ['ro.build.version.sdk']);
      return int.tryParse(result.stdout.toString().trim()) ?? 30;
    } catch (_) {
      return 30;
    }
  }

  /// Only called on Android API <= 28. Requests WRITE_EXTERNAL_STORAGE.
  static Future<bool> _requestLegacyStoragePermission() async {
    final status = await Permission.storage.status;
    if (status.isGranted) return true;
    if (status.isPermanentlyDenied) return false;
    final result = await Permission.storage.request();
    return result.isGranted;
  }

  // ── UI helpers ────────────────────────────────────────────────────────────

  static void _showSuccessSnackbar(BuildContext context, String savedPath) {
    final isDownloads = savedPath.contains('Download');
    final locationLabel = isDownloads ? 'Downloads folder' : 'Files app';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        backgroundColor: const Color(0xFF1E1E1E),
        duration: const Duration(seconds: 4),
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded,
                color: Color(0xFF4CAF50), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PDF downloaded',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    'Saved to your $locationLabel',
                    style: const TextStyle(
                      color: Color(0xFFAAAAAA),
                      fontSize: 12,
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

  static void _showErrorSnackbar(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        backgroundColor: const Color(0xFF1E1E1E),
        duration: const Duration(seconds: 4),
        content: Row(
          children: [
            const Icon(Icons.error_outline_rounded,
                color: Color(0xFFEF5350), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static OverlayEntry _showLoadingOverlay(BuildContext context) {
    final entry = OverlayEntry(
      builder: (_) => const ColoredBox(
        color: Color(0x66000000),
        child: Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(strokeWidth: 2),
                  SizedBox(height: 16),
                  Text('Generating PDF…', style: TextStyle(fontSize: 14)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    return entry;
  }
}
