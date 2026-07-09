// tax_controller.dart

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/utils/expense_utils.dart';
import '../../../data/repositories/tax_repository.dart';
import '../../../models/tax_relief_model.dart';
import '../../onboarding/controllers/demo_data_controller.dart';

class TaxController {
  TaxController._();
  static final TaxController instance = TaxController._();

  final _repo = TaxRepository.instance;

  static const _bucket = 'receipts'; // adjust to your bucket name

  // ── State ─────────────────────────────────────────────────────────────────

  final ValueNotifier<List<TaxGroupSummary>> groups = ValueNotifier([]);
  final ValueNotifier<bool> loading = ValueNotifier(false);
  final ValueNotifier<bool> imagesLoading = ValueNotifier(false);
  final ValueNotifier<String?> error = ValueNotifier(null);
  final ValueNotifier<List<int>> availableYears =
      ValueNotifier([DateTime.now().year]);
  final ValueNotifier<int> selectedYear =
      ValueNotifier(DateTime.now().year - 1);

  /// expenseId → raw image bytes. Populated in background after cards render.
  /// Used by both the receipt viewer (Image.memory) and PDF generator.
  final Map<String, Uint8List> imageCache = {};

  /// Bumped each time a new image lands in [imageCache]. Widgets that need
  /// to redraw as individual receipts arrive (e.g. a receipt icon flipping
  /// from placeholder to thumbnail) should listen here instead of
  /// [imagesLoading], which only reflects the overall batch in-flight
  /// state and doesn't change per image.
  final ValueNotifier<int> imageCacheTick = ValueNotifier(0);

  // ── Demo load (onboarding tour) ─────────────────────────────────────────
  //
  // Bypasses the real Supabase-backed load entirely. The cards come
  // straight from DemoDataController.demoTaxGroups, matching the same
  // "sample data only, nothing persisted" contract as the demo group.
  Future<void> loadDemo() async {
    loading.value = true;
    error.value = null;
    groups.value =
        _sortByLabelNumber(DemoDataController.instance.demoTaxGroups);
    loading.value = false;
    // Nothing to prefetch — the one demo receipt loads lazily from the
    // bundled asset on tap (see _readReceiptBytes below), and doing it here
    // would just flash the tiny per-icon spinner for no reason.
    imagesLoading.value = false;
  }

  // ── Load ──────────────────────────────────────────────────────────────────

  Future<void> load() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      error.value = 'Not logged in.';
      return;
    }

    loading.value = true;
    error.value = null;
    groups.value = [];
    imageCache.clear();

    try {
      // Fetch available years once
      if (availableYears.value.length == 1) {
        final years = await _repo.fetchAvailableYears(userId: userId);
        availableYears.value = years;
        selectedYear.value = years.last;
      }

      final results = await Future.wait([
        _repo.fetchRawTotals(userId: userId, year: selectedYear.value),
        _repo.fetchExpenseRows(userId: userId, year: selectedYear.value),
      ]);

      final rawTotals = results[0] as Map<String, double>;
      final expenseRows = results[1] as List<TaxExpenseRow>;
      final claimable = applyReliefCaps(rawTotals);

      groups.value = _sortByLabelNumber(_buildGroups(claimable, expenseRows));
    } catch (e) {
      error.value = e.toString();
      debugPrint('[TaxController] load error: $e');
    } finally {
      loading.value = false;
    }

    // Pre-fetch receipt images in background — non-blocking
    _prefetchImages();
  }

  // ── Image pre-fetch ────────────────────────────────────────────────────────

  Future<void> _prefetchImages() async {
    // Collect all expenses that have a receipt path
    final allExpenses = groups.value
        .expand((g) => g.expenses)
        .where((e) => e.hasReceipt)
        .toList();

    if (allExpenses.isEmpty) return;

    imagesLoading.value = true;

    await Future.wait(
      allExpenses.map((e) => _fetchImage(e)),
      eagerError: false,
    );

    imagesLoading.value = false;
  }

  Future<void> _fetchImage(TaxExpenseRow e) async {
    final bytes =
        await _readReceiptBytes(e, signedUrlExpiry: const Duration(hours: 1));
    if (bytes != null) {
      imageCache[e.expenseId] = bytes;
      // Notify listeners so receipt icons update
      imageCacheTick.value++;
    }
  }

  /// Called by viewer when an image wasn't cached (e.g. user tapped before
  /// background fetch completed, or neither source was available at the
  /// time). Fetches on demand and caches the result. Returns null if
  /// neither the local file nor the online copy is available — the viewer
  /// should show "image not available" in that case.
  Future<Uint8List?> getOrFetchImage(TaxExpenseRow e) async {
    if (e.expenseId == DemoDataController.demoTaxReceiptId) {
      final cached = imageCache[e.expenseId];
      if (cached != null) return cached;
      final bytes = await _loadDemoReceiptBytes();
      if (bytes != null) imageCache[e.expenseId] = bytes;
      return bytes;
    }
    if (imageCache.containsKey(e.expenseId)) return imageCache[e.expenseId];
    if (!e.hasReceipt) return null;
    final bytes =
        await _readReceiptBytes(e, signedUrlExpiry: const Duration(minutes: 5));
    if (bytes != null) imageCache[e.expenseId] = bytes;
    return bytes;
  }

  /// Loads the bundled placeholder image for the onboarding tour's one
  /// "has a receipt" demo row, if one was ever added at
  /// assets/demo/receipt.jpg. The tour itself never opens this — it only
  /// shows the receipt icon as present/absent to illustrate both states —
  /// so no bundled asset is actually required; this just degrades to
  /// "image not available" in the viewer instead of throwing if someone
  /// taps the icon and nothing's there.
  Future<Uint8List?> _loadDemoReceiptBytes() async {
    try {
      final data = await rootBundle.load('assets/demo/receipt.jpg');
      return data.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Reads the receipt image bytes: local file first (no network, works
  /// offline), falling back to a signed-URL download from Supabase Storage
  /// if the local file is missing, unreadable, or was never there. Returns
  /// null if neither source works — callers show "image not available".
  Future<Uint8List?> _readReceiptBytes(
    TaxExpenseRow e, {
    required Duration signedUrlExpiry,
  }) async {
    // 1) Local file first — no network call, works offline.
    final localPath = e.localPath;
    if (localPath != null && localPath.isNotEmpty) {
      try {
        final file = File(localPath);
        if (await file.exists()) {
          return await file.readAsBytes();
        }
      } catch (err) {
        debugPrint(
            '[TaxController] local read failed for ${e.expenseId}: $err');
        // Fall through to the online path below.
      }
    }

    // 2) Online fallback — only if there's actually an online_path to try.
    final onlinePath = e.receiptPath;
    if (onlinePath == null || onlinePath.isEmpty) return null;

    try {
      final signedUrl = await Supabase.instance.client.storage
          .from(_bucket)
          .createSignedUrl(onlinePath, signedUrlExpiry.inSeconds);
      final response = await http.get(Uri.parse(signedUrl));
      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
    } catch (err) {
      debugPrint(
          '[TaxController] online fetch failed for ${e.expenseId}: $err');
    }

    // 3) Neither source worked.
    return null;
  }

  // ── Sort ──────────────────────────────────────────────────────────────────
  //
  // Cards are shown in ascending relief-category number (2, 3, 5, 6, 7, 8,
  // 9, ...) rather than whatever order they were built in — kTaxReliefCaps'
  // own order for real data, or DemoDataController's list order for the
  // tour. Pooled categories (mainCode set, e.g. one of 6/7/8 sharing a
  // capGroup of "6_7_8") sort by their own mainCode, not the shared pool
  // id, so they land in their correct numeric position individually.
  List<TaxGroupSummary> _sortByLabelNumber(List<TaxGroupSummary> groups) {
    int keyFor(TaxGroupSummary g) {
      final code = g.mainCode ?? g.capGroup;
      final digits = RegExp(r'^\d+').firstMatch(code)?.group(0);
      return digits != null ? int.parse(digits) : 999;
    }

    final sorted = [...groups];
    sorted.sort((a, b) => keyFor(a).compareTo(keyFor(b)));
    return sorted;
  }

  // ── Build groups ───────────────────────────────────────────────────────────

  List<TaxGroupSummary> _buildGroups(
    Map<String, double> claimable,
    List<TaxExpenseRow> allExpenses,
  ) {
    final result = <TaxGroupSummary>[];

    for (final cap in kTaxReliefCaps) {
      final mainCodes = mainCategoryCodesFor(cap.capGroup);

      // Caps that pool multiple distinct LHDN categories under one shared
      // limit (currently only 6/7/8 sharing RM10,000) are split into one
      // display card per main category, each tagged with the pool's limit.
      if (mainCodes.length > 1) {
        final subClaimableByCode = <String, double>{};
        final subExpensesByCode = <String, List<TaxExpenseRow>>{};
        for (final code in mainCodes) {
          final subCodes =
              cap.codes.where((c) => c.startsWith('$code.')).toList();
          final subClaimable =
              subCodes.fold(0.0, (sum, c) => sum + (claimable[c] ?? 0.0));
          final subExpenses = allExpenses
              .where((e) => subCodes.contains(e.incomeTaxCategory))
              .toList();
          if (subExpenses.isEmpty && subClaimable == 0.0) continue;
          subClaimableByCode[code] =
              double.parse(subClaimable.toStringAsFixed(2));
          subExpensesByCode[code] = subExpenses;
        }

        final poolClaimable =
            subClaimableByCode.values.fold(0.0, (sum, v) => sum + v);

        for (final code in subClaimableByCode.keys) {
          result.add(TaxGroupSummary(
            capGroup: cap.capGroup,
            label: _mainCodeLabel(code),
            claimable: subClaimableByCode[code]!,
            limit: cap.subCaps?[code],
            expenses: subExpensesByCode[code]!,
            mainCode: code,
            poolLimit: cap.totalCap,
            poolClaimable: poolClaimable,
          ));
        }
        continue;
      }

      final groupClaimable =
          cap.codes.fold(0.0, (sum, code) => sum + (claimable[code] ?? 0.0));

      if (groupClaimable == 0.0) {
        final hasExpenses =
            allExpenses.any((e) => cap.codes.contains(e.incomeTaxCategory));
        if (!hasExpenses) continue;
      }

      final groupExpenses = allExpenses
          .where((e) => cap.codes.contains(e.incomeTaxCategory))
          .toList();

      if (groupExpenses.isEmpty && groupClaimable == 0.0) continue;

      result.add(TaxGroupSummary(
        capGroup: cap.capGroup,
        label: _capGroupLabel(cap.capGroup),
        claimable: double.parse(groupClaimable.toStringAsFixed(2)),
        limit: cap.totalCap,
        expenses: groupExpenses,
      ));
    }

    return result;
  }

  String _mainCodeLabel(String code) =>
      kTaxReliefEntries.where((e) => e.code == code).firstOrNull?.label ?? code;

  String _capGroupLabel(String capGroup) {
    const labels = <String, String>{
      '2': 'Parents & Grandparents',
      '3': 'Basic Supporting Equipment',
      '5': 'Education Fees (Self)',
      '6_7_8': 'Medical Expenses',
      '9': 'Lifestyle - Books / Tech / Internet',
      '10': 'Lifestyle - Sports / Gym',
      '11': 'Breastfeeding Equipment',
      '12': 'Child Care Fees',
      '13': 'Net Deposit in SSPN',
      '14': 'Husband / Wife / Alimony',
      '17': 'Life Insurance & EPF',
      '18': 'PRS / Deferred Annuity',
      '19': 'Education & Medical Insurance',
      '20': 'SOCSO / PERKESO',
      '21': 'EV Charging / Food Waste Machine',
      '22': 'Housing Loan Interest',
    };
    return labels[capGroup] ?? capGroup;
  }

  // ── Totals ─────────────────────────────────────────────────────────────────

  double get totalClaimable =>
      groups.value.fold(0.0, (sum, g) => sum + g.claimable);
}
