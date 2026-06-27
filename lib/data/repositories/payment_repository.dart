import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../models/payment_model.dart';
import '../remote/supabase_client.dart';

class PaymentRepository {
  PaymentRepository._();
  static final PaymentRepository instance = PaymentRepository._();

  SupabaseClient get _client => SupabaseClientProvider.client;
  static const _uuid = Uuid();

  // ── Fetch ─────────────────────────────────────────────────────────────────

  Future<List<PaymentModel>> fetchPayments(String groupId) async {
    final rows = await _client
        .from('payment')
        .select(
            'payment_id, group_id, from_member_id, to_member_id, description, '
            'ori_amount, converted_amount, currency, exchange_rate, payment_date')
        .eq('group_id', groupId)
        .order('payment_date', ascending: false);

    return (rows as List)
        .map((r) => PaymentModel.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  // ── Create ────────────────────────────────────────────────────────────────

  Future<void> createPayment(PaymentModel payment) async {
    await _client.from('payment').insert({
      ...payment.toMap(),
      'payment_id':
          payment.paymentId.isEmpty ? _uuid.v4() : payment.paymentId,
    });
  }

  // ── Update ────────────────────────────────────────────────────────────────

  Future<void> updatePayment(PaymentModel payment) async {
    await _client
        .from('payment')
        .update(payment.toMap()..remove('payment_id'))
        .eq('payment_id', payment.paymentId);
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> deletePayment(String paymentId) async {
    await _client.from('payment').delete().eq('payment_id', paymentId);
  }

  // ── Settlement (quick-settle from GroupHomeTab) ───────────────────────────

  Future<void> createSettlementPayment({
    required String fromMemberId,
    required String toMemberId,
    required String groupId,
    required double amount,
    required String currency,
  }) async {
    await _client.from('payment').insert({
      'payment_id': _uuid.v4(),
      'from_member_id': fromMemberId,
      'to_member_id': toMemberId,
      'group_id': groupId,
      'description': 'Settlement',
      'ori_amount': amount,
      'converted_amount': amount,
      'currency': currency,
      'exchange_rate': 1.0,
      'payment_date': DateTime.now().toUtc().toIso8601String(),
    });
  }
}
