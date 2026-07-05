import 'package:flutter/foundation.dart';
import '../local/local_database.dart';
import '../local/payment_local.dart';
import '../remote/payment_remote.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PaymentRepository
//
// Business logic for payment. Offline-first throughout: every write lands
// in SQLite immediately (so the UI never blocks on connectivity), then a
// best-effort push happens right away — on failure the row just stays
// pending/tombstoned and gets retried by the next SyncService sync.
//
// Payment has no child tables, so this is considerably simpler than
// ExpenseRepository — no cascade, no wipe-and-reinsert, no storage upload.
//
// createPayment / updatePayment:  offline-first (write local, push now)
// deletePayment:                  offline-first tombstone + best-effort push
// getPaymentsByGroup / getPayment: local-first reads
// pushPendingPayments / pullPayments: for SyncService
// ─────────────────────────────────────────────────────────────────────────────

class PaymentRepository {
  PaymentRepository._();
  static final PaymentRepository instance = PaymentRepository._();

  final PaymentLocalDataSource _local = PaymentLocalDataSource.instance;
  final PaymentRemoteDataSource _remote = PaymentRemoteDataSource.instance;

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE — offline-first
  // ══════════════════════════════════════════════════════════════════════════

  /// [row] must already include 'payment_id'.
  Future<void> createPayment(Map<String, dynamic> row) async {
    final paymentId = row['payment_id'] as String;
    await _local.insertPaymentLocal(row);
    await _pushPayment(paymentId, row);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // UPDATE — offline-first
  // ══════════════════════════════════════════════════════════════════════════

  /// [fields] should NOT include payment_id or any sync_* columns.
  Future<void> updatePayment({
    required String paymentId,
    required Map<String, dynamic> fields,
  }) async {
    await _local.updatePaymentFields(
      paymentId: paymentId,
      fields: fields,
      syncStatus: LocalDatabase.statusPending,
    );

    final row = await _local.getPayment(paymentId);
    if (row != null) {
      await _pushPayment(paymentId, row);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DELETE — offline-first, no children to cascade
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> deletePayment(String paymentId) async {
    await _local.deleteOrMarkPending(paymentId);

    try {
      await _remote.deletePayment(paymentId);
      await _local.hardDelete(paymentId);
    } catch (e) {
      debugPrint(
          '[PaymentRepository] deletePayment push failed ($paymentId): $e');
      // Offline or failed — stays tombstoned; the next sync's generic
      // delete-push phase (SyncService._pushDeletes) retries it.
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LOCAL-FIRST READS
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> getPaymentsByGroup(String groupId) {
    return _local.getPaymentsByGroup(groupId);
  }

  Future<Map<String, dynamic>?> getPayment(String paymentId) {
    return _local.getPayment(paymentId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Sync coordination (called by SyncService)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> pushPendingPayments() async {
    final rows = await _local.getPending();
    for (final row in rows) {
      await _pushPayment(row['payment_id'] as String, row);
    }
  }

  Future<void> _pushPayment(String paymentId, Map<String, dynamic> row) async {
    try {
      await _remote.upsertPayment(_stripSync(row));
      await _local.markSynced(paymentId);
    } catch (e) {
      await _local.setSyncError(paymentId, _shortError(e));
      debugPrint('[PaymentRepository] payment push failed ($paymentId): $e');
    }
  }

  Future<void> pullPayments(List<String> groupIds,
      {bool throwOnError = false}) async {
    if (groupIds.isEmpty) return;
    try {
      final rows = await _remote.fetchPaymentsByGroupIds(groupIds);

      final remoteIdsByGroup = <String, List<String>>{};
      for (final r in rows) {
        final gid = r['group_id'] as String;
        remoteIdsByGroup
            .putIfAbsent(gid, () => [])
            .add(r['payment_id'] as String);
        await _local.upsertSynced(r);
      }
      for (final gid in groupIds) {
        await _local.pruneStale(gid, remoteIdsByGroup[gid] ?? []);
      }
    } catch (e) {
      debugPrint('[PaymentRepository] payments pull failed: $e');
      if (throwOnError) rethrow;
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  Map<String, dynamic> _stripSync(Map<String, dynamic> row) {
    final copy = Map<String, dynamic>.from(row);
    copy.remove('sync_status');
    copy.remove('sync_error');
    return copy;
  }

  String _shortError(Object e) {
    final s = e.toString();
    return s.length <= 200 ? s : s.substring(0, 200);
  }
}
