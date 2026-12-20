import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

double round2(double v) => double.parse(v.toStringAsFixed(2));

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    _db = await openDatabase(
      join(dbPath, 'kirana_khata.db'),
      version: 1,
      onCreate: _onCreate,
    );
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await db.insert('settings', {'key': 'shop_name', 'value': 'Kirana Store'});
    await db.insert('settings', {'key': 'inv_seq', 'value': '1'});
    await db.insert('settings', {'key': 'do_seq', 'value': '1'});

    await db.execute('''
      CREATE TABLE items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        unit TEXT NOT NULL,
        default_rate REAL NOT NULL,
        stock_qty REAL NOT NULL DEFAULT 0,
        low_stock_alert REAL NOT NULL DEFAULT 5,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT,
        area TEXT NOT NULL,
        note TEXT,
        opening_balance REAL NOT NULL DEFAULT 0,
        credit_limit REAL,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE customer_item_rates (
        customer_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        rate REAL NOT NULL,
        PRIMARY KEY (customer_id, item_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE delivery_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        do_no TEXT NOT NULL UNIQUE,
        customer_id INTEGER NOT NULL,
        do_date TEXT NOT NULL,
        total_amount REAL NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        converted_bill_id INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE do_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        do_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        item_name TEXT NOT NULL,
        unit TEXT NOT NULL,
        qty REAL NOT NULL,
        rate REAL NOT NULL,
        subtotal REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE bills (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bill_no TEXT NOT NULL UNIQUE,
        customer_id INTEGER NOT NULL,
        bill_date TEXT NOT NULL,
        total_amount REAL NOT NULL,
        paid_amount REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'UNPAID',
        payment_mode TEXT NOT NULL,
        source_type TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE bill_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bill_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        item_name TEXT NOT NULL,
        unit TEXT NOT NULL,
        qty REAL NOT NULL,
        rate REAL NOT NULL,
        subtotal REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        pay_date TEXT NOT NULL,
        amount REAL NOT NULL,
        mode TEXT NOT NULL,
        note TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE payment_allocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payment_id INTEGER NOT NULL,
        bill_id INTEGER NOT NULL,
        allocated_amount REAL NOT NULL
      )
    ''');
  }

  Future<String> _nextNumber(Transaction txn, String seqKey, String prefix) async {
    final rows = await txn.query('settings', where: 'key = ?', whereArgs: [seqKey]);
    final current = int.parse(rows.first['value'] as String);
    await txn.update(
      'settings',
      {'value': (current + 1).toString()},
      where: 'key = ?',
      whereArgs: [seqKey],
    );
    return '$prefix-${current.toString().padLeft(3, '0')}';
  }

  /// D.O. banate hi stock deduct hoga; Ledger debit nahi hoga.
  Future<int> createDeliveryOrder({
    required int customerId,
    required String dateDdMmYyyy,
    required List<Map<String, dynamic>> lines,
  }) async {
    final database = await db;
    return database.transaction((txn) async {
      final doNo = await _nextNumber(txn, 'do_seq', 'DO');
      double total = 0;
      for (final l in lines) {
        total += round2((l['qty'] as double) * (l['rate'] as double));
      }
      final doId = await txn.insert('delivery_orders', {
        'do_no': doNo,
        'customer_id': customerId,
        'do_date': dateDdMmYyyy,
        'total_amount': round2(total),
        'status': 'PENDING',
      });
      for (final l in lines) {
        final qty = l['qty'] as double;
        final rate = round2(l['rate'] as double);
        await txn.insert('do_items', {
          'do_id': doId,
          'item_id': l['item_id'],
          'item_name': l['item_name'],
          'unit': l['unit'],
          'qty': qty,
          'rate': rate,
          'subtotal': round2(qty * rate),
        });
        await txn.rawUpdate(
          'UPDATE items SET stock_qty = stock_qty - ? WHERE id = ?',
          [qty, l['item_id']],
        );
      }
      return doId;
    });
  }

  /// Weekly D.O. -> 1 Final Bill (Stock dobara nahi katega!)
  Future<int?> mergeAllPendingDOsToBill({
    required int customerId,
    required String billDateDdMmYyyy,
  }) async {
    final database = await db;
    return database.transaction((txn) async {
      final pendingDos = await txn.query(
        'delivery_orders',
        where: "customer_id = ? AND status = 'PENDING'",
        whereArgs: [customerId],
        orderBy: 'id ASC',
      );
      if (pendingDos.isEmpty) return null;

      final billNo = await _nextNumber(txn, 'inv_seq', 'INV');
      double total = 0;
      for (final d in pendingDos) {
        total += (d['total_amount'] as num).toDouble();
      }
      total = round2(total);

      final billId = await txn.insert('bills', {
        'bill_no': billNo,
        'customer_id': customerId,
        'bill_date': billDateDdMmYyyy,
        'total_amount': total,
        'paid_amount': 0,
        'status': 'UNPAID',
        'payment_mode': 'UDHAR',
        'source_type': 'DO_MERGED',
      });

      for (final d in pendingDos) {
        final doId = d['id'] as int;
        final items = await txn.query('do_items', where: 'do_id = ?', whereArgs: [doId]);
        for (final it in items) {
          await txn.insert('bill_items', {
            'bill_id': billId,
            'item_id': it['item_id'],
            'item_name': it['item_name'],
            'unit': it['unit'],
            'qty': it['qty'],
            'rate': it['rate'],
            'subtotal': it['subtotal'],
          });
        }
        await txn.update(
          'delivery_orders',
          {'status': 'CONVERTED', 'converted_bill_id': billId},
          where: 'id = ?',
          whereArgs: [doId],
        );
      }
      return billId;
    });
  }

  /// Payment entry + Automatic FIFO allocation (sabse purana unpaid bill pehle clear hoga)
  Future<int> recordPaymentFIFO({
    required int customerId,
    required String payDateDdMmYyyy,
    required double amount,
    required String mode,
    String? note,
  }) async {
    final database = await db;
    return database.transaction((txn) async {
      final paymentId = await txn.insert('payments', {
        'customer_id': customerId,
        'pay_date': payDateDdMmYyyy,
        'amount': round2(amount),
        'mode': mode,
        'note': note ?? '',
      });

      double remaining = round2(amount);
      final unpaidBills = await txn.query(
        'bills',
        where: "customer_id = ? AND status != 'PAID'",
        whereArgs: [customerId],
        orderBy: 'id ASC',
      );

      for (final b in unpaidBills) {
        if (remaining <= 0) break;
        final billId = b['id'] as int;
        final total = (b['total_amount'] as num).toDouble();
        final paid = (b['paid_amount'] as num).toDouble();
        final due = round2(total - paid);
        if (due <= 0) continue;

        final alloc = remaining >= due ? due : remaining;
        final newPaid = round2(paid + alloc);
        final newStatus = newPaid >= total ? 'PAID' : 'PARTIAL';

        await txn.insert('payment_allocations', {
          'payment_id': paymentId,
          'bill_id': billId,
          'allocated_amount': alloc,
        });
        await txn.update(
          'bills',
          {'paid_amount': newPaid, 'status': newStatus},
          where: 'id = ?',
          whereArgs: [billId],
        );
        remaining = round2(remaining - alloc);
      }
      return paymentId;
    });
  }
}
