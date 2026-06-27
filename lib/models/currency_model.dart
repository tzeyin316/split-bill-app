class CurrencyModel {
  final String code;
  final double rate;
  final DateTime date;

  const CurrencyModel({
    required this.code,
    required this.rate,
    required this.date,
  });

  factory CurrencyModel.fromMap(Map<String, dynamic> map) {
    return CurrencyModel(
      code: map['code'] as String,
      rate: (map['rate'] as num).toDouble(),
      date: DateTime.tryParse(map['date'] as String? ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'code': code,
      'rate': rate,
      'date': date.toIso8601String(),
    };
  }
}
