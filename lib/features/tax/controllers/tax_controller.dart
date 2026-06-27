import 'package:flutter/foundation.dart';
import '../../../data/repositories/currency_repository.dart';
import '../../../models/currency_model.dart';

class TaxController {
  TaxController._();
  static final TaxController instance = TaxController._();

  final _currencyRepo = CurrencyRepository.instance;

  // ── Exposed state ─────────────────────────────────────────────────────────

  final ValueNotifier<CurrencyModel?> rate = ValueNotifier(null);
  final ValueNotifier<bool> loading = ValueNotifier(false);
  final ValueNotifier<String?> error = ValueNotifier(null);

  // ── Fetch rate ────────────────────────────────────────────────────────────

  Future<void> fetchRate({
    required String currencyCode,
    required String baseCurrency,
    required DateTime date,
  }) async {
    loading.value = true;
    error.value = null;
    try {
      rate.value = await _currencyRepo.fetchRate(
        currencyCode: currencyCode,
        baseCurrency: baseCurrency,
        date: date,
      );
    } catch (e) {
      error.value = e.toString();
      debugPrint('[TaxController] fetchRate error: $e');
    } finally {
      loading.value = false;
    }
  }

  // ── Calculate ─────────────────────────────────────────────────────────────

  /// Returns the tax-relief-eligible amount in [baseCurrency] for a given
  /// [amount] in [currency], using the loaded [rate].
  /// Returns null if no rate is loaded.
  double? calculateRelief({
    required double amount,
    required String currency,
    required String baseCurrency,
  }) {
    if (currency == baseCurrency) return amount;
    final r = rate.value;
    if (r == null) return null;
    return double.parse((amount * r.rate).toStringAsFixed(2));
  }
}
