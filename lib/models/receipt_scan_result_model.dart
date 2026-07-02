/// Typed result of a Gemini receipt scan, as returned by the
/// `parse-receipt` Edge Function. Kept separate from [ExpenseModel] since
/// this represents an AI *suggestion* to review, not a persisted row.
class ReceiptScanResult {
  final String description;
  final DateTime? date;
  final String currency;
  final String category;
  final List<ScannedItem> items;
  final List<ScannedTax> taxes;
  final double discount;
  final double rounding;
  final double totalAmount;
  final String? incomeTaxCategory;

  const ReceiptScanResult({
    required this.description,
    this.date,
    required this.currency,
    required this.category,
    required this.items,
    required this.taxes,
    required this.discount,
    required this.rounding,
    required this.totalAmount,
    this.incomeTaxCategory,
  });

  factory ReceiptScanResult.fromJson(Map<String, dynamic> json) {
    return ReceiptScanResult(
      description: (json['description'] as String? ?? '').trim(),
      date: _parseDdMmYyyy(json['date'] as String?),
      currency: (json['currency'] as String? ?? '').trim().toUpperCase(),
      category: (json['category'] as String? ?? '').trim(),
      items: (json['items'] as List? ?? [])
          .map((e) =>
              ScannedItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      taxes: (json['taxes'] as List? ?? [])
          .map((e) =>
              ScannedTax.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      discount: _toDouble(json['discount']) ?? 0,
      rounding: _toDouble(json['rounding']) ?? 0,
      totalAmount: _toDouble(json['total_amount']) ?? 0,
      incomeTaxCategory: (json['income_tax_category'] as String?)?.trim(),
    );
  }
}

class ScannedItem {
  final String name;
  final double quantity;
  final double price; // unit price
  final double total;

  const ScannedItem({
    required this.name,
    required this.quantity,
    required this.price,
    required this.total,
  });

  factory ScannedItem.fromJson(Map<String, dynamic> json) => ScannedItem(
        name: (json['name'] as String? ?? '').trim(),
        quantity: _toDouble(json['quantity']) ?? 1,
        price: _toDouble(json['price']) ?? 0,
        total: _toDouble(json['total']) ?? 0,
      );
}

class ScannedTax {
  final String taxType;
  final double taxAmount;
  final double? taxRate; // decimal, e.g. 0.06 for 6%

  const ScannedTax({
    required this.taxType,
    required this.taxAmount,
    this.taxRate,
  });

  factory ScannedTax.fromJson(Map<String, dynamic> json) => ScannedTax(
        taxType: (json['tax_type'] as String? ?? '').trim(),
        taxAmount: _toDouble(json['tax_amount']) ?? 0,
        taxRate: _toDouble(json['tax_rate']),
      );
}

double? _toDouble(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

/// Parses Gemini's `DD/MM/YYYY` date string. Returns null on anything
/// unparseable so the form just falls back to today's date rather than
/// throwing mid-autofill.
DateTime? _parseDdMmYyyy(String? s) {
  if (s == null || s.trim().isEmpty) return null;
  final parts = s.trim().split('/');
  if (parts.length != 3) return null;
  final day = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final year = int.tryParse(parts[2]);
  if (day == null || month == null || year == null) return null;
  try {
    return DateTime(year, month, day);
  } catch (_) {
    return null;
  }
}
