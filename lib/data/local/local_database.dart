import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/expense_utils.dart' show kGroupCurrencies;

// Derived from kGroupCurrencies (expense_utils.dart) rather than hardcoded
// here a second time — that list already has to match Supabase's own CHECK
// constraint exactly; a third independent copy just for SQLite was one more
// place for the two to silently drift apart (e.g. a currency added to the
// picker but forgotten here would pass validation right up until the local
// insert, then fail a CHECK constraint that nothing else was aware existed).
final String _kCurrencyList =
    kGroupCurrencies.map((c) => "'${c.$2}'").join(',');

class LocalDatabase {
  LocalDatabase._();
  static final LocalDatabase instance = LocalDatabase._();

  Database? _db;

  Future<Database> get database async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, AppConstants.localDbName);
    return openDatabase(
      path,
      version: AppConstants.localDbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      // Required for all FOREIGN KEY constraints to be enforced in SQLite
      onOpen: (db) async => await db.execute('PRAGMA foreign_keys = ON'),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // Enable FK enforcement for this connection too
    await db.execute('PRAGMA foreign_keys = ON');

    // ── Sync columns ────────────────────────────────────────────────────────
    // Every table that can be created offline carries local-only columns
    // that never exist in Supabase:
    //   sync_status  0 = pending  (needs a create/update push — covers both
    //                              "just created" and "edited since last sync")
    //                1 = synced   (matches Supabase as of the last push/pull)
    //                2 = delete_pending (user deleted this row; it's already
    //                              synced = 1 on Supabase, kept as a
    //                              tombstone until the delete itself is
    //                              pushed, then hard-deleted for real)
    //   sync_error   NULL normally; set to a short message if a push failed,
    //                cleared again on the next successful push. Lets the UI
    //                distinguish "still pending" from "actually stuck".
    //
    // Every table carries sync_status uniformly (simpler than tracking which
    // tables have which local-only columns), but profile/group/member never
    // actually write a 2 — a group, the current user's own profile, and a
    // membership row (which only ever changes status, e.g. to 'left', and is
    // never actually deleted) have no delete-pending case to reach.
    //
    // A row that's still sync_status = 0 (never pushed) when the user
    // deletes it is hard-deleted immediately instead of tombstoned —
    // Supabase never knew it existed, so there's nothing to push a delete
    // for. See deleteOrMarkPending.

    // ── profile ────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS profile (
        user_id     TEXT PRIMARY KEY,
        username    TEXT NOT NULL,
        email       TEXT,
        created_at  TEXT NOT NULL,
        sync_status INTEGER NOT NULL DEFAULT 0,
        sync_error  TEXT
      )
    ''');

    // ── group ──────────────────────────────────────────────────────────────
    // base_currency CHECK mirrors the Supabase constraint exactly (MYR included).
    await db.execute('''
      CREATE TABLE IF NOT EXISTS "group" (
        group_id      TEXT PRIMARY KEY,
        group_name    TEXT NOT NULL,
        group_code    TEXT NOT NULL UNIQUE
                      CHECK (group_code GLOB '[0-9][0-9][0-9][0-9][0-9][0-9]'),
        base_currency TEXT NOT NULL
                      CHECK (base_currency IN ($_kCurrencyList)),
        created_by    TEXT REFERENCES profile(user_id) ON DELETE SET NULL,
        created_at    TEXT NOT NULL DEFAULT (datetime('now')),
        sync_status   INTEGER NOT NULL DEFAULT 0,
        sync_error    TEXT
      )
    ''');

    // ── member ─────────────────────────────────────────────────────────────
    // status: matches Supabase CHECK ('active', 'left', 'pending')
    // UNIQUE (user_id, group_id): matches Supabase unique constraint
    // sync_status never reaches 2 here — a member row is never deleted,
    // only its status changes (e.g. to 'left').
    await db.execute('''
      CREATE TABLE IF NOT EXISTS member (
        member_id    TEXT PRIMARY KEY,
        user_id      TEXT REFERENCES profile(user_id) ON DELETE CASCADE,
        group_id     TEXT NOT NULL REFERENCES "group"(group_id) ON DELETE CASCADE,
        display_name TEXT,
        status       TEXT NOT NULL DEFAULT 'active'
                     CHECK (status IN ('active', 'left', 'pending')),
        sync_status  INTEGER NOT NULL DEFAULT 0,
        sync_error   TEXT,
        UNIQUE (user_id, group_id)
      )
    ''');

    // ── expense ────────────────────────────────────────────────────────────
    // currency CHECK and split_method CHECK mirror Supabase exactly.
    // discount/rounding added to match Supabase (written by expense_sheet).
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expense (
        expense_id          TEXT PRIMARY KEY,
        group_id            TEXT NOT NULL REFERENCES "group"(group_id) ON DELETE CASCADE,
        date                TEXT NOT NULL,
        category            TEXT,
        total_amount        REAL NOT NULL,
        currency            TEXT NOT NULL
                            CHECK (currency IN ($_kCurrencyList)),
        converted_amount    REAL NOT NULL,
        split_method        TEXT NOT NULL DEFAULT 'equal'
                            CHECK (split_method IN ('equal', 'amount', 'item')),
        paid_by               TEXT REFERENCES member(member_id) ON DELETE RESTRICT,
        income_tax_member_id  TEXT REFERENCES member(member_id) ON DELETE SET NULL,
        income_tax_category TEXT DEFAULT NULL,
        exchange_rate       REAL NOT NULL DEFAULT 1.0,
        discount            REAL NOT NULL DEFAULT 0,
        rounding            REAL NOT NULL DEFAULT 0,
        myr_amount          REAL NOT NULL DEFAULT 0,
        description         TEXT NOT NULL DEFAULT '',
        created_at          TEXT NOT NULL DEFAULT (datetime('now')),
        sync_status         INTEGER NOT NULL DEFAULT 0,
        sync_error          TEXT
      )
    ''');

    // ── tax ────────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tax (
        tax_id     TEXT PRIMARY KEY,
        expense_id TEXT NOT NULL REFERENCES expense(expense_id) ON DELETE CASCADE,
        tax_name   TEXT NOT NULL,
        tax_rate   REAL NOT NULL,
        tax_amount REAL NOT NULL,
        converted_tax_amt REAL NOT NULL,
        sync_status INTEGER NOT NULL DEFAULT 0,
        sync_error TEXT
      )
    ''');

    // ── split ──────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS split (
        split_id    TEXT PRIMARY KEY,
        expense_id  TEXT NOT NULL REFERENCES expense(expense_id) ON DELETE CASCADE,
        debtor_id   TEXT NOT NULL REFERENCES member(member_id) ON DELETE RESTRICT,
        creditor_id TEXT NOT NULL REFERENCES member(member_id) ON DELETE RESTRICT,
        amount_owed REAL NOT NULL,
        converted_amt_owed REAL NOT NULL,
        sync_status INTEGER NOT NULL DEFAULT 0,
        sync_error  TEXT
      )
    ''');

    // ── item ───────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS item (
        item_id    TEXT PRIMARY KEY,
        expense_id TEXT NOT NULL REFERENCES expense(expense_id) ON DELETE CASCADE,
        item_name  TEXT NOT NULL,
        quantity   INTEGER NOT NULL DEFAULT 1,
        unit_price REAL NOT NULL,
        converted_price REAL NOT NULL,
        sync_status INTEGER NOT NULL DEFAULT 0,
        sync_error TEXT
      )
    ''');

    // ── item_assignment ────────────────────────────────────────────────────
    // Composite PK (item_id, member_id) mirrors Supabase. quantity_assigned
    // has a CHECK (> 0) matching the remote constraint.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS item_assignment (
        item_id           TEXT NOT NULL REFERENCES item(item_id) ON DELETE CASCADE,
        member_id         TEXT NOT NULL REFERENCES member(member_id) ON DELETE RESTRICT,
        quantity_assigned REAL NOT NULL CHECK (quantity_assigned > 0),
        sync_status       INTEGER NOT NULL DEFAULT 0,
        sync_error        TEXT,
        PRIMARY KEY (item_id, member_id)
      )
    ''');

    // ── receipt ────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS receipt (
        receipt_id  TEXT PRIMARY KEY,
        expense_id  TEXT NOT NULL REFERENCES expense(expense_id) ON DELETE CASCADE,
        local_path  TEXT,
        online_path TEXT,
        sync_status INTEGER NOT NULL DEFAULT 0,
        sync_error  TEXT
      )
    ''');

    // ── payment ────────────────────────────────────────────────────────────
    // from_member_id / to_member_id reference member (not profile) — matches
    // Supabase. CHECK (from != to) mirrors the Supabase table-level check.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS payment (
        payment_id   TEXT PRIMARY KEY,
        from_member_id TEXT NOT NULL REFERENCES member(member_id) ON DELETE RESTRICT,
        to_member_id   TEXT NOT NULL REFERENCES member(member_id) ON DELETE RESTRICT,
        group_id     TEXT NOT NULL REFERENCES "group"(group_id) ON DELETE CASCADE,
        description  TEXT,
        ori_amount       REAL NOT NULL,
        converted_amount       REAL NOT NULL,
        currency     TEXT NOT NULL
                     CHECK (currency IN ($_kCurrencyList)),
        exchange_rate REAL NOT NULL DEFAULT 1.0,
        payment_date TEXT NOT NULL DEFAULT (datetime('now')),
        sync_status  INTEGER NOT NULL DEFAULT 0,
        sync_error   TEXT,
        CHECK (from_member_id != to_member_id)
      )
    ''');

    // ── currency_rate_cache ────────────────────────────────────────────────
    // Local-only. Not in Supabase. Stores the last successfully fetched BNM
    // rate per (currency_code, base_currency, date) so an offline expense can
    // prefill a plausible rate. Manual entry remains the fallback when there's
    // no cached rate.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS currency_rate_cache (
        currency_code TEXT NOT NULL,
        base_currency TEXT NOT NULL,
        date          TEXT NOT NULL,
        rate          REAL NOT NULL,
        fetched_at    TEXT NOT NULL,
        PRIMARY KEY (currency_code, base_currency, date)
      )
    ''');
  }

  // ── Upgrade ───────────────────────────────────────────────────────────────
  // Called when AppConstants.localDbVersion is bumped.
  // Drop and recreate all tables so constraints are applied to existing installs.
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    await db.execute('PRAGMA foreign_keys = OFF');

    // Drop in reverse FK dependency order
    for (final table in [
      'currency_rate_cache',
      'payment',
      'receipt',
      'item_assignment',
      'item',
      'split',
      'tax',
      'expense',
      'member',
      '"group"',
      'profile',
    ]) {
      await db.execute('DROP TABLE IF EXISTS $table');
    }

    await db.execute('PRAGMA foreign_keys = ON');
    await _onCreate(db, newVersion);
  }

  // ── Profile ───────────────────────────────────────────────────────────────
  // Kept here (rather than moved into ProfileLocalDataSource) because these
  // two are plain CRUD with callers outside the profile feature — insertProfile
  // in particular is likely called at sign-up by AuthController. The
  // business-logic profile writes (username update's online-first/fallback
  // decision) now live in ProfileRepository/ProfileLocalDataSource instead.

  Future<void> insertProfile({
    required String userId,
    required String username,
    required String email,
    required String createdAt,
  }) async {
    final db = await database;
    await db.insert(
      'profile',
      {
        'user_id': userId,
        'username': username,
        'email': email,
        'created_at': createdAt,
        'sync_status': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> updateProfile({
    required String userId,
    required String username,
    required String email,
    required String createdAt,
  }) async {
    final db = await database;
    await db.insert(
      'profile',
      {
        'user_id': userId,
        'username': username,
        'email': email,
        'created_at': createdAt,
        'sync_status': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Group ─────────────────────────────────────────────────────────────────

  Future<void> insertGroup({
    required String groupId,
    required String groupName,
    required String groupCode,
    required String baseCurrency,
    required String? createdBy,
    required String createdAt,
  }) async {
    final db = await database;
    await db.insert(
      '"group"',
      {
        'group_id': groupId,
        'group_name': groupName,
        'group_code': groupCode,
        'base_currency': baseCurrency,
        'created_by': createdBy,
        'created_at': createdAt,
        'sync_status': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Updates group_name for the edit-group online-first-with-fallback flow:
  /// pass synced = true after a successful Supabase update, or synced =
  /// false with [syncError] set when it fails so SyncService's group push
  /// retries it on the next sync.
  Future<void> updateGroupName({
    required String groupId,
    required String groupName,
    required bool synced,
    String? syncError,
  }) async {
    final db = await database;
    await db.update(
      '"group"',
      {
        'group_name': groupName,
        'sync_status': synced ? 1 : 0,
        'sync_error': syncError,
      },
      where: 'group_id = ?',
      whereArgs: [groupId],
    );
  }

  Future<void> insertGroupSynced({
    required String groupId,
    required String groupName,
    required String groupCode,
    required String baseCurrency,
    required String? createdBy,
    required String createdAt,
  }) async {
    final db = await database;
    await db.insert(
      '"group"',
      {
        'group_id': groupId,
        'group_name': groupName,
        'group_code': groupCode,
        'base_currency': baseCurrency,
        'created_by': createdBy,
        'created_at': createdAt,
        'sync_status': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Member ────────────────────────────────────────────────────────────────

  Future<void> insertMember({
    required String memberId,
    required String groupId,
    required String displayName,
    String? userId,
  }) async {
    final db = await database;
    await db.insert(
      'member',
      {
        'member_id': memberId,
        'user_id': userId,
        'group_id': groupId,
        'display_name': displayName,
        'status': (userId != null && userId.isNotEmpty) ? 'active' : 'pending',
        'sync_status': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Setting a user_id means this slot is being claimed, so status flips to
  /// active in the same write — a member row should never end up with a
  /// user_id while still sitting at 'pending'.
  Future<void> setMemberUserId({
    required String memberId,
    required String userId,
  }) async {
    final db = await database;
    await db.update(
        'member', {'user_id': userId, 'status': 'active', 'sync_status': 0},
        where: 'member_id = ?', whereArgs: [memberId]);
  }

  /// Updates the CURRENT user's own membership status for [groupId] — looked
  /// up by group_id + user_id rather than member_id, since only the current
  /// user's own row keeps a real user_id locally (everyone else's is stored
  /// as null). Used by leave-group's online-first-with-fallback flow: pass
  /// synced = true after a successful Supabase update, or synced = false
  /// with [syncError] set when it fails so SyncService's member push retries
  /// it on the next sync.
  Future<void> updateMemberStatus({
    required String groupId,
    required String userId,
    required String status,
    required bool synced,
    String? syncError,
  }) async {
    final db = await database;
    await db.update(
      'member',
      {
        'status': status,
        'sync_status': synced ? 1 : 0,
        'sync_error': syncError,
      },
      where: 'group_id = ? AND user_id = ?',
      whereArgs: [groupId, userId],
    );
  }

  /// member_id-keyed variant of updateMemberStatus — used by edit_group_page
  /// to remove or otherwise change status for *any* member of the group
  /// (not just the current user's own row), since the editor already has
  /// the target member_id on hand.
  Future<void> updateMemberStatusById({
    required String memberId,
    required String status,
    required bool synced,
    String? syncError,
  }) async {
    final db = await database;
    await db.update(
      'member',
      {
        'status': status,
        'sync_status': synced ? 1 : 0,
        'sync_error': syncError,
      },
      where: 'member_id = ?',
      whereArgs: [memberId],
    );
  }

  /// Updates display_name for the edit-group online-first-with-fallback
  /// flow — same synced/syncError contract as updateMemberStatusById.
  Future<void> updateMemberDisplayName({
    required String memberId,
    required String displayName,
    required bool synced,
    String? syncError,
  }) async {
    final db = await database;
    await db.update(
      'member',
      {
        'display_name': displayName,
        'sync_status': synced ? 1 : 0,
        'sync_error': syncError,
      },
      where: 'member_id = ?',
      whereArgs: [memberId],
    );
  }

  Future<void> insertMemberSynced({
    required String memberId,
    required String groupId,
    required String displayName,
    String? userId,
  }) async {
    final db = await database;
    await db.insert(
      'member',
      {
        'member_id': memberId,
        'user_id': userId,
        'group_id': groupId,
        'display_name': displayName,
        'status': (userId != null && userId.isNotEmpty) ? 'active' : 'pending',
        'sync_status': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Expense ───────────────────────────────────────────────────────────────

  Future<void> insertExpense({
    required String expenseId,
    required String groupId,
    required String date,
    String? category,
    required double totalAmount,
    required String currency,
    required double convertedAmount,
    required String splitMethod,
    String? paidBy,
    String? incomeTaxMemberId,
    String? incomeTaxCategory,
  }) async {
    final db = await database;
    await db.insert(
      'expense',
      {
        'expense_id': expenseId,
        'group_id': groupId,
        'date': date,
        'category': category,
        'total_amount': totalAmount,
        'currency': currency,
        'converted_amount': convertedAmount,
        'split_method': splitMethod,
        'paid_by': paidBy,
        'income_tax_member_id': incomeTaxMemberId,
        'income_tax_category': incomeTaxCategory,
        'sync_status': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  // ── Item ──────────────────────────────────────────────────────────────────

  Future<void> insertItem({
    required String itemId,
    required String expenseId,
    required String itemName,
    required int quantity,
    required double unitPrice,
    required double convertedPrice,
  }) async {
    final db = await database;
    await db.insert(
      'item',
      {
        'item_id': itemId,
        'expense_id': expenseId,
        'item_name': itemName,
        'quantity': quantity,
        'unit_price': unitPrice,
        'converted_price': convertedPrice,
        'sync_status': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  // ── Tax ───────────────────────────────────────────────────────────────────

  Future<void> insertTax({
    required String taxId,
    required String expenseId,
    required String taxName,
    required double taxRate,
    required double taxAmount,
    required double convertedTaxAmt,
  }) async {
    final db = await database;
    await db.insert(
      'tax',
      {
        'tax_id': taxId,
        'expense_id': expenseId,
        'tax_name': taxName,
        'tax_rate': taxRate,
        'tax_amount': taxAmount,
        'converted_tax_amt': convertedTaxAmt,
        'sync_status': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  // ── Split ─────────────────────────────────────────────────────────────────

  Future<void> insertSplit({
    required String splitId,
    required String expenseId,
    required String debtorId,
    required String creditorId,
    required double amountOwed,
    required double convertedAmtOwed,
  }) async {
    final db = await database;
    await db.insert(
      'split',
      {
        'split_id': splitId,
        'expense_id': expenseId,
        'debtor_id': debtorId,
        'creditor_id': creditorId,
        'amount_owed': amountOwed,
        'converted_amt_owed': convertedAmtOwed,
        'sync_status': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  // ── Receipt ───────────────────────────────────────────────────────────────

  Future<void> insertReceipt({
    required String receiptId,
    required String expenseId,
    String? localPath,
    String? onlinePath,
  }) async {
    final db = await database;
    await db.insert(
      'receipt',
      {
        'receipt_id': receiptId,
        'expense_id': expenseId,
        'local_path': localPath,
        'online_path': onlinePath,
        'sync_status': onlinePath != null ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> updateReceiptOnlinePath({
    required String receiptId,
    required String onlinePath,
  }) async {
    final db = await database;
    await db.update(
      'receipt',
      {'online_path': onlinePath, 'sync_status': 1},
      where: 'receipt_id = ?',
      whereArgs: [receiptId],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Generic offline-sync API
  //
  // The typed insertX methods above are the original, hand-written ones. The
  // methods below are the generic surface the repositories and SyncService use
  // for the offline-write feature: write a whole row map (from a model's
  // toMap()), flip sync state after a push, and read what still needs syncing.
  //
  // sync_status: 0 = pending, 1 = synced, 2 = delete_pending. See the schema
  // comment in _onCreate for the full explanation. Every table carries this
  // column uniformly; profile/group/member just never write a 2.
  //
  // A note on the id columns: every table's primary-key column differs
  // (expense_id, payment_id, split_id, …), and item_assignment has a composite
  // key. Callers pass the id column name(s) explicitly so these stay generic.
  // ══════════════════════════════════════════════════════════════════════════

  static const statusPending = 0;
  static const statusSynced = 1;
  static const statusDeletePending = 2;

  /// Column that carries the primary key for each table, used by the generic
  /// mark/prune helpers. item_assignment is composite and handled separately.
  static const Map<String, String> _pkColumn = {
    'expense': 'expense_id',
    'split': 'split_id',
    'item': 'item_id',
    'tax': 'tax_id',
    'receipt': 'receipt_id',
    'payment': 'payment_id',
    '"group"': 'group_id',
    'member': 'member_id',
    'profile': 'user_id',
  };

  /// Column that carries the primary key for [table], or null for the
  /// composite-key item_assignment table. Exposed so SyncService's delete
  /// push can look up the same id column without duplicating this map.
  String? pkColumnFor(String table) => _pkColumn[_q(table)];

  /// SQLite-safe table name (group is a reserved word).
  String _q(String table) => table == 'group' ? '"group"' : table;

  // ── Local write (offline create) ───────────────────────────────────────────

  /// Inserts a locally-created row with sync_status = pending. [values]
  /// should be the model's toMap() (Supabase-shaped column names). Any sync
  /// columns already present are overwritten to the not-yet-synced state.
  ///
  /// Uses INSERT OR IGNORE so re-inserting the same PK (e.g. a double-tap) is
  /// a no-op rather than an error.
  Future<void> insertLocal(String table, Map<String, dynamic> values) async {
    final db = await database;
    await db.insert(
      _q(table),
      {...values, 'sync_status': statusPending, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Upserts a row that is known to be in sync with Supabase (pull path).
  /// sync_status = synced, sync_error cleared. Overwrites any existing local
  /// copy.
  ///
  /// Guard: if this row is currently sync_status = delete_pending locally (a
  /// delete that hasn't been pushed yet), skip the overwrite entirely.
  /// Otherwise a pull that runs before the retry gets a chance would
  /// resurrect the row — INSERT OR REPLACE would reset sync_status to
  /// pending (its column default) since it's absent from [values], undoing
  /// the tombstone. The row still exists on Supabase in that scenario (that's
  /// *why* the delete hasn't pushed yet), so leaving the local tombstone
  /// alone is correct — the next push attempt will still find it via
  /// getPendingDeletes and retry.
  Future<void> upsertSynced(String table, Map<String, dynamic> values) async {
    final db = await database;

    final pk = _pkColumn[_q(table)];
    if (pk != null && values.containsKey(pk)) {
      final existing = await db.query(
        _q(table),
        columns: ['sync_status'],
        where: '$pk = ?',
        whereArgs: [values[pk]],
        limit: 1,
      );
      if (existing.isNotEmpty &&
          (existing.first['sync_status'] as int? ?? statusPending) ==
              statusDeletePending) {
        return;
      }
    }

    await db.insert(
      _q(table),
      {...values, 'sync_status': statusSynced, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Post-push status ───────────────────────────────────────────────────────

  /// Marks a single row synced and clears any prior error.
  Future<void> markSynced(String table, String id) async {
    final db = await database;
    final pk = _pkColumn[_q(table)];
    if (pk == null) return;
    await db.update(
      _q(table),
      {'sync_status': statusSynced, 'sync_error': null},
      where: '$pk = ?',
      whereArgs: [id],
    );
  }

  /// Records a failed push for a row: leaves sync_status as-is (still
  /// pending, or still delete_pending), stores a short message.
  Future<void> setSyncError(String table, String id, String message) async {
    final db = await database;
    final pk = _pkColumn[_q(table)];
    if (pk == null) return;
    await db.update(
      _q(table),
      {'sync_error': message},
      where: '$pk = ?',
      whereArgs: [id],
    );
  }

  /// item_assignment variant (composite key).
  Future<void> markAssignmentSynced(String itemId, String memberId) async {
    final db = await database;
    await db.update(
      'item_assignment',
      {'sync_status': statusSynced, 'sync_error': null},
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
    );
  }

  Future<void> setAssignmentSyncError(
      String itemId, String memberId, String message) async {
    final db = await database;
    await db.update(
      'item_assignment',
      {'sync_error': message},
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
    );
  }

  // ── Delete lifecycle ────────────────────────────────────────────────────────
  //
  // Call sites (expense/payment/etc. delete actions) should call
  // deleteOrMarkPending — never delete()/setSyncStatus() directly — so
  // the pending-vs-synced decision lives in one place instead of every
  // caller having to remember the rule themselves.
  //
  // This is a transitional home for that decision: per the Page → Controller
  // → Repository → LocalDataSource layering, deciding hard-delete-vs-tombstone
  // is Repository's job, not a LocalDataSource primitive's. It lives here for
  // now because most domains (group/member/expense/payment) haven't been
  // split into their own Repository yet and call straight into LocalDatabase.
  // Once a domain gets its own Repository, this decision should move there
  // and call the plain hardDelete/setSyncStatus primitives instead.

  /// Deletes [id] from [table]. If the row is already synced (Supabase has
  /// it), it's kept as a delete_pending tombstone until the delete is
  /// actually pushed. If it's still pending (never pushed — Supabase never
  /// knew this row existed), it's removed from SQLite immediately; there's
  /// nothing to push a delete for.
  Future<void> deleteOrMarkPending(String table, String id) async {
    final db = await database;
    final pk = _pkColumn[_q(table)];
    if (pk == null) return;

    final rows = await db.query(
      _q(table),
      columns: ['sync_status'],
      where: '$pk = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;

    final status = (rows.first['sync_status'] as int?) ?? statusPending;
    if (status == statusPending) {
      await db.delete(_q(table), where: '$pk = ?', whereArgs: [id]);
    } else {
      await db.update(
        _q(table),
        {'sync_status': statusDeletePending},
        where: '$pk = ?',
        whereArgs: [id],
      );
    }
  }

  /// Removes [id] from [table] for real. Called once the delete has actually
  /// been pushed to Supabase — the tombstone has done its job.
  Future<void> hardDelete(String table, String id) async {
    final db = await database;
    final pk = _pkColumn[_q(table)];
    if (pk == null) return;
    await db.delete(_q(table), where: '$pk = ?', whereArgs: [id]);
  }

  /// Rows in [table] still waiting for their delete to be pushed.
  Future<List<Map<String, dynamic>>> getPendingDeletes(String table) async {
    final db = await database;
    return db.query(_q(table),
        where: 'sync_status = ?', whereArgs: [statusDeletePending]);
  }

  /// item_assignment variant of deleteOrMarkPending (composite key).
  Future<void> deleteOrMarkPendingAssignment(
      String itemId, String memberId) async {
    final db = await database;
    final rows = await db.query(
      'item_assignment',
      columns: ['sync_status'],
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
      limit: 1,
    );
    if (rows.isEmpty) return;

    final status = (rows.first['sync_status'] as int?) ?? statusPending;
    if (status == statusPending) {
      await db.delete(
        'item_assignment',
        where: 'item_id = ? AND member_id = ?',
        whereArgs: [itemId, memberId],
      );
    } else {
      await db.update(
        'item_assignment',
        {'sync_status': statusDeletePending},
        where: 'item_id = ? AND member_id = ?',
        whereArgs: [itemId, memberId],
      );
    }
  }

  Future<void> hardDeleteAssignment(String itemId, String memberId) async {
    final db = await database;
    await db.delete(
      'item_assignment',
      where: 'item_id = ? AND member_id = ?',
      whereArgs: [itemId, memberId],
    );
  }

  Future<List<Map<String, dynamic>>> getPendingDeleteAssignments() async {
    final db = await database;
    return db.query('item_assignment',
        where: 'sync_status = ?', whereArgs: [statusDeletePending]);
  }

  // ── Push-side reads ────────────────────────────────────────────────────────

  /// All rows in [table] not yet pushed to Supabase. The SyncService drains
  /// these in FK-dependency order. Excludes delete_pending rows — those are
  /// drained by getPendingDeletes instead.
  Future<List<Map<String, dynamic>>> getUnsynced(String table) async {
    final db = await database;
    return db
        .query(_q(table), where: 'sync_status = ?', whereArgs: [statusPending]);
  }

  /// Unsynced child rows for a specific parent expense, in push order. Used so
  /// a child is only pushed once its parent expense has synced.
  Future<List<Map<String, dynamic>>> getUnsyncedByExpense(
      String table, String expenseId) async {
    final db = await database;
    return db.query(_q(table),
        where: 'sync_status = ? AND expense_id = ?',
        whereArgs: [statusPending, expenseId]);
  }

  // ── Local-first reads ──────────────────────────────────────────────────────

  /// Single-group read — e.g. for the invite dialog's group_code lookup,
  /// where the caller already has a group_id but not the full row.
  Future<Map<String, dynamic>?> getGroup(String groupId) async {
    final db = await database;
    final rows = await db.query(
      '"group"',
      where: 'group_id = ? AND sync_status != 2',
      whereArgs: [groupId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Returns all groups the user is an active member of, sorted newest first.
  /// Includes sync_status = pending rows too — group creation is online-only,
  /// but an existing group's name/currency can still be edited offline
  /// elsewhere and stay pending until the next sync.
  Future<List<Map<String, dynamic>>> getGroupsByUser(String userId) async {
    final db = await database;
    // JOIN member → group to resolve only groups this user belongs to,
    // filtering to active membership. Returns group columns + member_id for
    // the caller's convenience (mirrors what group_list_page needs).
    final rows = await db.rawQuery('''
      SELECT g.group_id, g.group_name, g.group_code,
             g.base_currency, g.created_by, g.created_at,
             g.sync_status, g.sync_error
      FROM   "group" g
      INNER JOIN member m ON m.group_id = g.group_id
      WHERE  m.user_id  = ?
        AND  m.status   = 'active'
      ORDER  BY g.created_at DESC
    ''', [userId]);
    return rows;
  }

  /// Returns all non-departed members for a group (active + pending),
  /// sorted by display_name. Used by payment/expense sheets to populate
  /// pickers offline — an unclaimed (pending) member is still someone you
  /// can split an expense with, so only 'left' members are excluded.
  Future<List<Map<String, dynamic>>> getMembersByGroup(String groupId) async {
    final db = await database;
    return db.query(
      'member',
      where: 'group_id = ? AND status != ?',
      whereArgs: [groupId, 'left'],
      orderBy: 'display_name ASC',
    );
  }

  /// Every member of the group regardless of status, including 'left' —
  /// for display/lookup purposes (resolving a member_id to a display_name
  /// in balances, activity feeds, expense/payment history), as opposed to
  /// getMembersByGroup above, which is for pickers where a departed member
  /// shouldn't be selectable for a *new* expense or payment. A member who
  /// left still keeps their historical involvement and their name should
  /// keep resolving correctly — only new participation is blocked.
  Future<List<Map<String, dynamic>>> getAllMembersByGroup(
      String groupId) async {
    final db = await database;
    return db.query(
      'member',
      where: 'group_id = ?',
      whereArgs: [groupId],
      orderBy: 'display_name ASC',
    );
  }

  /// Returns the locally cached profile row for [userId], or null if not yet
  /// cached (e.g. first launch before login completes).
  Future<Map<String, dynamic>?> getProfile(String userId) async {
    final db = await database;
    final rows = await db.query(
      'profile',
      where: 'user_id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> getExpensesByGroup(String groupId) async {
    final db = await database;
    return db.query('expense',
        where: 'group_id = ? AND sync_status != 2',
        whereArgs: [groupId],
        orderBy: 'date DESC');
  }

  /// Single-expense read, for the expense detail page.
  Future<Map<String, dynamic>?> getExpense(String expenseId) async {
    final db = await database;
    final rows = await db.query(
      'expense',
      where: 'expense_id = ? AND sync_status != 2',
      whereArgs: [expenseId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Every tax-tagged expense whose income_tax_member_id is in [memberIds] —
  /// cross-group by design, since a user's tax relief covers every group
  /// they're in, not just one. [start]/[end] are optional (omit both for
  /// all-time, used by fetchAvailableYears).
  Future<List<Map<String, dynamic>>> getExpensesByTaxMember(
    List<String> memberIds, {
    DateTime? start,
    DateTime? end,
  }) async {
    if (memberIds.isEmpty) return [];
    final db = await database;
    final placeholders = List.filled(memberIds.length, '?').join(',');
    final where = StringBuffer(
        'income_tax_member_id IN ($placeholders) AND income_tax_category IS NOT NULL AND sync_status != 2');
    final args = <Object?>[...memberIds];
    if (start != null) {
      where.write(' AND date >= ?');
      args.add(start.toIso8601String());
    }
    if (end != null) {
      where.write(' AND date < ?');
      args.add(end.toIso8601String());
    }
    return db.query('expense',
        where: where.toString(), whereArgs: args, orderBy: 'date ASC');
  }

  /// Receipts for many expense_ids at once (getReceiptByExpense is
  /// single-expense-scoped; tax needs the whole set for a year in one go).
  Future<List<Map<String, dynamic>>> getReceiptsByExpenseIds(
      List<String> expenseIds) async {
    if (expenseIds.isEmpty) return [];
    final db = await database;
    final placeholders = List.filled(expenseIds.length, '?').join(',');
    return db.query('receipt',
        where: 'expense_id IN ($placeholders) AND sync_status != 2',
        whereArgs: expenseIds);
  }

  /// Active member_ids for [userId] across every group they belong to —
  /// cross-group, unlike getMembersByGroup. Safe to query the local member
  /// table directly for this: only the current user's own row keeps a real
  /// user_id locally (everyone else's is null), so this can never
  /// accidentally match someone else's membership.
  Future<List<String>> getActiveMemberIdsForUser(String userId) async {
    final db = await database;
    final rows = await db.query(
      'member',
      columns: ['member_id'],
      where: 'user_id = ? AND status = ?',
      whereArgs: [userId, 'active'],
    );
    return rows.map((r) => r['member_id'] as String).toList();
  }

  Future<List<Map<String, dynamic>>> getPaymentsByGroup(String groupId) async {
    final db = await database;
    return db.query('payment',
        where: 'group_id = ? AND sync_status != 2',
        whereArgs: [groupId],
        orderBy: 'payment_date DESC');
  }

  /// Single-payment read, for the payment detail page.
  Future<Map<String, dynamic>?> getPayment(String paymentId) async {
    final db = await database;
    final rows = await db.query(
      'payment',
      where: 'payment_id = ? AND sync_status != 2',
      whereArgs: [paymentId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> getSplitsByExpense(
      String expenseId) async {
    final db = await database;
    return db.query('split',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  /// Batched variant of getSplitsByExpense — splits across every expense in
  /// [expenseIds] in one query, for group-level balance calculations that
  /// need all of a group's splits at once rather than per-expense.
  Future<List<Map<String, dynamic>>> getSplitsByExpenseIds(
      List<String> expenseIds) async {
    if (expenseIds.isEmpty) return [];
    final db = await database;
    final placeholders = List.filled(expenseIds.length, '?').join(',');
    return db.query('split',
        where: 'expense_id IN ($placeholders) AND sync_status != 2',
        whereArgs: expenseIds);
  }

  Future<List<Map<String, dynamic>>> getItemsByExpense(String expenseId) async {
    final db = await database;
    return db.query('item',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getTaxesByExpense(String expenseId) async {
    final db = await database;
    return db.query('tax',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getReceiptByExpense(
      String expenseId) async {
    final db = await database;
    return db.query('receipt',
        where: 'expense_id = ? AND sync_status != 2', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getAssignmentsByItems(
      List<String> itemIds) async {
    if (itemIds.isEmpty) return [];
    final db = await database;
    final placeholders = List.filled(itemIds.length, '?').join(',');
    return db.query('item_assignment',
        where: 'item_id IN ($placeholders) AND sync_status != 2',
        whereArgs: itemIds);
  }

  // ── Item assignment write ──────────────────────────────────────────────────

  Future<void> insertAssignmentLocal(Map<String, dynamic> values) async {
    final db = await database;
    await db.insert(
      'item_assignment',
      {...values, 'sync_status': statusPending, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Guards against resurrecting a composite-key row whose delete is still
  /// pending push — same reasoning as upsertSynced above.
  Future<void> upsertAssignmentSynced(Map<String, dynamic> values) async {
    final db = await database;

    final itemId = values['item_id'];
    final memberId = values['member_id'];
    if (itemId != null && memberId != null) {
      final existing = await db.query(
        'item_assignment',
        columns: ['sync_status'],
        where: 'item_id = ? AND member_id = ?',
        whereArgs: [itemId, memberId],
        limit: 1,
      );
      if (existing.isNotEmpty &&
          (existing.first['sync_status'] as int? ?? statusPending) ==
              statusDeletePending) {
        return;
      }
    }

    await db.insert(
      'item_assignment',
      {...values, 'sync_status': statusSynced, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Pull-side reconciliation ───────────────────────────────────────────────

  /// Deletes local rows for [table] scoped to [groupId] that are already
  /// synced but whose id is NOT in [remoteIds] — i.e. rows another member
  /// deleted remotely while we were away.
  ///
  /// CRITICAL: only ever touches sync_status = synced rows, so a
  /// locally-created row that hasn't been pushed yet (still pending) is
  /// never deleted by reconciliation. A delete_pending row is also never
  /// touched — checking equality to statusSynced excludes it too, since it's
  /// a distinct value from both pending and synced.
  Future<void> pruneStaleRows(String table, String groupColumn, String groupId,
      List<String> remoteIds) async {
    final db = await database;
    final pk = _pkColumn[_q(table)];
    if (pk == null) return;

    if (remoteIds.isEmpty) {
      await db.delete(
        _q(table),
        where: 'sync_status = ? AND $groupColumn = ?',
        whereArgs: [statusSynced, groupId],
      );
      return;
    }

    final placeholders = List.filled(remoteIds.length, '?').join(',');
    await db.delete(
      _q(table),
      where:
          'sync_status = ? AND $groupColumn = ? AND $pk NOT IN ($placeholders)',
      whereArgs: [statusSynced, groupId, ...remoteIds],
    );
  }

  /// Deletes local rows for [table] that are already synced, were part of
  /// this pull's [attemptedIds], but did not come back in [remoteIds] — for
  /// tables with no parent groupColumn to scope by (currently just "group"
  /// itself, via GroupRepository.pullGroups).
  ///
  /// CRITICAL: scoped to [attemptedIds] — never touches rows outside the set
  /// this pull actually queried. A thin/partial/empty remote response (e.g.
  /// an RLS policy gap, transient error) can therefore only affect the ids
  /// intended to sync, not the entire table.
  Future<void> pruneByIds(String table, String pkCol, List<String> attemptedIds,
      List<String> remoteIds) async {
    if (attemptedIds.isEmpty) return;
    final db = await database;
    final phAttempted = List.filled(attemptedIds.length, '?').join(',');

    if (remoteIds.isEmpty) {
      await db.delete(
        table,
        where: 'sync_status = ? AND $pkCol IN ($phAttempted)',
        whereArgs: [statusSynced, ...attemptedIds],
      );
      return;
    }

    final phRemote = List.filled(remoteIds.length, '?').join(',');
    await db.delete(
      table,
      where:
          'sync_status = ? AND $pkCol IN ($phAttempted) AND $pkCol NOT IN ($phRemote)',
      whereArgs: [statusSynced, ...attemptedIds, ...remoteIds],
    );
  }

  // ── Currency rate cache ────────────────────────────────────────────────────

  Future<void> cacheRate({
    required String currencyCode,
    required String baseCurrency,
    required String date,
    required double rate,
  }) async {
    final db = await database;
    await db.insert(
      'currency_rate_cache',
      {
        'currency_code': currencyCode,
        'base_currency': baseCurrency,
        'date': date,
        'rate': rate,
        'fetched_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Returns the cached rate for the given pair/date, or null if none.
  Future<double?> getCachedRate({
    required String currencyCode,
    required String baseCurrency,
    required String date,
  }) async {
    final db = await database;
    final rows = await db.query(
      'currency_rate_cache',
      columns: ['rate'],
      where: 'currency_code = ? AND base_currency = ? AND date = ?',
      whereArgs: [currencyCode, baseCurrency, date],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (rows.first['rate'] as num).toDouble();
  }

  /// Wipes all user data from local SQLite. Call on sign out so a subsequent
  /// user on the same device never sees another user's records.
  /// Deletes in reverse FK order so no constraint violations occur.
  /// The currency_rate_cache is intentionally kept — it contains no personal
  /// data and is useful to the next user immediately on login.
  Future<void> clearAllLocalData() async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in [
        'item_assignment',
        'receipt',
        'tax',
        'split',
        'item',
        'payment',
        'expense',
        'member',
        '"group"',
        'profile',
      ]) {
        await txn.delete(table);
      }
    });
    debugPrint('[LocalDatabase] all local user data cleared');
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
    _db = null;
  }
}
