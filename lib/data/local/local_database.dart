import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/constants/app_constants.dart';

/// Local SQLite database — mirrors the Supabase schema so the app works
/// fully offline. Tables are kept in sync with the remote via the `synced_db`
/// flag on each row.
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
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // ── profile ──────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS profile (
        user_id    TEXT PRIMARY KEY,
        username   TEXT NOT NULL,
        email      TEXT,
        created_at TEXT NOT NULL,
        synced_db  INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── group ────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS "group" (
        group_id      TEXT PRIMARY KEY,
        group_name    TEXT NOT NULL,
        base_currency TEXT NOT NULL,
        created_by    TEXT,
        created_at    TEXT NOT NULL DEFAULT (datetime('now')),
        synced_db     INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── member ───────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS member (
        member_id    TEXT PRIMARY KEY,
        user_id      TEXT,
        group_id     TEXT NOT NULL,
        display_name TEXT,
        status       TEXT NOT NULL DEFAULT 'active',
        synced_db    INTEGER NOT NULL DEFAULT 0,
        UNIQUE (user_id, group_id)
      )
    ''');

    // ── expense ──────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expense (
        expense_id           TEXT PRIMARY KEY,
        group_id             TEXT NOT NULL,
        date                 TEXT NOT NULL,
        category             TEXT,
        total_amount         REAL NOT NULL,
        currency             TEXT NOT NULL,
        converted_amount     REAL,
        split_method         TEXT NOT NULL DEFAULT 'equal',
        paid_by              TEXT,
        income_tax_user_id   TEXT,
        income_tax_category  TEXT,
        created_at           TEXT NOT NULL DEFAULT (datetime('now')),
        synced_db            INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── tax ──────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tax (
        tax_id     TEXT PRIMARY KEY,
        expense_id TEXT NOT NULL,
        tax_name   TEXT NOT NULL,
        tax_rate   REAL NOT NULL,
        tax_amount REAL NOT NULL,
        synced_db  INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── split ────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS split (
        split_id     TEXT PRIMARY KEY,
        expense_id   TEXT NOT NULL,
        debtor_id    TEXT NOT NULL,
        creditor_id  TEXT NOT NULL,
        amount_owed  REAL NOT NULL,
        synced_db    INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── item ─────────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS item (
        item_id    TEXT PRIMARY KEY,
        expense_id TEXT NOT NULL,
        item_name  TEXT NOT NULL,
        quantity   INTEGER NOT NULL DEFAULT 1,
        unit_price REAL NOT NULL,
        synced_db  INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── receipt ──────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS receipt (
        receipt_id   TEXT PRIMARY KEY,
        expense_id   TEXT NOT NULL,
        local_path   TEXT,
        online_path  TEXT,
        synced_db    INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // ── payment ──────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS payment (
        payment_id   TEXT PRIMARY KEY,
        from_user_id TEXT NOT NULL,
        to_user_id   TEXT NOT NULL,
        group_id     TEXT NOT NULL,
        description  TEXT,
        amount       REAL NOT NULL,
        currency     TEXT NOT NULL,
        payment_date TEXT NOT NULL DEFAULT (datetime('now')),
        synced_db    INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Future migrations go here.
  }

  // ── Profile helpers ───────────────────────────────────────────────────────

  /// Inserts a new profile row (on register).
  /// Uses [createdAt] exactly as returned by Supabase auth so both stores
  /// hold the same timestamp. Ignores conflicts — row already exists means
  /// it was written by a trigger; that is fine.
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
        'synced_db': 1, // came straight from Supabase
      },
      conflictAlgorithm: ConflictAlgorithm.ignore, // don't overwrite if exists
    );
  }

  /// Updates username / email on an existing profile row (on login sync).
  /// Never touches created_at — preserves the original registration timestamp.
  Future<void> updateProfile({
    required String userId,
    required String username,
    required String email,
    required String createdAt,
  }) async {
    final db = await database;
    // Use INSERT OR REPLACE so it also works if the row was somehow missing.
    await db.insert('profile', {
      'user_id': userId,
      'username': username,
      'email': email,
      'created_at': createdAt,
      'synced_db': 1,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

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

  Future<void> close() async {
    final db = await database;
    await db.close();
    _db = null;
  }
}
