// lib/features/group/controllers/analysis_controller.dart

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../models/analysis_filter.dart';
import '../../../data/repositories/analysis_repository.dart';
import '../../onboarding/controllers/demo_data_controller.dart';

class AnalysisController extends ChangeNotifier {
  final _repo = AnalysisRepository.instance;

  // ── Identity ───────────────────────────────────────────────────────────────

  late String _groupId;
  String? _memberId; // null if user has no member row in this group

  // ── State ──────────────────────────────────────────────────────────────────

  AnalysisFilter _filter = const AnalysisFilter();
  AnalysisFilter get filter => _filter;

  Map<String, double> _categoryTotals = {};
  Map<String, double> get categoryTotals => _categoryTotals;

  double get grandTotal =>
      _categoryTotals.values.fold(0.0, (sum, v) => sum + v);

  bool _loading = false;
  bool get loading => _loading;

  String? _error;
  String? get error => _error;

  // ── Init ───────────────────────────────────────────────────────────────────

  /// Call once when the tab mounts. Resolves memberId then fetches data.
  Future<void> init(String groupId) async {
    _groupId = groupId;

    if (groupId == DemoDataController.demoGroupId) {
      _memberId = DemoDataController.meId;
    } else {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId != null) {
        _memberId = await _repo.fetchMemberId(
          groupId: groupId,
          userId: userId,
        );
      }
    }

    // Default to current month
    final now = DateTime.now();
    _filter = AnalysisFilter(
      type: DateFilterType.month,
      month: DateTime(now.year, now.month),
    );

    await _fetch();
  }

  // ── Filter setters ─────────────────────────────────────────────────────────

  Future<void> setDateFilter(
    DateFilterType type, {
    DateTime? month,
    int? year,
    DateTime? periodStart,
    DateTime? periodEnd,
  }) async {
    _filter = _filter.copyWith(
      type: type,
      month: month,
      year: year,
      periodStart: periodStart,
      periodEnd: periodEnd,
    );
    await _fetch();
  }

  /// Step the date filter forward (+1) or backward (-1).
  Future<void> step(int delta) async {
    final next = _filter.step(delta);
    if (next == _filter) return; // no change (at boundary)
    _filter = next;
    await _fetch();
  }

  Future<void> setMyShareOnly(bool value) async {
    if (_filter.myShareOnly == value) return;
    _filter = _filter.copyWith(myShareOnly: value);
    await _fetch();
  }

  // ── Fetch ──────────────────────────────────────────────────────────────────

  Future<void> _fetch() async {
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      if (_groupId == DemoDataController.demoGroupId) {
        // Demo data ignores date filtering entirely — always the full
        // set, since simulating period boundaries adds nothing here.
        _categoryTotals = _filter.myShareOnly
            ? DemoDataController.instance.demoMyShareCategoryTotals
            : DemoDataController.instance.demoCategoryTotals;
      } else {
        final range = _filter.dateRange;
        final start = range?.$1;
        final end = range?.$2;

        if (_filter.myShareOnly) {
          if (_memberId == null) {
            // User has no member row — show empty
            _categoryTotals = {};
          } else {
            _categoryTotals = await _repo.fetchMyShareTotals(
              groupId: _groupId,
              memberId: _memberId!,
              start: start,
              end: end,
            );
          }
        } else {
          _categoryTotals = await _repo.fetchGroupTotals(
            groupId: _groupId,
            start: start,
            end: end,
          );
        }
      }
    } catch (e) {
      _error = 'Failed to load data. Please try again.';
      _categoryTotals = {};
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
