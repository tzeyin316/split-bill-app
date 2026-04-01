// lib/services/database_service.dart

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/expense.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  Database? _db;

  Future<Database> get database async {
    _db ??= await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'expenses.db');

    return openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE expenses (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            description TEXT NOT NULL,
            date TEXT NOT NULL,
            currency TEXT DEFAULT 'MYR',
            category TEXT,
            items TEXT DEFAULT '',
            taxes TEXT DEFAULT '',
            discount REAL DEFAULT 0,
            rounding REAL DEFAULT 0,
            total_amount REAL NOT NULL,
            income_tax_category TEXT,
            paid_by TEXT DEFAULT 'Alex (me)',
            split_with TEXT DEFAULT ''
          )
        ''');

        // Seed sample data
        await db.insert('expenses', {
          'description': 'Hotel',
          'date': '17/10/2025',
          'currency': 'EUR',
          'category': 'Accommodation',
          'items': '',
          'taxes': '',
          'discount': 0.0,
          'rounding': 0.0,
          'total_amount': 85.00,
          'paid_by': 'Alex (me)',
          'split_with': 'Brian,Julia,Thomas',
        });
        await db.insert('expenses', {
          'description': 'Picnic',
          'date': '17/10/2025',
          'currency': 'EUR',
          'category': 'Food',
          'items': '',
          'taxes': '',
          'discount': 0.0,
          'rounding': 0.0,
          'total_amount': 13.00,
          'paid_by': 'Brian',
          'split_with': 'Alex (me),Julia,Thomas',
        });
        await db.insert('expenses', {
          'description': 'Car',
          'date': '17/10/2025',
          'currency': 'EUR',
          'category': 'Transport',
          'items': '',
          'taxes': '',
          'discount': 0.0,
          'rounding': 0.0,
          'total_amount': 64.00,
          'paid_by': 'Julia',
          'split_with': 'Alex (me),Brian,Thomas',
        });
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // Add new columns to existing database
          await db.execute(
            'ALTER TABLE expenses ADD COLUMN items TEXT DEFAULT ""',
          );
          await db.execute(
            'ALTER TABLE expenses ADD COLUMN taxes TEXT DEFAULT ""',
          );
          await db.execute(
            'ALTER TABLE expenses ADD COLUMN discount REAL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE expenses ADD COLUMN rounding REAL DEFAULT 0',
          );
        }
      },
    );
  }

  Future<List<Expense>> getAllExpenses() async {
    final db = await database;
    final maps = await db.query('expenses', orderBy: 'id DESC');
    return maps.map((m) => Expense.fromMap(m)).toList();
  }

  Future<int> insertExpense(Expense expense) async {
    final db = await database;
    return db.insert('expenses', expense.toMap()..remove('id'));
  }

  Future<void> deleteExpense(int id) async {
    final db = await database;
    await db.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }
}
