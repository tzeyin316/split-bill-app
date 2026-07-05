// tax_relief_model.dart

/// One expense row inside an expanded tax category card.
class TaxExpenseRow {
  final String expenseId;
  final String incomeTaxCategory; // e.g. '6.1', '9', '17.2'
  final DateTime date;
  final String description;
  final double myrAmount;

  /// local_path from the receipt table — the original picked/scanned file
  /// still on-device, if it hasn't been cleaned up. Checked first: reading
  /// this needs no network call and works offline.
  final String? localPath;

  /// online_path from the receipt table; null = never uploaded (or no
  /// receipt at all — see hasReceipt for that distinction).
  final String? receiptPath;

  const TaxExpenseRow({
    required this.expenseId,
    required this.incomeTaxCategory,
    required this.date,
    required this.description,
    required this.myrAmount,
    this.localPath,
    this.receiptPath,
  });

  /// True if there's a receipt to show at all, from either source — a
  /// receipt captured offline and not yet synced still counts.
  bool get hasReceipt =>
      (localPath != null && localPath!.isNotEmpty) ||
      (receiptPath != null && receiptPath!.isNotEmpty);
}

/// One cap group shown as an expandable card.
class TaxGroupSummary {
  final String capGroup; // e.g. '2', '6_7_8', '9' — cap-definition lookup key
  final String label;
  final double claimable; // already capped, never exceeds limit
  final double? limit; // outer cap e.g. 10000; null when this card shares
  // a pooled cap with no individual number of its own (see poolLimit)
  final List<TaxExpenseRow> expenses;

  /// Set only when this card represents one main category within a
  /// pooled cap shared by several categories (e.g. '6', '7', '8' all
  /// sharing one RM10,000 limit). [capGroup] stays the pool's identifier
  /// so cap lookups keep working; this overrides it for display.
  final String? mainCode;

  /// The shared pool's outer cap, set alongside [mainCode].
  final double? poolLimit;

  /// The pool's current combined claimable total across all its cards,
  /// set alongside [mainCode]. Used to render a "Pooled limit" pill.
  final double? poolClaimable;

  const TaxGroupSummary({
    required this.capGroup,
    required this.label,
    required this.claimable,
    this.limit,
    required this.expenses,
    this.mainCode,
    this.poolLimit,
    this.poolClaimable,
  });

  int get missingReceiptCount => expenses.where((e) => !e.hasReceipt).length;
}
