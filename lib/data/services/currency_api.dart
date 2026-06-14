import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

/// Thrown when the BNM exchange-rate API call fails or returns no usable
/// rate. [message] is safe to show directly to the user (e.g. in a SnackBar)
/// and, when possible, includes the raw BNM payload so the actual response
/// shape can be inspected.
class CurrencyApiException implements Exception {
  final String message;
  const CurrencyApiException(this.message);

  @override
  String toString() => message;
}

/// Thin client around Bank Negara Malaysia's public Exchange Rate API.
/// Docs: https://apikijangportal.bnm.gov.my/openapi
///
/// Endpoint: GET /public/exchange-rate/{currency_code}/date/{yyyy-mm-dd}
/// Required header: Accept: application/vnd.BNM.API.v1+json
class CurrencyApi {
  CurrencyApi._();

  static const _baseUrl = 'https://api.bnm.gov.my/public/exchange-rate';

  /// Fetches the BNM middle rate for [currencyCode] (3-letter ISO code, e.g.
  /// 'USD') on [date]. The result is expressed as "1 [currencyCode] = result
  /// MYR" — i.e. the value to put directly into the app's exchange-rate
  /// field.
  ///
  /// Throws [CurrencyApiException] if the request fails, the response can't
  /// be parsed, or BNM has no rate published for that currency/date.
  static Future<double> fetchMiddleRate({
    required String currencyCode,
    required DateTime date,
  }) async {
    final code = currencyCode.trim().toUpperCase();
    final dateStr = _formatDate(date);
    final uri = Uri.parse('$_baseUrl/$code/date/$dateStr')
        .replace(queryParameters: {'session': '1700', 'quote': 'rm'});

    http.Response response;
    try {
      response = await http.get(
        uri,
        headers: const {'Accept': 'application/vnd.BNM.API.v1+json'},
      );
    } catch (e) {
      // Network-level failure: no connection, DNS, SSL, CORS (web), etc.
      debugPrint('[CurrencyApi] request failed for $uri -> $e');
      throw const CurrencyApiException(
          'Could not connect to the exchange rate service. '
          'Please check your internet connection and try again.');
    }

    // Always log the raw exchange — visible in `flutter run` / `adb logcat`
    // — so the actual response shape can be inspected regardless of whether
    // parsing below succeeds.
    debugPrint('[CurrencyApi] GET $uri -> HTTP ${response.statusCode}');
    debugPrint('[CurrencyApi] body: ${response.body}');

    if (response.statusCode == 404) {
      // BNM returns 404 when no rate exists for that currency/date combination.
      throw const CurrencyApiException(
          'No exchange rate available for the selected currency and date. '
          'Try a different date or check that the currency is supported.');
    }

    if (response.statusCode != 200) {
      throw CurrencyApiException(
          'Unable to retrieve the exchange rate right now (error ${response.statusCode}). '
          'Please check your internet connection and try again.');
    }

    dynamic body;
    try {
      body = jsonDecode(response.body);
    } catch (e) {
      throw const CurrencyApiException(
          'Received an unexpected response from the exchange rate service. '
          'Please try again later.');
    }

    final middleRate = _extractMiddleRate(body);

    if (middleRate == null) {
      // 200 OK but middle_rate was absent — rate not published for this pair.
      throw CurrencyApiException(
          'The exchange rate for $code on $dateStr isn\'t available yet. '
          'Rates are usually published on business days — try the previous working day.');
    }

    return middleRate;
  }

  /// Fetches the cross rate between [fromCurrency] and [toCurrency] on [date],
  /// both expressed relative to MYR via BNM's middle rate.
  ///
  /// Formula: 1 [fromCurrency] = (fromMyr ÷ toMyr) [toCurrency]
  ///
  /// Both legs are fetched concurrently. If either leg returns null the method
  /// throws [CurrencyApiException] with a user-friendly message.
  static Future<double> fetchCrossRate({
    required String fromCurrency,
    required String toCurrency,
    required DateTime date,
  }) async {
    final from = fromCurrency.trim().toUpperCase();
    final to = toCurrency.trim().toUpperCase();

    // Fetch both legs in parallel.
    final results = await Future.wait([
      fetchMiddleRate(currencyCode: from, date: date),
      fetchMiddleRate(currencyCode: to, date: date),
    ]);

    final fromMyr = results[0];
    final toMyr = results[1];

    if (toMyr <= 0) {
      throw CurrencyApiException(
          'Could not calculate the $from → $to rate because the $to rate '
          'returned from BNM was invalid.');
    }

    // e.g. 1 USD = 4.0565 MYR, 1 SGD = 3.2000 MYR → 1 USD = 4.0565/3.2000 SGD
    return double.parse((fromMyr / toMyr).toStringAsFixed(6));
  }

  /// Walks the BNM response looking for a 'middle_rate' value, whether
  /// nested under data.rate (single-result shape), inside a list of
  /// per-session entries, or present at the top level of an entry — BNM's
  /// shape can vary slightly depending on the query.
  static double? _extractMiddleRate(dynamic body) {
    if (body is! Map) return null;
    final data = body['data'];

    final entries = <Map>[];
    if (data is List) {
      entries.addAll(data.whereType<Map>());
    } else if (data is Map) {
      entries.add(data);
    }

    for (final entry in entries) {
      // Nested shape: { ..., "rate": { "middle_rate": 4.056, ... } }
      final rate = entry['rate'];
      if (rate is Map && rate['middle_rate'] != null) {
        final v = rate['middle_rate'];
        if (v is num) return v.toDouble();
      }
      // Flat shape: { ..., "middle_rate": 4.056, ... }
      final flat = entry['middle_rate'];
      if (flat is num) return flat.toDouble();
    }
    return null;
  }

  static String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _truncate(String s, [int max = 400]) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
