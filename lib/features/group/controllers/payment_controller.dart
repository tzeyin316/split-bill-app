import '../../../data/repositories/payment_repository.dart';
import '../../onboarding/controllers/demo_data_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PaymentController
//
// Thin adapter over PaymentRepository — never touches SQLite or Supabase
// directly. Works with raw row maps (Supabase-shaped column names), matching
// what payment_sheet.dart/payment_detail_page.dart already build directly;
// there's no separate typed model layer here.
// ─────────────────────────────────────────────────────────────────────────────

class PaymentController {
  PaymentController._();
  static final PaymentController instance = PaymentController._();

  final PaymentRepository _repository = PaymentRepository.instance;

  Future<void> createPayment(Map<String, dynamic> row) {
    return _repository.createPayment(row);
  }

  Future<void> updatePayment({
    required String paymentId,
    required Map<String, dynamic> fields,
  }) {
    return _repository.updatePayment(paymentId: paymentId, fields: fields);
  }

  Future<void> deletePayment(String paymentId) {
    return _repository.deletePayment(paymentId);
  }

  Future<List<Map<String, dynamic>>> getPaymentsByGroup(String groupId) {
    if (groupId == DemoDataController.demoGroupId) {
      return Future.value(DemoDataController.instance.demoPayments);
    }
    return _repository.getPaymentsByGroup(groupId);
  }

  Future<Map<String, dynamic>?> getPayment(String paymentId) {
    return _repository.getPayment(paymentId);
  }
}
