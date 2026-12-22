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
      version: 6,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE shop_profile (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        shop_name TEXT NOT NULL DEFAULT '',
        owner_name TEXT NOT NULL DEFAULT '',
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        gst_no TEXT NOT NULL DEFAULT '',
        signature_json TEXT NOT NULL DEFAULT '[]',
        signature_image_base64 TEXT NOT NULL DEFAULT '',
        active_session TEXT NOT NULL DEFAULT '2026-27',
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE app_license (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        device_code TEXT NOT NULL DEFAULT '',
        activation_key TEXT NOT NULL DEFAULT '',
        activated INTEGER NOT NULL DEFAULT 0,
        activated_at TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE session_archives (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_label TEXT NOT NULL,
        archived_at TEXT NOT NULL,
        invoice_count INTEGER NOT NULL DEFAULT 0,
        payment_count INTEGER NOT NULL DEFAULT 0,
        do_count INTEGER NOT NULL DEFAULT 0,
        carry_forward_total REAL NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE serial_counters (
        doc_type TEXT PRIMARY KEY,
        prefix TEXT NOT NULL,
        next_number INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.insert('serial_counters', {'doc_type': 'DO', 'prefix': 'DO-', 'next_number': 1});
    await db.insert('serial_counters', {'doc_type': 'INV', 'prefix': 'INV-', 'next_number': 1});
    await db.insert('serial_counters', {'doc_type': 'RCP', 'prefix': 'RCP-', 'next_number': 1});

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
        do_no TEXT NOT NULL,
        customer_id INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        billed INTEGER NOT NULL DEFAULT 0,
        total_amount REAL NOT NULL DEFAULT 0,
        session_label TEXT NOT NULL DEFAULT '2026-27',
        created_at TEXT NOT NULL,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE delivery_order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        do_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        item_name TEXT NOT NULL,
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
        session_label TEXT NOT NULL DEFAULT '2026-27',
        created_at TEXT NOT NULL,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE invoice_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        item_id INTEGER,
        item_name TEXT NOT NULL,
        sold_unit TEXT NOT NULL,
        entered_qty REAL NOT NULL,
        pack_size_snapshot REAL NOT NULL DEFAULT 0,
        qty_base REAL NOT NULL,
        rate_snapshot REAL NOT NULL,
        line_total REAL NOT NULL,
        FOREIGN KEY (invoice_id) REFERENCES invoices(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        receipt_no TEXT NOT NULL,
        customer_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        mode TEXT NOT NULL DEFAULT 'Cash',
        note TEXT NOT NULL DEFAULT '',
        old_balance REAL NOT NULL DEFAULT 0,
        new_balance REAL NOT NULL DEFAULT 0,
        session_label TEXT NOT NULL DEFAULT '2026-27',
        created_at TEXT NOT NULL,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE payment_allocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payment_id INTEGER NOT NULL,
        invoice_id INTEGER NOT NULL,
        allocated_amount REAL NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (payment_id) REFERENCES payments(id) ON DELETE CASCADE,
        FOREIGN KEY (invoice_id) REFERENCES invoices(id) ON DELETE CASCADE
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
        session_label TEXT NOT NULL DEFAULT '2026-27',
        created_at TEXT NOT NULL,
        FOREIGN KEY (customer_id) REFERENCES customers(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE stock_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL,
        movement_type TEXT NOT NULL,
        delta_base REAL NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _addColumnIfMissing(Database db, String table, String colDef) async {
    final colName = colDef.split(' ').first;
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final exists = info.any((r) => (r['name'] ?? '').toString() == colName);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $colDef');
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 5) {
      await _addColumnIfMissing(db, 'shop_profile', "signature_image_base64 TEXT NOT NULL DEFAULT ''");
    }
    if (oldVersion < 6) {
      await _addColumnIfMissing(db, 'shop_profile', "active_session TEXT NOT NULL DEFAULT '2026-27'");
      await _addColumnIfMissing(db, 'delivery_orders', "session_label TEXT NOT NULL DEFAULT '2026-27'");
      await _addColumnIfMissing(db, 'invoices', "session_label TEXT NOT NULL DEFAULT '2026-27'");
      await _addColumnIfMissing(db, 'payments', "session_label TEXT NOT NULL DEFAULT '2026-27'");
      await _addColumnIfMissing(db, 'ledger_entries', "session_label TEXT NOT NULL DEFAULT '2026-27'");
      await db.execute('''
        CREATE TABLE IF NOT EXISTS app_license (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          device_code TEXT NOT NULL DEFAULT '',
          activation_key TEXT NOT NULL DEFAULT '',
          activated INTEGER NOT NULL DEFAULT 0,
          activated_at TEXT NOT NULL DEFAULT ''
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS session_archives (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          session_label TEXT NOT NULL,
          archived_at TEXT NOT NULL,
          invoice_count INTEGER NOT NULL DEFAULT 0,
          payment_count INTEGER NOT NULL DEFAULT 0,
          do_count INTEGER NOT NULL DEFAULT 0,
          carry_forward_total REAL NOT NULL DEFAULT 0,
          note TEXT NOT NULL DEFAULT ''
        )
      ''');
    }
  }

  Future<String> nextSerial(String docType, {Transaction? txn}) async {
    Future<String> run(DatabaseExecutor exec) async {
      final rows = await exec.query('serial_counters', where: 'doc_type = ?', whereArgs: [docType]);
      String prefix = '$docType-';
      int num = 1;
      if (rows.isEmpty) {
        await exec.insert('serial_counters', {'doc_type': docType, 'prefix': prefix, 'next_number': 2});
      } else {
        prefix = (rows.first['prefix'] ?? '$docType-').toString();
        num = (rows.first['next_number'] as int?) ?? 1;
        await exec.update('serial_counters', {'next_number': num + 1}, where: 'doc_type = ?', whereArgs: [docType]);
      }
      return '$prefix$num';
    }

    if (txn != null) return run(txn);
    final database = await db;
    return database.transaction((t) => run(t));
  }
}
