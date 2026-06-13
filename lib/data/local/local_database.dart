import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/constants/app_constants.dart';

// Currency list must match db_init_code.sql exactly.
// NOTE: 'MYR' is intentionally included here for local use but is NOT in the
// Supabase CHECK constraint — do not pass 'MYR' in Supabase inserts.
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

    // ── profile ────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS profile (
        user_id    TEXT PRIMARY KEY,
        username   TEXT NOT NULL,
        email      TEXT,
        created_at TEXT NOT NULL,
        synced_db  INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── group ──────────────────────────────────────────────────────────────
    // base_currency CHECK mirrors Supabase but also includes MYR for local use.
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
        synced_db     INTEGER NOT NULL DEFAULT 0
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
        synced_db    INTEGER NOT NULL DEFAULT 0,
        UNIQUE (user_id, group_id)
      )
    ''');

    // ── expense ────────────────────────────────────────────────────────────
    // currency CHECK and split_method CHECK mirror Supabase exactly
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expense (
        expense_id          TEXT PRIMARY KEY,
        group_id            TEXT NOT NULL REFERENCES "group"(group_id) ON DELETE CASCADE,
        date                TEXT NOT NULL,
        category            TEXT,
        total_amount        REAL NOT NULL,
        currency            TEXT NOT NULL
                            CHECK ($_kCurrencyCheck),
        converted_amount    REAL,
        split_method        TEXT NOT NULL DEFAULT 'equal'
                            CHECK (split_method IN ('equal', 'amount', 'item')),
        paid_by             TEXT REFERENCES member(member_id) ON DELETE RESTRICT,
        income_tax_user_id  TEXT REFERENCES profile(user_id) ON DELETE SET NULL,
        income_tax_category TEXT DEFAULT NULL,
        created_at          TEXT NOT NULL DEFAULT (datetime('now')),
        synced_db           INTEGER NOT NULL DEFAULT 0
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
        synced_db  INTEGER NOT NULL DEFAULT 0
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
        synced_db   INTEGER NOT NULL DEFAULT 0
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
        synced_db  INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── receipt ────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS receipt (
        receipt_id  TEXT PRIMARY KEY,
        expense_id  TEXT NOT NULL REFERENCES expense(expense_id) ON DELETE CASCADE,
        local_path  TEXT,
        online_path TEXT,
        synced_db   INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── payment ────────────────────────────────────────────────────────────
    // from_user_id / to_user_id reference member (not profile) — matches Supabase
    // CHECK (from_user_id <> to_user_id) mirrors Supabase table-level check
    await db.execute('''
      CREATE TABLE IF NOT EXISTS payment (
        payment_id   TEXT PRIMARY KEY,
        from_user_id TEXT NOT NULL REFERENCES member(member_id) ON DELETE RESTRICT,
        to_user_id   TEXT NOT NULL REFERENCES member(member_id) ON DELETE RESTRICT,
        group_id     TEXT NOT NULL REFERENCES "group"(group_id) ON DELETE CASCADE,
        description  TEXT,
        ori_amount       REAL NOT NULL,
        converted_amount       REAL NOT NULL,
        currency     TEXT NOT NULL
                     CHECK ($_kCurrencyCheck),
        exchange_rate REAL NOT NULL DEFAULT 1.0,
        payment_date TEXT NOT NULL DEFAULT (datetime('now')),
        synced_db    INTEGER NOT NULL DEFAULT 0,
        CHECK (from_user_id != to_user_id)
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
      'payment',
      'receipt',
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
        'synced_db': 1,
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
        'synced_db': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getProfile(String userId) async {
    final db = await database;
    final rows = await db.query('profile',
        where: 'user_id = ?', whereArgs: [userId], limit: 1);
    return rows.isEmpty ? null : rows.first;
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
        'synced_db': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> markGroupSynced(String groupId) async {
    final db = await database;
    await db.update('"group"', {'synced_db': 1},
        where: 'group_id = ?', whereArgs: [groupId]);
  }

  Future<List<Map<String, dynamic>>> getGroupsByUser(String userId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT g.* FROM "group" g
      INNER JOIN member m ON m.group_id = g.group_id
      WHERE m.user_id = ?
      ORDER BY g.created_at DESC
    ''', [userId]);
    return rows;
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
        'synced_db': 1,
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
        'status': 'active',
        'synced_db': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> markMemberSynced(String memberId) async {
    final db = await database;
    await db.update('member', {'synced_db': 1},
        where: 'member_id = ?', whereArgs: [memberId]);
  }

  Future<void> setMemberUserId({
    required String memberId,
    required String userId,
  }) async {
    final db = await database;
    await db.update('member', {'user_id': userId, 'synced_db': 0},
        where: 'member_id = ?', whereArgs: [memberId]);
  }

  Future<List<Map<String, dynamic>>> getMembersByGroup(String groupId) async {
    final db = await database;
    return db.query('member',
        where: 'group_id = ? AND status = ?',
        whereArgs: [groupId, 'active'],
        orderBy: 'display_name ASC');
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
        'status': 'active',
        'synced_db': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
    _db = null;
  }
}
