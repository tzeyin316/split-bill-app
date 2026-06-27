class PaymentModel {
  final String paymentId;
  final String groupId;
  final String fromMemberId;
  final String toMemberId;
  final String? description;
  final double oriAmount;
  final double convertedAmount;
  final String currency;
  final double exchangeRate;
  final DateTime date;

  const PaymentModel({
    required this.paymentId,
    required this.groupId,
    required this.fromMemberId,
    required this.toMemberId,
    this.description,
    required this.oriAmount,
    required this.convertedAmount,
    required this.currency,
    this.exchangeRate = 1.0,
    required this.date,
  });

  factory PaymentModel.fromMap(Map<String, dynamic> map) {
    return PaymentModel(
      paymentId: map['payment_id'] as String,
      groupId: map['group_id'] as String,
      fromMemberId: map['from_member_id'] as String,
      toMemberId: map['to_member_id'] as String,
      description: map['description'] as String?,
      oriAmount: (map['ori_amount'] as num).toDouble(),
      convertedAmount:
          (map['converted_amount'] ?? map['ori_amount'] as num).toDouble(),
      currency: map['currency'] as String,
      exchangeRate: (map['exchange_rate'] as num?)?.toDouble() ?? 1.0,
      date: DateTime.tryParse(map['payment_date'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'payment_id': paymentId,
      'group_id': groupId,
      'from_member_id': fromMemberId,
      'to_member_id': toMemberId,
      'description': description,
      'ori_amount': oriAmount,
      'converted_amount': convertedAmount,
      'currency': currency,
      'exchange_rate': exchangeRate,
      'payment_date': date.toUtc().toIso8601String(),
    };
  }
}
