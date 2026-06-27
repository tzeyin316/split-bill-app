import 'package:flutter/foundation.dart';
import '../../../data/repositories/payment_repository.dart';
import '../../../models/payment_model.dart';

class PaymentController {
  PaymentController._();
  static final PaymentController instance = PaymentController._();

  final _repo = PaymentRepository.instance;

  // ── Exposed state ─────────────────────────────────────────────────────────

  final ValueNotifier<List<PaymentModel>> payments = ValueNotifier([]);
  final ValueNotifier<PaymentModel?> selectedPayment = ValueNotifier(null);
  final ValueNotifier<bool> loading = ValueNotifier(false);
  final ValueNotifier<String?> error = ValueNotifier(null);

  // ── Load ──────────────────────────────────────────────────────────────────

  Future<void> loadPayments(String groupId) async {
    loading.value = true;
    error.value = null;
    try {
      payments.value = await _repo.fetchPayments(groupId);
    } catch (e) {
      error.value = 'Could not load payments.';
      debugPrint('[PaymentController] loadPayments error: $e');
    } finally {
      loading.value = false;
    }
  }

  // ── Create ────────────────────────────────────────────────────────────────

  Future<void> createPayment(PaymentModel payment) async {
    loading.value = true;
    error.value = null;
    try {
      await _repo.createPayment(payment);
    } catch (e) {
      error.value = 'Could not save payment.';
      debugPrint('[PaymentController] createPayment error: $e');
      rethrow;
    } finally {
      loading.value = false;
    }
  }

  // ── Update ────────────────────────────────────────────────────────────────

  Future<void> updatePayment(PaymentModel payment) async {
    loading.value = true;
    error.value = null;
    try {
      await _repo.updatePayment(payment);
    } catch (e) {
      error.value = 'Could not update payment.';
      debugPrint('[PaymentController] updatePayment error: $e');
      rethrow;
    } finally {
      loading.value = false;
    }
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> deletePayment(String paymentId) async {
    loading.value = true;
    error.value = null;
    try {
      await _repo.deletePayment(paymentId);
      payments.value =
          payments.value.where((p) => p.paymentId != paymentId).toList();
    } catch (e) {
      error.value = 'Could not delete payment.';
      debugPrint('[PaymentController] deletePayment error: $e');
      rethrow;
    } finally {
      loading.value = false;
    }
  }
}
