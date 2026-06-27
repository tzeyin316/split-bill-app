class ExpenseModel {
  final String expenseId;
  final String groupId;
  final String paidBy; // member_id
  final String description;
  final String category;
  final double totalAmount;
  final double convertedAmount;
  final String currency;
  final double exchangeRate;
  final String splitMethod;
  final DateTime date;
  final double discount;
  final double rounding;
  final String? incomeTaxCategory;
  final String? incomeTaxMemberId;

  const ExpenseModel({
    required this.expenseId,
    required this.groupId,
    required this.paidBy,
    required this.description,
    required this.category,
    required this.totalAmount,
    required this.convertedAmount,
    required this.currency,
    required this.exchangeRate,
    required this.splitMethod,
    required this.date,
    this.discount = 0.0,
    this.rounding = 0.0,
    this.incomeTaxCategory,
    this.incomeTaxMemberId,
  });

  factory ExpenseModel.fromMap(Map<String, dynamic> map) {
    return ExpenseModel(
      expenseId: map['expense_id'] as String,
      groupId: map['group_id'] as String,
      paidBy: map['paid_by'] as String? ?? '',
      description: map['description'] as String? ?? '',
      category: map['category'] as String? ?? 'Others',
      totalAmount: (map['total_amount'] as num).toDouble(),
      convertedAmount:
          (map['converted_amount'] ?? map['total_amount'] as num).toDouble(),
      currency: map['currency'] as String,
      exchangeRate: (map['exchange_rate'] as num?)?.toDouble() ?? 1.0,
      splitMethod: map['split_method'] as String? ?? 'equal',
      date: DateTime.tryParse(map['date'] as String? ?? '') ?? DateTime.now(),
      discount: (map['discount'] as num?)?.toDouble() ?? 0.0,
      rounding: (map['rounding'] as num?)?.toDouble() ?? 0.0,
      incomeTaxCategory: map['income_tax_category'] as String?,
      incomeTaxMemberId: map['income_tax_member_id'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'expense_id': expenseId,
      'group_id': groupId,
      'paid_by': paidBy,
      'description': description,
      'category': category,
      'total_amount': totalAmount,
      'converted_amount': convertedAmount,
      'currency': currency,
      'exchange_rate': exchangeRate,
      'split_method': splitMethod,
      'date': date.toUtc().toIso8601String(),
      'discount': discount,
      'rounding': rounding,
      'income_tax_category': incomeTaxCategory,
      'income_tax_member_id': incomeTaxMemberId,
    };
  }
}
