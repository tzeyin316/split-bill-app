import 'local_database.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PaymentLocal
//
// Plain SQLite CRUD for the payment table. No business logic, no internet
// checking, no synchronization logic — PaymentRepository decides what to
// write and why; this class just writes and reads exactly what it's told.
//
// Named queries (getPaymentsByGroup, getPayment) are written directly
// against LocalDatabase's shared `database` connection, the same way
// PaymentRemote writes directly against `_client`. Everything else here
// maps straight onto one of LocalDatabase's generic sync-state primitives
// (insertLocal, upsertSynced, markSynced, setSyncError, getUnsynced,
// deleteOrMarkPending, hardDelete, pruneStaleRows), which stay shared and
// reused as-is — payment has no child tables, so there's less of that
// distinction to draw here than in Expense or Group.
// ─────────────────────────────────────────────────────────────────────────────

class PaymentLocal {
  PaymentLocal._();
  static final PaymentLocal instance = PaymentLocal._();

  final LocalDatabase _db = LocalDatabase.instance;

  // ── Reads ──────────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getPaymentsByGroup(String groupId) async {
    final db = await _db.database;
    return db.query('payment',
        where: 'group_id = ? AND sync_status != 2',
        whereArgs: [groupId],
        orderBy: 'payment_date DESC');
  }

  /// Single-payment read, for the payment detail page.
  Future<Map<String, dynamic>?> getPayment(String paymentId) async {
    final db = await _db.database;
    final rows = await db.query(
      'payment',
      where: 'payment_id = ? AND sync_status != 2',
      whereArgs: [paymentId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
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
