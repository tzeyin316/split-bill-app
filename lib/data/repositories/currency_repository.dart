import '../../models/currency_model.dart';
import '../services/currency_api.dart';

class CurrencyRepository {
  CurrencyRepository._();
  static final CurrencyRepository instance = CurrencyRepository._();

  /// Fetches the exchange rate for [currencyCode] relative to [baseCurrency]
  /// on [date] and wraps it in a [CurrencyModel].
  ///
  /// When [baseCurrency] is 'MYR' the BNM middle rate is used directly.
  /// Otherwise a cross rate is calculated via two BNM middle-rate lookups.
  Future<CurrencyModel> fetchRate({
    required String currencyCode,
    required String baseCurrency,
    required DateTime date,
  }) async {
    final double rate;

    if (baseCurrency == 'MYR') {
      rate = await CurrencyApi.fetchMiddleRate(
        currencyCode: currencyCode,
        date: date,
      );
    } else {
      rate = await CurrencyApi.fetchCrossRate(
        fromCurrency: currencyCode,
        toCurrency: baseCurrency,
        date: date,
      );
    }

    return CurrencyModel(
      code: currencyCode,
      rate: rate,
      date: date,
    );
  }

  /// Fetches rates for multiple currencies at once.
  /// Returns a list in the same order as [currencyCodes].
  /// Errors for individual currencies are silently skipped.
  Future<List<CurrencyModel>> fetchRates({
    required List<String> currencyCodes,
    required String baseCurrency,
    required DateTime date,
  }) async {
    final results = <CurrencyModel>[];
    for (final code in currencyCodes) {
      try {
        final model = await fetchRate(
          currencyCode: code,
          baseCurrency: baseCurrency,
          date: date,
        );
        results.add(model);
      } catch (_) {
        // Skip currencies with no available rate for this date
      }
    }
    return results;
  }
}
