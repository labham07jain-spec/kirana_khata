import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'db/app_database.dart';

typedef RowMap = Map<String, Object?>;
typedef RowList = List<RowMap>;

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
      final pRows = await db.rawQuery(
        'SELECT COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0) AS total FROM customers',
      );
      pending = _toDouble(pRows.first['total']);

      final dRows = await db.rawQuery(
        "SELECT COUNT(*) AS cnt FROM delivery_orders WHERE billed = 0 AND status != 'CANCELLED'",
      );
      doCount = _toInt(dRows.first['cnt']);
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _totalPending = _round2(pending);
      _pendingDoCount = doCount;
      _loading = false;
    });
  }

  Future<void> _openModule(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await _refreshSummary();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kirana Khata'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshSummary),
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

  const _StatCard({required this.title, required this.value, required this.valueColor});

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
            Text(value, style: TextStyle(color: valueColor, fontSize: 22, fontWeight: FontWeight.bold)),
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

  const _TileCard({required this.icon, required this.label, required this.onTap});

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
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// ---------------- ITEMS & STOCK (DYNAMIC PACK / BORI CONVERSION) ----------------
class ItemsStockScreen extends StatefulWidget {
  const ItemsStockScreen({super.key});

  @override
  State<ItemsStockScreen> createState() => _ItemsStockScreenState();
}

class _ItemsStockScreenState extends State<ItemsStockScreen> {
  final _nameCtrl = TextEditingController();
  final _baseUnitCtrl = TextEditingController(text: 'kg');
  final _packLabelCtrl = TextEditingController(text: 'Bori');
  final _packSizeCtrl = TextEditingController(text: '30');
  final _rateCtrl = TextEditingController();
  final _packRateCtrl = TextEditingController();
  final _openingCtrl = TextEditingController();
  String _openingMode = 'PACK';
  RowList _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.query('items', orderBy: 'name ASC');
    if (mounted) setState(() => _items = rows);
  }

  Future<void> _saveItem() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;

    final baseUnit = _baseUnitCtrl.text.trim().isEmpty ? 'kg' : _baseUnitCtrl.text.trim();
    final packLabel = _packLabelCtrl.text.trim().isEmpty ? 'Bori' : _packLabelCtrl.text.trim();
    final packSize = _round2(double.tryParse(_packSizeCtrl.text.trim()) ?? 0);
    final rate = _round2(double.tryParse(_rateCtrl.text.trim()) ?? 0);
    final packRateRaw = double.tryParse(_packRateCtrl.text.trim());
    final packRate = packRateRaw != null && packRateRaw > 0 ? _round2(packRateRaw) : null;
    final openingInput = _round2(double.tryParse(_openingCtrl.text.trim()) ?? 0);

    final stockBase = (_openingMode == 'PACK' && packSize > 0)
        ? _round2(openingInput * packSize)
        : openingInput;

    final db = await AppDatabase.instance.db;
    await db.insert('items', {
      'name': name,
      'base_unit': baseUnit,
      'pack_label': packLabel,
      'pack_size': packSize,
      'rate_per_base': rate,
      'pack_rate': packRate,
      'stock_base': stockBase,
      'created_at': DateTime.now().toIso8601String(),
    });

    _nameCtrl.clear();
    _rateCtrl.clear();
    _packRateCtrl.clear();
    _openingCtrl.clear();
    await _load();
  }

  Future<void> _adjustStock(RowMap item, double deltaBase) async {
    final db = await AppDatabase.instance.db;
    final nextStock = _round2(_toDouble(item['stock_base']) + deltaBase);
    await db.update('items', {'stock_base': nextStock}, where: 'id = ?', whereArgs: [item['id']]);
    await _load();
  }

  String _formatStockBreakdown(RowMap item) {
    final baseUnit = (item['base_unit'] ?? 'kg').toString();
    final packLabel = (item['pack_label'] ?? 'Bori').toString();
    final packSize = _toDouble(item['pack_size']);
    final stock = _toDouble(item['stock_base']);

    if (packSize > 0) {
      final packs = (stock / packSize).floor();
      final rem = _round2(stock - (packs * packSize));
      return '${stock.toStringAsFixed(2)} $baseUnit ($packs $packLabel + ${rem.toStringAsFixed(2)} $baseUnit)';
    }
    return '${stock.toStringAsFixed(2)} $baseUnit';
  }

  @override
  Widget build(BuildContext context) {
    final packSize = double.tryParse(_packSizeCtrl.text.trim()) ?? 0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0;
    final previewPackRate = (double.tryParse(_packRateCtrl.text.trim()) ?? (rate * packSize));

    return Scaffold(
      appBar: AppBar(title: const Text('Items & Stock')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Card(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Item Name (e.g. Atta, Rice, Sugar)')),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _baseUnitCtrl, decoration: const InputDecoration(labelText: 'Base Unit (kg/pcs)'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _packLabelCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Pack Label (Bori)'))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _packSizeCtrl,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: '1 Pack = ?'),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _rateCtrl,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Rate / Base (₹)'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _packRateCtrl,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Pack Rate (Optional ₹)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _openingCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Opening Stock'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: _openingMode,
                          items: [
                            DropdownMenuItem(value: 'PACK', child: Text(_packLabelCtrl.text.trim().isEmpty ? 'Pack' : _packLabelCtrl.text.trim())),
                            DropdownMenuItem(value: 'BASE', child: Text(_baseUnitCtrl.text.trim().isEmpty ? 'Base' : _baseUnitCtrl.text.trim())),
                          ],
                          onChanged: (v) => setState(() => _openingMode = v ?? 'PACK'),
                        ),
                      ],
                    ),
                    if (packSize > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Preview: 1 ${_packLabelCtrl.text.trim()} = ${packSize.toStringAsFixed(2)} ${_baseUnitCtrl.text.trim()} | Est. Pack Rate: ₹${previewPackRate.toStringAsFixed(2)}',
                            style: const TextStyle(fontSize: 12, color: Colors.black54),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(onPressed: _saveItem, child: const Text('Save Item')),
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
                final it = _items[i];
                final pSize = _toDouble(it['pack_size']);
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: ListTile(
                    title: Text('${it['name']}  •  ₹${_toDouble(it['rate_per_base']).toStringAsFixed(2)}/${it['base_unit']}'),
                    subtitle: Text(_formatStockBreakdown(it)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          tooltip: pSize > 0 ? '+1 ${it['pack_label']}' : '+1',
                          onPressed: () => _adjustStock(it, pSize > 0 ? pSize : 1),
                        ),
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          tooltip: pSize > 0 ? '-1 ${it['pack_label']}' : '-1',
                          onPressed: () => _adjustStock(it, pSize > 0 ? -pSize : -1),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- CUSTOMER LEDGER (CUSTOM AREA + FIFO PAYMENT) ----------------
class CustomerLedgerScreen extends StatefulWidget {
  const CustomerLedgerScreen({super.key});

  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _areaCtrl = TextEditingController();
  final _openingBalCtrl = TextEditingController();
  final _examples = const ['Tendukheda', 'Kareli', 'Narsinghpur'];
  RowList _customers = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.query('customers', orderBy: 'name ASC');
    if (mounted) setState(() => _customers = rows);
  }

  Future<void> _addCustomer() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final phone = _phoneCtrl.text.trim();
    final area = _areaCtrl.text.trim();
    final opening = _round2(double.tryParse(_openingBalCtrl.text.trim()) ?? 0);

    final db = await AppDatabase.instance.db;
    final id = await db.insert('customers', {
      'name': name,
      'phone': phone,
      'area': area,
      'balance': opening,
      'created_at': DateTime.now().toIso8601String(),
    });
    if (opening != 0) {
      await db.insert('ledger_entries', {
        'customer_id': id,
        'entry_type': 'OPENING',
        'debit': opening > 0 ? opening : 0,
        'credit': opening < 0 ? -opening : 0,
        'note': 'Opening Balance',
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    _nameCtrl.clear();
    _phoneCtrl.clear();
    _areaCtrl.clear();
    _openingBalCtrl.clear();
    await _load();
  }

  Future<void> _receivePaymentFifo(RowMap customer) async {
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
    final cid = _toInt(customer['id']);
    double remaining = _round2(amt);

    // FIFO against oldest pending invoices first
    final invs = await db.query(
      'invoices',
      where: 'customer_id = ? AND pending_amount > 0',
      whereArgs: [cid],
      orderBy: 'id ASC',
    );
    for (final inv in invs) {
      if (remaining <= 0) break;
      final invPending = _toDouble(inv['pending_amount']);
      final applied = remaining >= invPending ? invPending : remaining;
      await db.update(
        'invoices',
        {
          'paid_amount': _round2(_toDouble(inv['paid_amount']) + applied),
          'pending_amount': _round2(invPending - applied),
        },
        where: 'id = ?',
        whereArgs: [inv['id']],
      );
      remaining = _round2(remaining - applied);
    }

    final newBal = _round2(_toDouble(customer['balance']) - amt);
    await db.update('customers', {'balance': newBal}, where: 'id = ?', whereArgs: [cid]);
    await db.insert('ledger_entries', {
      'customer_id': cid,
      'entry_type': 'PAYMENT',
      'debit': 0,
      'credit': _round2(amt),
      'note': 'FIFO Payment Received',
      'created_at': DateTime.now().toIso8601String(),
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Customer Ledger')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Card(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Customer Name'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile'))),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _areaCtrl, decoration: const InputDecoration(labelText: 'Area (Custom / Any)'))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _openingBalCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Opening Pending (₹)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        const Text('Examples:', style: TextStyle(fontSize: 12, color: Colors.black54)),
                        ..._examples.map(
                          (ex) => ActionChip(
                            label: Text(ex, style: const TextStyle(fontSize: 12)),
                            onPressed: () => _areaCtrl.text = ex,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(onPressed: _addCustomer, child: const Text('Add Customer')),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _customers.length,
              itemBuilder: (_, i) {
                final c = _customers[i];
                final bal = _toDouble(c['balance']);
                final area = (c['area'] ?? '').toString().trim();
                return ListTile(
                  title: Text('${c['name']}'),
                  subtitle: Text(area.isEmpty ? 'Area: Unassigned' : 'Area: $area'),
                  trailing: Text(
                    '₹${bal.toStringAsFixed(2)}',
                    style: TextStyle(
                      color: bal > 0 ? const Color(0xFFB71C1C) : const Color(0xFF1B5E20),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onTap: () => _receivePaymentFifo(c),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- NEW D.O. (PACK OR BASE UNIT + STOCK DEDUCTION) ----------------
class NewDoScreen extends StatefulWidget {
  const NewDoScreen({super.key});

  @override
  State<NewDoScreen> createState() => _NewDoScreenState();
}

class _NewDoScreenState extends State<NewDoScreen> {
  int? _customerId;
  int? _itemId;
  String _soldUnit = 'PACK';
  final _qtyCtrl = TextEditingController(text: '1');
  RowList _customers = [];
  RowList _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final c = await db.query('customers', orderBy: 'name ASC');
    final it = await db.query('items', orderBy: 'name ASC');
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
    if (itemRows.isEmpty) return;
    final item = itemRows.first;

    final packSize = _toDouble(item['pack_size']);
    final rateBase = _toDouble(item['rate_per_base']);
    final packRate = item['pack_rate'] == null ? null : _toDouble(item['pack_rate']);
    final stockBase = _toDouble(item['stock_base']);

    final usePack = _soldUnit == 'PACK' && packSize > 0;
    final qtyBase = usePack ? _round2(qty * packSize) : qty;
    final amount = usePack
        ? _round2((packRate ?? (rateBase * packSize)) * qty)
        : _round2(rateBase * qty);

    final doId = await db.insert('delivery_orders', {
      'customer_id': _customerId,
      'status': 'PENDING',
      'billed': 0,
      'total_amount': amount,
      'created_at': DateTime.now().toIso8601String(),
    });

    await db.insert('delivery_order_items', {
      'do_id': doId,
      'item_id': _itemId,
      'sold_unit': usePack ? (item['pack_label'] ?? 'PACK').toString() : (item['base_unit'] ?? 'BASE').toString(),
      'entered_qty': qty,
      'pack_size_snapshot': usePack ? packSize : 0,
      'qty_base': qtyBase,
      'rate_snapshot': usePack ? (packRate ?? (rateBase * packSize)) : rateBase,
      'line_total': amount,
    });

    await db.update(
      'items',
      {'stock_base': _round2(stockBase - qtyBase)},
      where: 'id = ?',
      whereArgs: [_itemId],
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('D.O. #$doId saved (₹${amount.toStringAsFixed(2)})')),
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
              initialValue: _customerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: _customers.map((c) => DropdownMenuItem<int>(value: _toInt(c['id']), child: Text('${c['name']}'))).toList(),
              onChanged: (v) => setState(() => _customerId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _itemId,
              decoration: const InputDecoration(labelText: 'Item'),
              items: _items.map((it) => DropdownMenuItem<int>(value: _toInt(it['id']), child: Text('${it['name']}'))).toList(),
              onChanged: (v) => setState(() => _itemId = v),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantity'),
                  ),
                ),
                const SizedBox(width: 10),
                DropdownButton<String>(
                  value: _soldUnit,
                  items: const [
                    DropdownMenuItem(value: 'PACK', child: Text('Pack / Bori')),
                    DropdownMenuItem(value: 'BASE', child: Text('Base / kg')),
                  ],
                  onChanged: (v) => setState(() => _soldUnit = v ?? 'PACK'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _saveDo, child: const Text('Create D.O.'))),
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
  RowList _pendingDos = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.rawQuery('''
      SELECT d.id, d.customer_id, d.total_amount, c.name AS customer_name
      FROM delivery_orders d
      LEFT JOIN customers c ON c.id = d.customer_id
      WHERE d.billed = 0 AND d.status != 'CANCELLED'
      ORDER BY d.id ASC
    ''');
    if (mounted) setState(() => _pendingDos = rows);
  }

  Future<void> _mergeToBills() async {
    if (_pendingDos.isEmpty) return;
    final db = await AppDatabase.instance.db;
    final grouped = <int, double>{};
    for (final d in _pendingDos) {
      final cid = _toInt(d['customer_id']);
      grouped[cid] = _round2((grouped[cid] ?? 0) + _toDouble(d['total_amount']));
    }

    final now = DateTime.now().toIso8601String();
    for (final entry in grouped.entries) {
      final cid = entry.key;
      final amt = entry.value;
      final invNo = 'WK-${DateTime.now().millisecondsSinceEpoch}-$cid';
      await db.insert('invoices', {
        'invoice_no': invNo,
        'customer_id': cid,
        'source': 'WEEKLY_DO',
        'total_amount': amt,
        'paid_amount': 0,
        'pending_amount': amt,
        'created_at': now,
      });

      final cRows = await db.query('customers', where: 'id = ?', whereArgs: [cid]);
      final bal = cRows.isNotEmpty ? _toDouble(cRows.first['balance']) : 0.0;
      await db.update('customers', {'balance': _round2(bal + amt)}, where: 'id = ?', whereArgs: [cid]);

      await db.insert('ledger_entries', {
        'customer_id': cid,
        'entry_type': 'INVOICE',
        'debit': amt,
        'credit': 0,
        'note': 'Weekly DO Merge ($invNo)',
        'created_at': now,
      });
    }

    await db.update('delivery_orders', {'billed': 1, 'status': 'BILLED'}, where: "billed = 0 AND status != 'CANCELLED'");
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pending D.O. merged into bills')));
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
                  trailing: Text('₹${_toDouble(d['total_amount']).toStringAsFixed(2)}'),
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
  final _paidCtrl = TextEditingController(text: '0');
  RowList _customers = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final c = await db.query('customers', orderBy: 'name ASC');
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
    final paid = _round2(double.tryParse(_paidCtrl.text.trim()) ?? 0);
    if (amt <= 0) return;
    final pending = _round2((amt - paid).clamp(0, amt).toDouble());
    final now = DateTime.now().toIso8601String();
    final invNo = 'INV-${DateTime.now().millisecondsSinceEpoch}';

    final db = await AppDatabase.instance.db;
    await db.insert('invoices', {
      'invoice_no': invNo,
      'customer_id': _customerId,
      'source': 'DIRECT',
      'total_amount': amt,
      'paid_amount': paid,
      'pending_amount': pending,
      'created_at': now,
    });

    final cRows = await db.query('customers', where: 'id = ?', whereArgs: [_customerId]);
    final bal = cRows.isNotEmpty ? _toDouble(cRows.first['balance']) : 0.0;
    await db.update('customers', {'balance': _round2(bal + pending)}, where: 'id = ?', whereArgs: [_customerId]);

    await db.insert('ledger_entries', {
      'customer_id': _customerId,
      'entry_type': 'INVOICE',
      'debit': amt,
      'credit': paid,
      'note': 'Direct Bill $invNo',
      'created_at': now,
    });

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved $invNo (Pending ₹${pending.toStringAsFixed(2)})')));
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
              initialValue: _customerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: _customers.map((c) => DropdownMenuItem<int>(value: _toInt(c['id']), child: Text('${c['name']}'))).toList(),
              onChanged: (v) => setState(() => _customerId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amtCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Invoice Amount (₹)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _paidCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Cash Paid Now (₹)'),
            ),
            const SizedBox(height: 18),
            SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _saveBill, child: const Text('Save Invoice'))),
          ],
        ),
      ),
    );
  }
}

// ---------------- AREA PENDING A4 (DYNAMIC CUSTOM AREAS + PDF) ----------------
class AreaPendingScreen extends StatefulWidget {
  const AreaPendingScreen({super.key});

  @override
  State<AreaPendingScreen> createState() => _AreaPendingScreenState();
}

class _AreaPendingScreenState extends State<AreaPendingScreen> {
  String _selectedArea = 'ALL';
  List<String> _areas = ['ALL'];
  RowList _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final areaRows = await db.rawQuery(
      "SELECT DISTINCT TRIM(area) AS area FROM customers WHERE TRIM(area) != '' ORDER BY area ASC",
    );
    final dynamicAreas = areaRows.map((r) => (r['area'] ?? '').toString()).where((s) => s.isNotEmpty).toList();
    final chips = ['ALL', ...dynamicAreas];
    if (!chips.contains(_selectedArea)) {
      _selectedArea = 'ALL';
    }

    final res = _selectedArea == 'ALL'
        ? await db.query('customers', where: 'balance > 0', orderBy: 'area ASC, balance DESC')
        : await db.query('customers', where: 'area = ? AND balance > 0', whereArgs: [_selectedArea], orderBy: 'balance DESC');

    if (mounted) {
      setState(() {
        _areas = chips;
        _rows = res;
      });
    }
  }

  Future<void> _printA4Pdf() async {
    final total = _rows.fold<double>(0, (sum, r) => _round2(sum + _toDouble(r['balance'])));
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('Kirana Khata - Area Pending Report', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            pw.Text('Area: $_selectedArea   |   Total Pending: Rs. ${total.toStringAsFixed(2)}'),
            pw.Divider(),
            ..._rows.map(
              (r) => pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('${r['name']} (${r['area'] ?? ''})'),
                  pw.Text('Rs. ${_toDouble(r['balance']).toStringAsFixed(2)}'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  @override
  Widget build(BuildContext context) {
    final total = _rows.fold<double>(0, (sum, r) => _round2(sum + _toDouble(r['balance'])));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Area Pending A4'),
        actions: [
          IconButton(icon: const Icon(Icons.picture_as_pdf), onPressed: _rows.isEmpty ? null : _printA4Pdf),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Wrap(
              spacing: 8,
              children: _areas.map((a) {
                return ChoiceChip(
                  label: Text(a == 'ALL' ? 'All Areas' : a),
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
            title: Text('${_selectedArea == 'ALL' ? 'All Areas' : _selectedArea} Total Pending'),
            trailing: Text('₹${total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          ),
          const Divider(),
          Expanded(
            child: ListView.builder(
              itemCount: _rows.length,
              itemBuilder: (_, i) {
                final r = _rows[i];
                return ListTile(
                  title: Text('${r['name']}'),
                  subtitle: Text('${r['area'] ?? ''}'),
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
