import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PaymentLocalDataSource
//
// Plain SQLite CRUD for the payment table. No business logic, no internet
// checking, no synchronization logic — PaymentRepository decides what to
// write and why; this class just writes and reads exactly what it's told.
// Unlike expense, payment has no child tables — every method here maps
// straight onto one of LocalDatabase's existing generic primitives.
// ─────────────────────────────────────────────────────────────────────────────

class PaymentLocalDataSource {
  PaymentLocalDataSource._();
  static final PaymentLocalDataSource instance = PaymentLocalDataSource._();

  final LocalDatabase _db = LocalDatabase.instance;

  // ── Reads ──────────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getPaymentsByGroup(String groupId) {
    return _db.getPaymentsByGroup(groupId);
  }

  Future<Map<String, dynamic>?> getPayment(String paymentId) {
    return _db.getPayment(paymentId);
  }

  // ── Writes: create ──────────────────────────────────────────────────────────

  Future<void> insertPaymentLocal(Map<String, dynamic> row) {
    return _db.insertLocal('payment', row);
  }

  // ── Writes: update ──────────────────────────────────────────────────────────

  /// Updates the payment row's fields in place, writing whatever
  /// [syncStatus]/[syncError] the repository decided on.
  Future<void> updatePaymentFields({
    required String paymentId,
    required Map<String, dynamic> fields,
    required int syncStatus,
    String? syncError,
  }) async {
    final db = await _db.database;
    await db.update(
      'payment',
      {...fields, 'sync_status': syncStatus, 'sync_error': syncError},
      where: 'payment_id = ?',
      whereArgs: [paymentId],
    );
  }

  // ── Post-push status ─────────────────────────────────────────────────────

  Future<void> markSynced(String paymentId) {
    return _db.markSynced('payment', paymentId);
  }

  Future<void> setSyncError(String paymentId, String message) {
    return _db.setSyncError('payment', paymentId, message);
  }

  // ── Delete lifecycle ────────────────────────────────────────────────────────

  Future<void> deleteOrMarkPending(String paymentId) {
    return _db.deleteOrMarkPending('payment', paymentId);
  }

  Future<void> hardDelete(String paymentId) {
    return _db.hardDelete('payment', paymentId);
  }

  // ── Push-side reads ────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getPending() {
    return _db.getUnsynced('payment');
  }

  // ── Pull-side reconciliation ─────────────────────────────────────────────

  Future<void> upsertSynced(Map<String, dynamic> row) {
    return _db.upsertSynced('payment', row);
  }

  Future<void> pruneStale(String groupId, List<String> remoteIds) {
    return _db.pruneStaleRows('payment', 'group_id', groupId, remoteIds);
  }
}
