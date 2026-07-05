import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_client.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PaymentRemoteDataSource
//
// Plain Supabase CRUD for the payment table. No business logic, no SQLite
// access, no synchronization logic — every method just makes the call and
// lets exceptions propagate. PaymentRepository decides what to do if any of
// these throw.
// ─────────────────────────────────────────────────────────────────────────────

class PaymentRemoteDataSource {
  PaymentRemoteDataSource._();
  static final PaymentRemoteDataSource instance =
      PaymentRemoteDataSource._();

  SupabaseClient get _client => SupabaseClientProvider.client;

  Future<void> insertPayment(Map<String, dynamic> row) {
    return _client.from('payment').insert(row);
  }

  Future<void> updatePaymentFields(
      String paymentId, Map<String, dynamic> fields) {
    return _client.from('payment').update(fields).eq('payment_id', paymentId);
  }

  Future<void> deletePayment(String paymentId) {
    return _client.from('payment').delete().eq('payment_id', paymentId);
  }

  /// Retry-safe upsert, used by the push path.
  Future<void> upsertPayment(Map<String, dynamic> row) {
    return _client.from('payment').upsert(row);
  }

  Future<List<Map<String, dynamic>>> fetchPaymentsByGroupIds(
      List<String> groupIds) async {
    final rows = await _client
        .from('payment')
        .select(
            'payment_id, group_id, from_member_id, to_member_id, description, '
            'ori_amount, converted_amount, currency, exchange_rate, payment_date')
        .inFilter('group_id', groupIds);
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }
}
