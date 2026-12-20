import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'kirana_khata.db');

    return openDatabase(
      path,
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        base_unit TEXT NOT NULL DEFAULT 'kg',
        pack_label TEXT NOT NULL DEFAULT 'Bori',
        pack_size REAL NOT NULL DEFAULT 0,
        rate_per_base REAL NOT NULL DEFAULT 0,
        pack_rate REAL,
        stock_base REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        area TEXT NOT NULL DEFAULT '',
        balance REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE delivery_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        billed INTEGER NOT NULL DEFAULT 0,
        total_amount REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE delivery_order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        do_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        sold_unit TEXT NOT NULL,
        entered_qty REAL NOT NULL,
        pack_size_snapshot REAL NOT NULL DEFAULT 0,
        qty_base REAL NOT NULL,
        rate_snapshot REAL NOT NULL,
        line_total REAL NOT NULL,
        FOREIGN KEY (do_id) REFERENCES delivery_orders(id) ON DELETE CASCADE,
        FOREIGN KEY (item_id) REFERENCES items(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_no TEXT NOT NULL,
        customer_id INTEGER NOT NULL,
        source TEXT NOT NULL DEFAULT 'DIRECT',
        total_amount REAL NOT NULL DEFAULT 0,
        paid_amount REAL NOT NULL DEFAULT 0,
        pending_amount REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE ledger_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        entry_type TEXT NOT NULL,
        ref_id INTEGER,
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _safeAddColumn(db, 'items', "base_unit TEXT NOT NULL DEFAULT 'kg'");
      await _safeAddColumn(db, 'items', "pack_label TEXT NOT NULL DEFAULT 'Bori'");
      await _safeAddColumn(db, 'items', 'pack_size REAL NOT NULL DEFAULT 0');
      await _safeAddColumn(db, 'items', 'rate_per_base REAL NOT NULL DEFAULT 0');
      await _safeAddColumn(db, 'items', 'pack_rate REAL');
      await _safeAddColumn(db, 'items', 'stock_base REAL NOT NULL DEFAULT 0');
      await _safeAddColumn(db, 'customers', "phone TEXT NOT NULL DEFAULT ''");
      await _safeAddColumn(db, 'customers', "area TEXT NOT NULL DEFAULT ''");
    }
  }

  Future<void> _safeAddColumn(Database db, String table, String columnDef) async {
    try {
      await db.execute('ALTER TABLE $table ADD COLUMN $columnDef');
    } catch (_) {
      // Column already exists
    }
  }
}
