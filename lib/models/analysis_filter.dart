// lib/features/group/models/analysis_filter.dart

enum DateFilterType { month, year, all, period }

class AnalysisFilter {
  final DateFilterType type;

  /// Used when type == month. Only year + month components matter.
  final DateTime? month;

  /// Used when type == year.
  final int? year;

  /// Used when type == period.
  final DateTime? periodStart;
  final DateTime? periodEnd;

  /// false = group total, true = logged-in user's share
  final bool myShareOnly;

  const AnalysisFilter({
    this.type = DateFilterType.all,
    this.month,
    this.year,
    this.periodStart,
    this.periodEnd,
    this.myShareOnly = false,
  });

  AnalysisFilter copyWith({
    DateFilterType? type,
    DateTime? month,
    int? year,
    DateTime? periodStart,
    DateTime? periodEnd,
    bool? myShareOnly,
  }) {
    return AnalysisFilter(
      type: type ?? this.type,
      month: month ?? this.month,
      year: year ?? this.year,
      periodStart: periodStart ?? this.periodStart,
      periodEnd: periodEnd ?? this.periodEnd,
      myShareOnly: myShareOnly ?? this.myShareOnly,
    );
  }

  /// Step forward (+1) or backward (-1) within the current filter type.
  /// No-op for [DateFilterType.all] and [DateFilterType.period].
  AnalysisFilter step(int delta) {
    final now = DateTime.now();
    switch (type) {
      case DateFilterType.month:
        final base = month ?? DateTime(now.year, now.month);
        final next = DateTime(base.year, base.month + delta);
        // Don't go into the future
        if (next.isAfter(DateTime(now.year, now.month))) return this;
        return copyWith(month: next);

      case DateFilterType.year:
        final base = year ?? now.year;
        final next = base + delta;
        if (next > now.year) return this;
        if (next < 2020) return this;
        return copyWith(year: next);

      case DateFilterType.all:
      case DateFilterType.period:
        return this;
    }
  }

  /// Human-readable label for the top bar.
  String get label {
    const months = [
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
    switch (type) {
      case DateFilterType.month:
        if (month == null) return 'Month';
        return '${months[month!.month - 1]} ${month!.year}';

      case DateFilterType.year:
        if (year == null) return 'Year';
        return '$year';

      case DateFilterType.all:
        return 'All time';

      case DateFilterType.period:
        if (periodStart == null || periodEnd == null) return 'Period';
        String fmt(DateTime d) =>
            '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
        return '${fmt(periodStart!)} – ${fmt(periodEnd!)}';
    }
  }

  /// Whether the forward arrow should be shown as active.
  bool get canStepForward {
    final now = DateTime.now();
    switch (type) {
      case DateFilterType.month:
        final base = month ?? DateTime(now.year, now.month);
        return base.year < now.year ||
            (base.year == now.year && base.month < now.month);
      case DateFilterType.year:
        return (year ?? now.year) < now.year;
      case DateFilterType.all:
      case DateFilterType.period:
        return false;
    }
  }

  /// Whether the backward arrow should be shown as active.
  bool get canStepBackward {
    switch (type) {
      case DateFilterType.month:
        final base = month ?? DateTime.now();
        return base.year > 2020 || base.month > 1;
      case DateFilterType.year:
        return (year ?? DateTime.now().year) > 2020;
      case DateFilterType.all:
      case DateFilterType.period:
        return false;
    }
  }

  /// Returns the resolved (start, end) UTC range for Supabase queries.
  /// Returns null when type == all (no date filter applied).
  (DateTime, DateTime)? get dateRange {
    switch (type) {
      case DateFilterType.all:
        return null;

      case DateFilterType.month:
        if (month == null) return null;
        final start = DateTime.utc(month!.year, month!.month, 1);
        final end = DateTime.utc(month!.year, month!.month + 1, 1)
            .subtract(const Duration(microseconds: 1));
        return (start, end);

      case DateFilterType.year:
        if (year == null) return null;
        final start = DateTime.utc(year!, 1, 1);
        final end = DateTime.utc(year! + 1, 1, 1)
            .subtract(const Duration(microseconds: 1));
        return (start, end);

      case DateFilterType.period:
        if (periodStart == null || periodEnd == null) return null;
        final start = DateTime.utc(
            periodStart!.year, periodStart!.month, periodStart!.day);
        final end = DateTime.utc(
                periodEnd!.year, periodEnd!.month, periodEnd!.day, 23, 59, 59)
            .subtract(const Duration(microseconds: 1));
        return (start, end);
    }
  }
}
