class ExpenseSplitModel {
  final String splitId;
  final String expenseId;
  final String debtorId;
  final String creditorId;
  final double amountOwed;
  final double convertedAmtOwed;

  const ExpenseSplitModel({
    required this.splitId,
    required this.expenseId,
    required this.debtorId,
    required this.creditorId,
    required this.amountOwed,
    required this.convertedAmtOwed,
  });

  factory ExpenseSplitModel.fromMap(Map<String, dynamic> map) {
    return ExpenseSplitModel(
      splitId: map['split_id'] as String,
      expenseId: map['expense_id'] as String,
      debtorId: map['debtor_id'] as String,
      creditorId: map['creditor_id'] as String,
      amountOwed: (map['amount_owed'] as num).toDouble(),
      convertedAmtOwed: (map['converted_amt_owed'] as num).toDouble(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'split_id': splitId,
      'expense_id': expenseId,
      'debtor_id': debtorId,
      'creditor_id': creditorId,
      'amount_owed': amountOwed,
      'converted_amt_owed': convertedAmtOwed,
    };
  }
}
