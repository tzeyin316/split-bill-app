import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/constants/app_constants.dart';

// Currency list matches the Supabase CHECK constraint exactly, including MYR.
const _kCurrencyCheck =
    "currency IN ('MYR','USD','EUR','GBP','SGD','CHF','CAD','AUD','BND','CNY',"
    "'JPY','KRW','THB','IDR','VND','HKD','TWD','INR','PHP',"
    "'PKR','SAR','NPR','AED','MMK','KHR','EGP','NZD','SDR')";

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
    // Every table that can be created offline carries two local-only columns
    // that never exist in Supabase:
    //   synced      0 = not yet pushed to Supabase, 1 = pushed successfully
    //   sync_error  NULL normally; set to a short message if a push failed,
    //               cleared again on the next successful push. Lets the UI
    //               distinguish "still pending" from "actually stuck".
    // profile/group/member also carry `synced`; only the write tables that
    // can fail a push carry `sync_error`.

    // ── profile ────────────────────────────────────────────────────────────
    // sync_error is local-only (like every other write table) so a failed
    // username push can be recorded without breaking the pull's upsertSynced
    // call, which always writes synced + sync_error together.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS profile (
        user_id    TEXT PRIMARY KEY,
        username   TEXT NOT NULL,
        email      TEXT,
        created_at TEXT NOT NULL,
        synced     INTEGER NOT NULL DEFAULT 0,
        sync_error TEXT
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
                      CHECK (base_currency IN (
                        'MYR','USD','EUR','GBP','SGD','CHF','CAD','AUD','BND','CNY',
                        'JPY','KRW','THB','IDR','VND','HKD','TWD','INR','PHP',
                        'PKR','SAR','NPR','AED','MMK','KHR','EGP','NZD','SDR'
                      )),
        created_by    TEXT REFERENCES profile(user_id) ON DELETE SET NULL,
        created_at    TEXT NOT NULL DEFAULT (datetime('now')),
        synced        INTEGER NOT NULL DEFAULT 0,
        sync_error    TEXT
      )
    ''');

    // ── member ─────────────────────────────────────────────────────────────
    // status: matches Supabase CHECK ('active', 'left', 'pending')
    // UNIQUE (user_id, group_id): matches Supabase unique constraint
    await db.execute('''
      CREATE TABLE IF NOT EXISTS member (
        member_id    TEXT PRIMARY KEY,
        user_id      TEXT REFERENCES profile(user_id) ON DELETE CASCADE,
        group_id     TEXT NOT NULL REFERENCES "group"(group_id) ON DELETE CASCADE,
        display_name TEXT,
        status       TEXT NOT NULL DEFAULT 'active'
                     CHECK (status IN ('active', 'left', 'pending')),
        synced       INTEGER NOT NULL DEFAULT 0,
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
                            CHECK ($_kCurrencyCheck),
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
        synced              INTEGER NOT NULL DEFAULT 0,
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
        converted_tax_amt    REAL NOT NULL,
        synced     INTEGER NOT NULL DEFAULT 0,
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
        converted_amt_owed    REAL NOT NULL,
        synced      INTEGER NOT NULL DEFAULT 0,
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
        synced     INTEGER NOT NULL DEFAULT 0,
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
        synced            INTEGER NOT NULL DEFAULT 0,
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
        synced      INTEGER NOT NULL DEFAULT 0,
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
                     CHECK ($_kCurrencyCheck),
        exchange_rate REAL NOT NULL DEFAULT 1.0,
        payment_date TEXT NOT NULL DEFAULT (datetime('now')),
        synced       INTEGER NOT NULL DEFAULT 0,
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
        'synced': 1,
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
        'synced': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Called after the username was updated in Supabase successfully.
  /// Marks the row synced = 1 and clears any prior sync_error.
  Future<void> updateProfileUsernameSynced({
    required String userId,
    required String username,
  }) async {
    final db = await database;
    await db.update(
      'profile',
      {'username': username, 'synced': 1, 'sync_error': null},
      where: 'user_id = ?',
      whereArgs: [userId],
    );
  }

  /// Called when the Supabase update failed (offline or server error).
  /// Saves the new username locally only — synced stays 0 so SyncService's
  /// next push retries it — and records [errorMessage] for debugging.
  Future<void> updateProfileUsernameLocalOnly({
    required String userId,
    required String username,
    required String errorMessage,
  }) async {
    final db = await database;
    await db.update(
      'profile',
      {'username': username, 'synced': 0, 'sync_error': errorMessage},
      where: 'user_id = ?',
      whereArgs: [userId],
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
        'synced': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> markGroupSynced(String groupId) async {
    final db = await database;
    await db.update('"group"', {'synced': 1},
        where: 'group_id = ?', whereArgs: [groupId]);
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
        'synced': 1,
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
        'synced': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> markMemberSynced(String memberId) async {
    final db = await database;
    await db.update('member', {'synced': 1},
        where: 'member_id = ?', whereArgs: [memberId]);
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
        'member', {'user_id': userId, 'status': 'active', 'synced': 0},
        where: 'member_id = ?', whereArgs: [memberId]);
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
        'synced': 1,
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
        'synced': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> markExpenseSynced(String expenseId) async {
    final db = await database;
    await db.update('expense', {'synced': 1},
        where: 'expense_id = ?', whereArgs: [expenseId]);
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
        'synced': 0,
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
        'synced': 0,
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
        'synced': 0,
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
        'synced': onlinePath != null ? 1 : 0,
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
      {'online_path': onlinePath, 'synced': 1},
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
  // A note on the two id columns: every table's primary-key column differs
  // (expense_id, payment_id, split_id, …), and item_assignment has a composite
  // key. Callers pass the id column name(s) explicitly so these stay generic.
  // ══════════════════════════════════════════════════════════════════════════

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

  /// SQLite-safe table name (group is a reserved word).
  String _q(String table) => table == 'group' ? '"group"' : table;

  // ── Local write (offline create) ───────────────────────────────────────────

  /// Inserts a locally-created row with synced = 0. [values] should be the
  /// model's toMap() (Supabase-shaped column names). Any sync columns already
  /// present are overwritten to the not-yet-synced state.
  ///
  /// Uses INSERT OR IGNORE so re-inserting the same PK (e.g. a double-tap) is a
  /// no-op rather than an error.
  Future<void> insertLocal(String table, Map<String, dynamic> values) async {
    final db = await database;
    await db.insert(
      _q(table),
      {...values, 'synced': 0, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Upserts a row that is known to be in sync with Supabase (pull path).
  /// synced = 1, sync_error cleared. Overwrites any existing local copy.
  Future<void> upsertSynced(String table, Map<String, dynamic> values) async {
    final db = await database;
    await db.insert(
      _q(table),
      {...values, 'synced': 1, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Post-push status ───────────────────────────────────────────────────────

  /// Marks a single row synced = 1 and clears any prior error.
  Future<void> markSynced(String table, String id) async {
    final db = await database;
    final pk = _pkColumn[_q(table)];
    if (pk == null) return;
    await db.update(
      _q(table),
      {'synced': 1, 'sync_error': null},
      where: '$pk = ?',
      whereArgs: [id],
    );
  }

  /// Records a failed push for a row: leaves synced = 0, stores a short message.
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
      {'synced': 1, 'sync_error': null},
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

  // ── Push-side reads ────────────────────────────────────────────────────────

  /// All rows in [table] not yet pushed to Supabase. The SyncService drains
  /// these in FK-dependency order.
  Future<List<Map<String, dynamic>>> getUnsynced(String table) async {
    final db = await database;
    return db.query(_q(table), where: 'synced = 0');
  }

  /// Unsynced child rows for a specific parent expense, in push order. Used so
  /// a child is only pushed once its parent expense has synced.
  Future<List<Map<String, dynamic>>> getUnsyncedByExpense(
      String table, String expenseId) async {
    final db = await database;
    return db.query(_q(table),
        where: 'synced = 0 AND expense_id = ?', whereArgs: [expenseId]);
  }

  // ── Local-first reads ──────────────────────────────────────────────────────

  /// Returns all groups the user is an active member of, sorted newest first.
  /// Includes synced = 0 rows too — group creation is online-only, but an
  /// existing group's name/currency can still be edited offline elsewhere
  /// and stay pending until the next sync.
  Future<List<Map<String, dynamic>>> getGroupsByUser(String userId) async {
    final db = await database;
    // JOIN member → group to resolve only groups this user belongs to,
    // filtering to active membership. Returns group columns + member_id for
    // the caller's convenience (mirrors what group_list_page needs).
    final rows = await db.rawQuery('''
      SELECT g.group_id, g.group_name, g.group_code,
             g.base_currency, g.created_by, g.created_at,
             g.synced, g.sync_error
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
        where: 'group_id = ?', whereArgs: [groupId], orderBy: 'date DESC');
  }

  Future<List<Map<String, dynamic>>> getPaymentsByGroup(String groupId) async {
    final db = await database;
    return db.query('payment',
        where: 'group_id = ?',
        whereArgs: [groupId],
        orderBy: 'payment_date DESC');
  }

  Future<List<Map<String, dynamic>>> getSplitsByExpense(
      String expenseId) async {
    final db = await database;
    return db.query('split', where: 'expense_id = ?', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getItemsByExpense(String expenseId) async {
    final db = await database;
    return db.query('item', where: 'expense_id = ?', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getTaxesByExpense(String expenseId) async {
    final db = await database;
    return db.query('tax', where: 'expense_id = ?', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getReceiptByExpense(
      String expenseId) async {
    final db = await database;
    return db.query('receipt', where: 'expense_id = ?', whereArgs: [expenseId]);
  }

  Future<List<Map<String, dynamic>>> getAssignmentsByItems(
      List<String> itemIds) async {
    if (itemIds.isEmpty) return [];
    final db = await database;
    final placeholders = List.filled(itemIds.length, '?').join(',');
    return db.query('item_assignment',
        where: 'item_id IN ($placeholders)', whereArgs: itemIds);
  }

  // ── Item assignment write ──────────────────────────────────────────────────

  Future<void> insertAssignmentLocal(Map<String, dynamic> values) async {
    final db = await database;
    await db.insert(
      'item_assignment',
      {...values, 'synced': 0, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> upsertAssignmentSynced(Map<String, dynamic> values) async {
    final db = await database;
    await db.insert(
      'item_assignment',
      {...values, 'synced': 1, 'sync_error': null},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Pull-side reconciliation ───────────────────────────────────────────────

  /// Deletes local rows for [table] scoped to [groupId] that are already
  /// synced (synced = 1) but whose id is NOT in [remoteIds] — i.e. rows another
  /// member deleted remotely while we were away.
  ///
  /// CRITICAL: only ever touches synced = 1 rows, so a locally-created row that
  /// hasn't been pushed yet (synced = 0) is never deleted by reconciliation.
  Future<void> pruneStaleRows(String table, String groupColumn, String groupId,
      List<String> remoteIds) async {
    final db = await database;
    final pk = _pkColumn[_q(table)];
    if (pk == null) return;

    if (remoteIds.isEmpty) {
      await db.delete(
        _q(table),
        where: 'synced = 1 AND $groupColumn = ?',
        whereArgs: [groupId],
      );
      return;
    }

    final placeholders = List.filled(remoteIds.length, '?').join(',');
    await db.delete(
      _q(table),
      where: 'synced = 1 AND $groupColumn = ? AND $pk NOT IN ($placeholders)',
      whereArgs: [groupId, ...remoteIds],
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
