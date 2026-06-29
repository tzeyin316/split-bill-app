// tax_relief_model.dart

/// One expense row inside an expanded tax category card.
class TaxExpenseRow {
  final String expenseId;
  final String incomeTaxCategory; // e.g. '6.1', '9', '17.2'
  final DateTime date;
  final String description;
  final double myrAmount;
  final String?
      receiptPath; // online_path from receipt table; null = no receipt

  const TaxExpenseRow({
    required this.expenseId,
    required this.incomeTaxCategory,
    required this.date,
    required this.description,
    required this.myrAmount,
    this.receiptPath,
  });

  bool get hasReceipt => receiptPath != null && receiptPath!.isNotEmpty;
}

/// One cap group shown as an expandable card.
class TaxGroupSummary {
  final String capGroup; // e.g. '2', '6_7_8', '9'
  final String label;
  final double claimable; // already capped, never exceeds limit
  final double limit; // outer cap e.g. 10000
  final List<TaxExpenseRow> expenses;

  const TaxGroupSummary({
    required this.capGroup,
    required this.label,
    required this.claimable,
    required this.limit,
    required this.expenses,
  });

  int get missingReceiptCount => expenses.where((e) => !e.hasReceipt).length;
}
