import 'package:flutter/material.dart';
import 'db/app_database.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDatabase.instance.db;
  runApp(const KiranaKhataApp());
}

class KiranaKhataApp extends StatelessWidget {
  const KiranaKhataApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kirana Khata',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B5E20)),
        scaffoldBackgroundColor: const Color(0xFFF4F6F4),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1B5E20),
          foregroundColor: Colors.white,
        ),
      ),
      home: const HomeDashboardScreen(),
    );
  }
}

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  double _totalPending = 0.0;
  int _pendingDoCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refreshSummary();
  }

  Future<void> _refreshSummary() async {
    setState(() => _loading = true);
    final db = await AppDatabase.instance.db;
    double pending = 0.0;
    int doCount = 0;

    try {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table'",
      );
      final names = tables.map((r) => (r['name'] ?? '').toString()).toSet();

      if (names.contains('customers')) {
        final rows = await db.rawQuery(
          'SELECT COALESCE(SUM(balance), 0) AS total FROM customers',
        );
        pending = _toDouble(rows.first['total']);
      } else if (names.contains('ledger_entries')) {
        final rows = await db.rawQuery(
          'SELECT COALESCE(SUM(debit - credit), 0) AS total FROM ledger_entries',
        );
        pending = _toDouble(rows.first['total']);
      }

      if (names.contains('delivery_orders')) {
        final rows = await db.rawQuery(
          "SELECT COUNT(*) AS cnt FROM delivery_orders WHERE status = 'PENDING' OR billed = 0",
        );
        doCount = _toInt(rows.first['cnt']);
      }
    } catch (_) {
      // Keep safe defaults if schema differs slightly
    }

    if (!mounted) return;
    setState(() {
      _totalPending = _round2(pending);
      _pendingDoCount = doCount;
      _loading = false;
    });
  }

  Future<void> _openModule(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    await _refreshSummary();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kirana Khata'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshSummary,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshSummary,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    title: 'Total Pending',
                    value: _loading ? '...' : '₹${_totalPending.toStringAsFixed(2)}',
                    valueColor: const Color(0xFFB71C1C),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    title: 'Pending D.O.',
                    value: _loading ? '...' : '$_pendingDoCount Orders',
                    valueColor: const Color(0xFF1B5E20),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.05,
              children: [
                _TileCard(
                  icon: Icons.receipt_long,
                  label: 'Create Bill (INV)',
                  onTap: () => _openModule(const CreateBillScreen()),
                ),
                _TileCard(
                  icon: Icons.local_shipping,
                  label: 'New D.O.',
                  onTap: () => _openModule(const NewDoScreen()),
                ),
                _TileCard(
                  icon: Icons.call_merge,
                  label: 'Weekly DO -> Bill',
                  onTap: () => _openModule(const WeeklyDoToBillScreen()),
                ),
                _TileCard(
                  icon: Icons.account_balance_wallet,
                  label: 'Customer Ledger',
                  onTap: () => _openModule(const CustomerLedgerScreen()),
                ),
                _TileCard(
                  icon: Icons.inventory_2,
                  label: 'Items & Stock',
                  onTap: () => _openModule(const ItemsStockScreen()),
                ),
                _TileCard(
                  icon: Icons.picture_as_pdf,
                  label: 'Area Pending A4',
                  onTap: () => _openModule(const AreaPendingScreen()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final Color valueColor;

  const _StatCard({
    required this.title,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: Colors.black54, fontSize: 13)),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                color: valueColor,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TileCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _TileCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 42, color: const Color(0xFF1B5E20)),
            const SizedBox(height: 12),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- ITEMS & STOCK ----------------
class ItemsStockScreen extends StatefulWidget {
  const ItemsStockScreen({super.key});

  @override
  State<ItemsStockScreen> createState() => _ItemsStockScreenState();
}

class _ItemsStockScreenState extends State<ItemsStockScreen> {
  final _nameCtrl = TextEditingController();
  final _rateCtrl = TextEditingController();
  final _stockCtrl = TextEditingController();
  List> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        rate REAL NOT NULL DEFAULT 0,
        stock REAL NOT NULL DEFAULT 0
      )
    ''');
    final rows = await db.query('items', orderBy: 'name ASC');
    if (mounted) setState(() => _items = rows);
  }

  Future<void> _addItem() async {
    final name = _nameCtrl.text.trim();
    final rate = _round2(double.tryParse(_rateCtrl.text.trim()) ?? 0);
    final stock = _round2(double.tryParse(_stockCtrl.text.trim()) ?? 0);
    if (name.isEmpty) return;

    final db = await AppDatabase.instance.db;
    await db.insert('items', {'name': name, 'rate': rate, 'stock': stock});
    _nameCtrl.clear();
    _rateCtrl.clear();
    _stockCtrl.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Items & Stock')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Item Name')),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _rateCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Rate (₹)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _stockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Opening Stock'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(onPressed: _addItem, child: const Text('Save Item')),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _items.length,
              itemBuilder: (_, i) {
                final r = _items[i];
                return ListTile(
                  title: Text('${r['name']}'),
                  subtitle: Text('Stock: ${_toDouble(r['stock']).toStringAsFixed(2)}'),
                  trailing: Text('₹${_toDouble(r['rate']).toStringAsFixed(2)}'),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- CUSTOMER LEDGER ----------------
class CustomerLedgerScreen extends StatefulWidget {
  const CustomerLedgerScreen({super.key});

  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  final _nameCtrl = TextEditingController();
  final _areaCtrl = TextEditingController(text: 'Tendukheda');
  List> _customers = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        area TEXT NOT NULL DEFAULT 'Tendukheda',
        balance REAL NOT NULL DEFAULT 0
      )
    ''');
    final rows = await db.query('customers', orderBy: 'name ASC');
    if (mounted) setState(() => _customers = rows);
  }

  Future<void> _addCustomer() async {
    final name = _nameCtrl.text.trim();
    final area = _areaCtrl.text.trim().isEmpty ? 'Tendukheda' : _areaCtrl.text.trim();
    if (name.isEmpty) return;
    final db = await AppDatabase.instance.db;
    await db.insert('customers', {'name': name, 'area': area, 'balance': 0.0});
    _nameCtrl.clear();
    await _load();
  }

  Future<void> _receivePayment(Map<String, Object?> customer) async {
    final ctrl = TextEditingController();
    final amt = await showDialog<double>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Payment: ${customer['name']}'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Amount Received (₹)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, double.tryParse(ctrl.text.trim())),
            child: const Text('Apply FIFO'),
          ),
        ],
      ),
    );
    if (amt == null || amt <= 0) return;

    final db = await AppDatabase.instance.db;
    final id = customer['id'];
    final currentBal = _toDouble(customer['balance']);
    final newBal = _round2(currentBal - amt);
    await db.update('customers', {'balance': newBal}, where: 'id = ?', whereArgs: [id]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Customer Ledger')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Customer Name'))),
                const SizedBox(width: 8),
                SizedBox(width: 120, child: TextField(controller: _areaCtrl, decoration: const InputDecoration(labelText: 'Area'))),
                const SizedBox(width: 8),
                ElevatedButton(onPressed: _addCustomer, child: const Text('Add')),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _customers.length,
              itemBuilder: (_, i) {
                final c = _customers[i];
                final bal = _toDouble(c['balance']);
                return ListTile(
                  title: Text('${c['name']}'),
                  subtitle: Text('Area: ${c['area']}'),
                  trailing: Text(
                    '₹${bal.toStringAsFixed(2)}',
                    style: TextStyle(
                      color: bal > 0 ? const Color(0xFFB71C1C) : const Color(0xFF1B5E20),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onTap: () => _receivePayment(c),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- NEW D.O. ----------------
class NewDoScreen extends StatefulWidget {
  const NewDoScreen({super.key});

  @override
  State<NewDoScreen> createState() => _NewDoScreenState();
}

class _NewDoScreenState extends State<NewDoScreen> {
  int? _customerId;
  int? _itemId;
  final _qtyCtrl = TextEditingController(text: '1');
  List> _customers = [];
  List> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS delivery_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        qty REAL NOT NULL,
        amount REAL NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        billed INTEGER NOT NULL DEFAULT 0
      )
    ''');
    final c = await db.query('customers');
    final it = await db.query('items');
    if (mounted) {
      setState(() {
        _customers = c;
        _items = it;
        _customerId = c.isNotEmpty ? _toInt(c.first['id']) : null;
        _itemId = it.isNotEmpty ? _toInt(it.first['id']) : null;
      });
    }
  }

  Future<void> _saveDo() async {
    if (_customerId == null || _itemId == null) return;
    final qty = _round2(double.tryParse(_qtyCtrl.text.trim()) ?? 0);
    if (qty <= 0) return;

    final db = await AppDatabase.instance.db;
    final itemRows = await db.query('items', where: 'id = ?', whereArgs: [_itemId]);
    final rate = itemRows.isNotEmpty ? _toDouble(itemRows.first['rate']) : 0.0;
    final stock = itemRows.isNotEmpty ? _toDouble(itemRows.first['stock']) : 0.0;
    final amt = _round2(rate * qty);

    await db.insert('delivery_orders', {
      'customer_id': _customerId,
      'item_id': _itemId,
      'qty': qty,
      'amount': amt,
      'status': 'PENDING',
      'billed': 0,
    });
    await db.update(
      'items',
      {'stock': _round2(stock - qty)},
      where: 'id = ?',
      whereArgs: [_itemId],
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('D.O. saved (₹${amt.toStringAsFixed(2)}) & stock updated')),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New D.O.')),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            DropdownButtonFormField<int>(
              value: _customerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: _customers
                  .map((c) => DropdownMenuItem(value: _toInt(c['id']), child: Text('${c['name']}')))
                  .toList(),
              onChanged: (v) => setState(() => _customerId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: _itemId,
              decoration: const InputDecoration(labelText: 'Item'),
              items: _items
                  .map((it) => DropdownMenuItem(value: _toInt(it['id']), child: Text('${it['name']}')))
                  .toList(),
              onChanged: (v) => setState(() => _itemId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Quantity'),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(onPressed: _saveDo, child: const Text('Create D.O.')),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- WEEKLY DO -> BILL ----------------
class WeeklyDoToBillScreen extends StatefulWidget {
  const WeeklyDoToBillScreen({super.key});

  @override
  State<WeeklyDoToBillScreen> createState() => _WeeklyDoToBillScreenState();
}

class _WeeklyDoToBillScreenState extends State<WeeklyDoToBillScreen> {
  List> _pendingDos = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.rawQuery('''
      SELECT d.id, d.customer_id, d.amount, c.name AS customer_name
      FROM delivery_orders d
      LEFT JOIN customers c ON c.id = d.customer_id
      WHERE d.billed = 0
    ''');
    if (mounted) setState(() => _pendingDos = rows);
  }

  Future<void> _mergeToBills() async {
    final db = await AppDatabase.instance.db;
    final grouped = <int, double>{};
    for (final d in _pendingDos) {
      final cid = _toInt(d['customer_id']);
      grouped[cid] = _round2((grouped[cid] ?? 0) + _toDouble(d['amount']));
    }
    for (final entry in grouped.entries) {
      final rows = await db.query('customers', where: 'id = ?', whereArgs: [entry.key]);
      final bal = rows.isNotEmpty ? _toDouble(rows.first['balance']) : 0.0;
      await db.update(
        'customers',
        {'balance': _round2(bal + entry.value)},
        where: 'id = ?',
        whereArgs: [entry.key],
      );
    }
    await db.update('delivery_orders', {'billed': 1, 'status': 'BILLED'}, where: 'billed = 0');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pending D.O. merged into customer bills')),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly DO -> Bill')),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: _pendingDos.length,
              itemBuilder: (_, i) {
                final d = _pendingDos[i];
                return ListTile(
                  title: Text('D.O. #${d['id']} — ${d['customer_name'] ?? 'Customer'}'),
                  trailing: Text('₹${_toDouble(d['amount']).toStringAsFixed(2)}'),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _pendingDos.isEmpty ? null : _mergeToBills,
                child: const Text('Merge Pending D.O. into Bills'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- CREATE BILL (INV) ----------------
class CreateBillScreen extends StatefulWidget {
  const CreateBillScreen({super.key});

  @override
  State<CreateBillScreen> createState() => _CreateBillScreenState();
}

class _CreateBillScreenState extends State<CreateBillScreen> {
  int? _customerId;
  final _amtCtrl = TextEditingController();
  List> _customers = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final c = await db.query('customers');
    if (mounted) {
      setState(() {
        _customers = c;
        _customerId = c.isNotEmpty ? _toInt(c.first['id']) : null;
      });
    }
  }

  Future<void> _saveBill() async {
    if (_customerId == null) return;
    final amt = _round2(double.tryParse(_amtCtrl.text.trim()) ?? 0);
    if (amt <= 0) return;
    final db = await AppDatabase.instance.db;
    final rows = await db.query('customers', where: 'id = ?', whereArgs: [_customerId]);
    final bal = rows.isNotEmpty ? _toDouble(rows.first['balance']) : 0.0;
    await db.update(
      'customers',
      {'balance': _round2(bal + amt)},
      where: 'id = ?',
      whereArgs: [_customerId],
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Invoice ₹${amt.toStringAsFixed(2)} added to ledger')),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create Bill (INV)')),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            DropdownButtonFormField<int>(
              value: _customerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: _customers
                  .map((c) => DropdownMenuItem(value: _toInt(c['id']), child: Text('${c['name']}')))
                  .toList(),
              onChanged: (v) => setState(() => _customerId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amtCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Invoice Amount (₹)'),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(onPressed: _saveBill, child: const Text('Save Invoice')),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- AREA PENDING A4 ----------------
class AreaPendingScreen extends StatefulWidget {
  const AreaPendingScreen({super.key});

  @override
  State<AreaPendingScreen> createState() => _AreaPendingScreenState();
}

class _AreaPendingScreenState extends State<AreaPendingScreen> {
  String _selectedArea = 'Tendukheda';
  final _areas = const ['Tendukheda', 'Kareli', 'Narsinghpur'];
  List> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final res = await db.query(
      'customers',
      where: 'area = ? AND balance > 0',
      whereArgs: [_selectedArea],
      orderBy: 'balance DESC',
    );
    if (mounted) setState(() => _rows = res);
  }

  @override
  Widget build(BuildContext context) {
    final total = _rows.fold<double>(0, (sum, r) => _round2(sum + _toDouble(r['balance'])));
    return Scaffold(
      appBar: AppBar(title: const Text('Area Pending A4')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Wrap(
              spacing: 8,
              children: _areas.map((a) {
                return ChoiceChip(
                  label: Text(a),
                  selected: _selectedArea == a,
                  onSelected: (_) {
                    setState(() => _selectedArea = a);
                    _load();
                  },
                );
              }).toList(),
            ),
          ),
          ListTile(
            title: Text('$_selectedArea Total Pending'),
            trailing: Text(
              '₹${total.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
          const Divider(),
          Expanded(
            child: ListView.builder(
              itemCount: _rows.length,
              itemBuilder: (_, i) {
                final r = _rows[i];
                return ListTile(
                  title: Text('${r['name']}'),
                  trailing: Text('₹${_toDouble(r['balance']).toStringAsFixed(2)}'),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

double _toDouble(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '') ?? 0.0;
}

int _toInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

double _round2(double v) => double.parse(v.toStringAsFixed(2));
