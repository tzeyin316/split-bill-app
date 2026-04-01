// lib/models/expense.dart

class ExpenseItem {
  final String name;
  final double quantity;
  final double price;
  final double total;

  ExpenseItem({
    required this.name,
    required this.quantity,
    required this.price,
    required this.total,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'quantity': quantity,
    'price': price,
    'total': total,
  };

  factory ExpenseItem.fromJson(Map<String, dynamic> json) => ExpenseItem(
    name: json['name'] ?? '',
    quantity: (json['quantity'] ?? 1).toDouble(),
    price: (json['price'] ?? 0).toDouble(),
    total: (json['total'] ?? 0).toDouble(),
  );
}

// class TaxItem {
//   final String taxType;
//   final double taxAmount;
//   final double taxRate;

//   TaxItem({
//     required this.taxType,
//     required this.taxAmount,
//     required this.taxRate,
//   });

//   factory TaxItem.fromJson(Map<String, dynamic> json) => TaxItem(
//         taxType: json['tax_type'] ?? '',
//         taxAmount: (json['tax_amount'] ?? 0).toDouble(),
//         taxRate: (json['tax_rate'] ?? 0).toDouble(),
//       );

//   Map<String, dynamic> toJson() => {
//         'tax_type': taxType,
//         'tax_amount': taxAmount,
//         'tax_rate': taxRate,
//       };
// }

class ExpenseTax {
  final String taxType;
  final double taxRate;
  final double taxAmount;

  ExpenseTax({
    required this.taxType,
    required this.taxRate,
    required this.taxAmount,
  });

  Map<String, dynamic> toJson() => {
    'tax_type': taxType,
    'tax_rate': taxRate,
    'tax_amount': taxAmount,
  };

  factory ExpenseTax.fromJson(Map<String, dynamic> json) => ExpenseTax(
    taxType: json['tax_type'] ?? '',
    taxRate: (json['tax_rate'] ?? 0).toDouble(),
    taxAmount: (json['tax_amount'] ?? 0).toDouble(),
  );
}

class Expense {
  final int? id;
  final String description;
  final String date;
  final String currency;
  final String category;
  final List<ExpenseItem> items;
  final List<ExpenseTax> taxes;
  final double? discount;
  final double? rounding;
  final double totalAmount;
  final String? incomeTaxCategory;
  final String paidBy;
  final List<String> splitWith;

  Expense({
    this.id,
    required this.description,
    required this.date,
    this.currency = 'MYR',
    this.category = '',
    this.items = const [],
    this.taxes = const [],
    this.discount,
    this.rounding,
    required this.totalAmount,
    this.incomeTaxCategory,
    this.paidBy = 'Alex (me)',
    this.splitWith = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'description': description,
      'date': date,
      'currency': currency,
      'category': category,
      'items': _encodeItems(),
      'taxes': _encodeTaxes(),
      'discount': discount ?? 0.0,
      'rounding': rounding ?? 0.0,
      'total_amount': totalAmount,
      'income_tax_category': incomeTaxCategory,
      'paid_by': paidBy,
      'split_with': splitWith.join(','),
    };
  }

  String _encodeItems() {
    if (items.isEmpty) return '';
    // Simple CSV-like encoding: name|qty|price|total per item, separated by ;
    return items
        .map((i) => '${i.name}|${i.quantity}|${i.price}|${i.total}')
        .join(';');
  }

  String _encodeTaxes() {
    if (taxes.isEmpty) return '';
    return taxes
        .map((t) => '${t.taxType}|${t.taxRate}|${t.taxAmount}')
        .join(';');
  }

  factory Expense.fromMap(Map<String, dynamic> map) {
    return Expense(
      id: map['id'],
      description: map['description'] ?? '',
      date: map['date'] ?? '',
      currency: map['currency'] ?? 'MYR',
      category: map['category'] ?? '',
      items: _decodeItems(map['items'] ?? ''),
      taxes: _decodeTaxes(map['taxes'] ?? ''),
      discount: (map['discount'] ?? 0.0).toDouble(),
      rounding: (map['rounding'] ?? 0.0).toDouble(),
      totalAmount: (map['total_amount'] ?? 0.0).toDouble(),
      incomeTaxCategory: map['income_tax_category'],
      paidBy: map['paid_by'] ?? 'Alex (me)',
      splitWith: map['split_with'] != null && map['split_with'].isNotEmpty
          ? (map['split_with'] as String).split(',')
          : [],
    );
  }

  static List<ExpenseItem> _decodeItems(String raw) {
    if (raw.isEmpty) return [];
    return raw
        .split(';')
        .map((s) {
          final parts = s.split('|');
          if (parts.length < 4) return null;
          return ExpenseItem(
            name: parts[0],
            quantity: double.tryParse(parts[1]) ?? 1,
            price: double.tryParse(parts[2]) ?? 0,
            total: double.tryParse(parts[3]) ?? 0,
          );
        })
        .whereType<ExpenseItem>()
        .toList();
  }

  static List<ExpenseTax> _decodeTaxes(String raw) {
    if (raw.isEmpty) return [];
    return raw
        .split(';')
        .map((s) {
          final parts = s.split('|');
          if (parts.length < 3) return null;
          return ExpenseTax(
            taxType: parts[0],
            taxRate: double.tryParse(parts[1]) ?? 0,
            taxAmount: double.tryParse(parts[2]) ?? 0,
          );
        })
        .whereType<ExpenseTax>()
        .toList();
  }

  factory Expense.fromJson(Map<String, dynamic> json) {
    return Expense(
      description: json['description'] ?? json['merchant'] ?? '',
      date: json['date'] ?? '',
      currency: json['currency'] ?? 'MYR',
      category: json['category'] ?? '',
      items: (json['items'] as List<dynamic>? ?? [])
          .map((e) => ExpenseItem.fromJson(e))
          .toList(),
      taxes: (json['taxes'] as List<dynamic>? ?? [])
          .map((e) => ExpenseTax.fromJson(e))
          .toList(),
      discount: (json['discount'] ?? 0).toDouble(),
      rounding: (json['rounding'] ?? 0).toDouble(),
      totalAmount: (json['total_amount'] ?? json['total'] ?? 0).toDouble(),
      incomeTaxCategory: json['income_tax_category'],
      paidBy: 'Alex (me)',
      splitWith: [],
    );
  }
}
