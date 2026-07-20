import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/receipt_scan_result_model.dart';

class ReceiptScanException implements Exception {
  final String message;
  ReceiptScanException(this.message);

  @override
  String toString() => message;
}

/// AI model used to parse a receipt image — mirrors the `provider` field
/// the `parse-receipt` Edge Function switches on. Purely for side-by-side
/// testing; there's no "best" one baked in here.
enum ReceiptScanModel {
  gemini('gemini', 'Gemini'),
  mistral('mistral', 'Mistral (OCR + Medium)'),
  nanonets('nanonets', 'Nanonets');

  final String value;
  final String label;

  const ReceiptScanModel(this.value, this.label);
}

/// Calls the `parse-receipt` Edge Function, which proxies the image to
/// the selected [ReceiptScanModel]. Provider API keys stay server-side —
/// this class never touches them directly, mirroring how [CurrencyApi]
/// calls a public BNM endpoint without needing a credential at all.
class ReceiptScanApi {
  ReceiptScanApi._();

  static final _client = Supabase.instance.client;

  static Future<ReceiptScanResult> scanReceipt({
    required List<int> imageBytes,
    required String mimeType,
    required ReceiptScanModel model,
  }) async {
    try {
      final base64Image = base64Encode(imageBytes);

      final response = await _client.functions.invoke(
        'parse-receipt',
        body: {
          'image': base64Image,
          'mimeType': mimeType,
          'provider': model.value,
        },
      );

      final data = response.data;
      if (response.status != 200 || data is! Map || data['data'] == null) {
        final message = (data is Map ? data['error'] as String? : null) ??
            'Could not read the receipt. Please enter the details manually.';
        throw ReceiptScanException(message);
      }

      final receiptData = Map<String, dynamic>.from(data['data'] as Map);

      // The Edge Function already converts a `receipt_found: false` result
      // into a non-200 response (see supabase/functions/parse-receipt),
      // so this normally never fires. Kept as a direct check on the raw
      // field — rather than the previous total/items/taxes heuristic — as
      // defense-in-depth in case a provider response ever reaches here
      // with receipt_found: false under a 200 status.
      if (receiptData['receipt_found'] == false) {
        throw ReceiptScanException(
          'No receipt detected in the image. Please try again or enter details manually.',
        );
      }

      return ReceiptScanResult.fromJson(receiptData);
    } on FunctionException catch (e) {
      final details = e.details;
      final message = (details is Map ? details['error'] as String? : null) ??
          'Could not read the receipt. Please enter the details manually.';
      throw ReceiptScanException(message);
    } on ReceiptScanException {
      rethrow;
    } catch (e) {
      throw ReceiptScanException(
        'Something went wrong scanning the receipt. Please enter the details manually.',
      );
    }
  }
}
