import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'db/app_database.dart';

typedef RowMap = Map<String, Object?>;
typedef RowList = List<RowMap>;
typedef StrokeList = List<List<Offset>>;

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
        scaffoldBackgroundColor: const Color(0xFFF3F6F3),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1B5E20),
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFE1E8E2)),
          ),
        ),
      ),
      home: const StartupGate(),
    );
  }
}

// ---------------- STARTUP GATE (FIRST-LAUNCH OWNER SETUP) ----------------
class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool _loading = true;
  bool _hasShop = false;

  @override
  void initState() {
    super.initState();
    _checkShop();
  }

  Future<void> _checkShop() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.query('shop_profile', where: 'id = 1');
    final ok = rows.isNotEmpty && (rows.first['shop_name'] ?? '').toString().trim().isNotEmpty;
    if (mounted) {
      setState(() {
        _hasShop = ok;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_hasShop) {
      return ShopSetupScreen(
        isFirstLaunch: true,
        onSaved: () => Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const HomeDashboardScreen()),
        ),
      );
    }
    return const HomeDashboardScreen();
  }
}

// ---------------- SHOP SETUP & SIGNATURE PAD ----------------
class ShopSetupScreen extends StatefulWidget {
  final bool isFirstLaunch;
  final VoidCallback? onSaved;

  const ShopSetupScreen({super.key, this.isFirstLaunch = false, this.onSaved});

  @override
  State<ShopSetupScreen> createState() => _ShopSetupScreenState();
}

class _ShopSetupScreenState extends State<ShopSetupScreen> {
  final _shopCtrl = TextEditingController();
  final _ownerCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _gstCtrl = TextEditingController();
  StrokeList _strokes = [];
  List<Offset> _currentStroke = [];

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.query('shop_profile', where: 'id = 1');
    if (rows.isEmpty || !mounted) return;
    final r = rows.first;
    _shopCtrl.text = (r['shop_name'] ?? '').toString();
    _ownerCtrl.text = (r['owner_name'] ?? '').toString();
    _phoneCtrl.text = (r['phone'] ?? '').toString();
    _addrCtrl.text = (r['address'] ?? '').toString();
    _gstCtrl.text = (r['gst_no'] ?? '').toString();
    setState(() => _strokes = _decodeStrokes((r['signature_json'] ?? '[]').toString()));
  }

  Future<void> _save() async {
    final shop = _shopCtrl.text.trim();
    if (shop.isEmpty) {
      _toast('Shop Name zaroori hai');
      return;
    }
    final db = await AppDatabase.instance.db;
    await db.insert(
      'shop_profile',
      {
        'id': 1,
        'shop_name': shop,
        'owner_name': _ownerCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'address': _addrCtrl.text.trim(),
        'gst_no': _gstCtrl.text.trim(),
        'signature_json': _encodeStrokes(_strokes),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _toast('Shop profile & signature saved');
    if (widget.onSaved != null) {
      widget.onSaved!();
    } else if (mounted) {
      Navigator.pop(context);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.isFirstLaunch ? 'Owner & Shop Setup' : 'Shop Settings')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  TextField(controller: _shopCtrl, decoration: const InputDecoration(labelText: 'Shop Name *')),
                  TextField(controller: _ownerCtrl, decoration: const InputDecoration(labelText: 'Owner Name')),
                  TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile / WhatsApp')),
                  TextField(controller: _addrCtrl, decoration: const InputDecoration(labelText: 'Address / City')),
                  TextField(controller: _gstCtrl, decoration: const InputDecoration(labelText: 'GST / Tagline (Optional)')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Owner Digital Signature', style: TextStyle(fontWeight: FontWeight.w600)),
                      TextButton(
                        onPressed: () => setState(() {
                          _strokes = [];
                          _currentStroke = [];
                        }),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                  Container(
                    height: 130,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAFDF9),
                      border: Border.all(color: const Color(0xFFB7C7B9)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: GestureDetector(
                      onPanStart: (d) => setState(() => _currentStroke = [d.localPosition]),
                      onPanUpdate: (d) => setState(() => _currentStroke.add(d.localPosition)),
                      onPanEnd: (_) => setState(() {
                        if (_currentStroke.isNotEmpty) {
                          _strokes.add(List<Offset>.from(_currentStroke));
                          _currentStroke = [];
                        }
                      }),
                      child: CustomPaint(
                        painter: _SignaturePainter(
                          strokes: _currentStroke.isEmpty ? _strokes : [..._strokes, _currentStroke],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: ElevatedButton(onPressed: _save, child: const Text('Save & Continue')),
          ),
        ],
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  final StrokeList strokes;
  _SignaturePainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF102A12)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (int i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}

// ---------------- HOME DASHBOARD ----------------
class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  double _totalPending = 0.0;
  int _pendingDoCount = 0;
  String _shopName = 'Kirana Khata';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final db = await AppDatabase.instance.db;
    final sRows = await db.query('shop_profile', where: 'id = 1');
    final pRows = await db.rawQuery(
      'SELECT COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0) AS total FROM customers',
    );
    final dRows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM delivery_orders WHERE billed = 0 AND status != 'CANCELLED'",
    );
    if (!mounted) return;
    setState(() {
      if (sRows.isNotEmpty) {
        final n = (sRows.first['shop_name'] ?? '').toString().trim();
        if (n.isNotEmpty) _shopName = n;
      }
      _totalPending = _round2(_toDouble(pRows.first['total']));
      _pendingDoCount = _toInt(dRows.first['cnt']);
    });
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_shopName),
        actions: [
          IconButton(icon: const Icon(Icons.settings), onPressed: () => _open(const ShopSetupScreen())),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    title: 'Total Pending',
                    value: '₹${_totalPending.toStringAsFixed(2)}',
                    color: const Color(0xFFB71C1C),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    title: 'Pending D.O.',
                    value: '$_pendingDoCount Orders',
                    color: const Color(0xFF1B5E20),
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
              childAspectRatio: 1.15,
              children: [
                _NavTile(icon: Icons.receipt_long, label: 'Create Bill (INV)', onTap: () => _open(const CreateBillScreen())),
                _NavTile(icon: Icons.local_shipping, label: 'New D.O.', onTap: () => _open(const NewDoScreen())),
                _NavTile(icon: Icons.call_merge, label: 'Weekly DO -> Bill', onTap: () => _open(const WeeklyDoToBillScreen())),
                _NavTile(icon: Icons.folder_copy, label: 'D.O. & Bill Lists', onTap: () => _open(const RegistersScreen())),
                _NavTile(icon: Icons.account_balance_wallet, label: 'Customer Ledger', onTap: () => _open(const CustomerLedgerScreen())),
                _NavTile(icon: Icons.inventory_2, label: 'Items & Stock', onTap: () => _open(const ItemsStockScreen())),
                _NavTile(icon: Icons.picture_as_pdf, label: 'Area Pending A4', onTap: () => _open(const AreaPendingScreen())),
                _NavTile(icon: Icons.payments, label: 'Jama & Receipt', onTap: () => _open(const CustomerLedgerScreen())),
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
  final Color color;
  const _StatCard({required this.title, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: Colors.black54, fontSize: 12)),
            const SizedBox(height: 6),
            Text(value, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _NavTile({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 34, color: const Color(0xFF1B5E20)),
            const SizedBox(height: 8),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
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
  final _baseCtrl = TextEditingController(text: 'kg');
  final _packLabelCtrl = TextEditingController(text: 'Bori');
  final _packSizeCtrl = TextEditingController(text: '30');
  final _rateCtrl = TextEditingController();
  final _packRateCtrl = TextEditingController();
  final _openCtrl = TextEditingController();
  String _openMode = 'PACK';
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
    final baseUnit = _baseCtrl.text.trim().isEmpty ? 'kg' : _baseCtrl.text.trim();
    final packLabel = _packLabelCtrl.text.trim().isEmpty ? 'Bori' : _packLabelCtrl.text.trim();
    final packSize = _round2(double.tryParse(_packSizeCtrl.text.trim()) ?? 0);
    final rate = _round2(double.tryParse(_rateCtrl.text.trim()) ?? 0);
    final packRateRaw = double.tryParse(_packRateCtrl.text.trim());
    final packRate = (packRateRaw != null && packRateRaw > 0) ? _round2(packRateRaw) : null;
    final openVal = _round2(double.tryParse(_openCtrl.text.trim()) ?? 0);
    final stockBase = (_openMode == 'PACK' && packSize > 0) ? _round2(openVal * packSize) : openVal;

    final db = await AppDatabase.instance.db;
    final id = await db.insert('items', {
      'name': name,
      'base_unit': baseUnit,
      'pack_label': packLabel,
      'pack_size': packSize,
      'rate_per_base': rate,
      'pack_rate': packRate,
      'stock_base': stockBase,
      'created_at': DateTime.now().toIso8601String(),
    });
    await db.insert('stock_movements', {
      'item_id': id,
      'movement_type': 'OPENING',
      'delta_base': stockBase,
      'note': 'Opening Stock',
      'created_at': DateTime.now().toIso8601String(),
    });
    _nameCtrl.clear();
    _rateCtrl.clear();
    _packRateCtrl.clear();
    _openCtrl.clear();
    await _load();
  }

  Future<void> _adjust(RowMap item, double delta) async {
    final db = await AppDatabase.instance.db;
    final next = _round2(_toDouble(item['stock_base']) + delta);
    await db.update('items', {'stock_base': next}, where: 'id = ?', whereArgs: [item['id']]);
    await db.insert('stock_movements', {
      'item_id': _toInt(item['id']),
      'movement_type': 'ADJUST',
      'delta_base': delta,
      'note': 'Manual Adjust',
      'created_at': DateTime.now().toIso8601String(),
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final packSize = double.tryParse(_packSizeCtrl.text.trim()) ?? 0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0;
    final estPackRate = double.tryParse(_packRateCtrl.text.trim()) ?? (rate * packSize);

    return Scaffold(
      appBar: AppBar(title: const Text('Items & Stock')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Item Name (Atta, Rice, Sugar)')),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _baseCtrl, decoration: const InputDecoration(labelText: 'Base Unit'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _packLabelCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Pack Label'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _packSizeCtrl, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '1 Pack = ?'))),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _rateCtrl, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Rate / Base (₹)'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _packRateCtrl, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Pack Rate (Opt ₹)'))),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _openCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Opening Stock'))),
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: _openMode,
                          items: [
                            DropdownMenuItem(value: 'PACK', child: Text(_packLabelCtrl.text.trim().isEmpty ? 'Pack' : _packLabelCtrl.text.trim())),
                            DropdownMenuItem(value: 'BASE', child: Text(_baseCtrl.text.trim().isEmpty ? 'Base' : _baseCtrl.text.trim())),
                          ],
                          onChanged: (v) => setState(() => _openMode = v ?? 'PACK'),
                        ),
                      ],
                    ),
                    if (packSize > 0)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '1 ${_packLabelCtrl.text.trim()} = ${packSize.toStringAsFixed(2)} ${_baseCtrl.text.trim()} | Est Pack: ₹${estPackRate.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                      ),
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _saveItem, child: const Text('Save Item'))),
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
                final stock = _toDouble(it['stock_base']);
                final packs = pSize > 0 ? (stock / pSize).floor() : 0;
                final rem = pSize > 0 ? _round2(stock - packs * pSize) : stock;
                final sub = pSize > 0
                    ? '${stock.toStringAsFixed(2)} ${it['base_unit']} ($packs ${it['pack_label']} + ${rem.toStringAsFixed(2)} ${it['base_unit']})'
                    : '${stock.toStringAsFixed(2)} ${it['base_unit']}';
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: ListTile(
                    title: Text('${it['name']} • ₹${_toDouble(it['rate_per_base']).toStringAsFixed(2)}/${it['base_unit']}'),
                    subtitle: Text(sub),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => _adjust(it, pSize > 0 ? pSize : 1)),
                        IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => _adjust(it, pSize > 0 ? -pSize : -1)),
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

// ---------------- CUSTOMER LEDGER + T-ACCOUNT + JAMA RECEIPT ----------------
class CustomerLedgerScreen extends StatefulWidget {
  const CustomerLedgerScreen({super.key});

  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _areaCtrl = TextEditingController();
  final _openCtrl = TextEditingController();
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
    final area = _areaCtrl.text.trim();
    final opening = _round2(double.tryParse(_openCtrl.text.trim()) ?? 0);
    final db = await AppDatabase.instance.db;
    final id = await db.insert('customers', {
      'name': name,
      'phone': _phoneCtrl.text.trim(),
      'area': area,
      'balance': opening,
      'created_at': DateTime.now().toIso8601String(),
    });
    if (opening > 0) {
      await db.insert('ledger_entries', {
        'customer_id': id,
        'entry_type': 'OPENING',
        'debit': opening,
        'credit': 0,
        'note': 'Opening Balance',
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    _nameCtrl.clear();
    _phoneCtrl.clear();
    _areaCtrl.clear();
    _openCtrl.clear();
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
                        Expanded(child: TextField(controller: _openCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Opening Pending (₹)'))),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      children: _examples.map((ex) => ActionChip(label: Text(ex), onPressed: () => _areaCtrl.text = ex)).toList(),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(width: double.infinity, child: ElevatedButton(onPressed: _addCustomer, child: const Text('Add Customer'))),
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
                return ListTile(
                  title: Text('${c['name']}'),
                  subtitle: Text('${(c['area'] ?? '').toString().isEmpty ? 'Unassigned' : c['area']} • ${c['phone'] ?? ''}'),
                  trailing: Text(
                    '₹${bal.toStringAsFixed(2)}',
                    style: TextStyle(color: bal > 0 ? const Color(0xFFB71C1C) : const Color(0xFF1B5E20), fontWeight: FontWeight.bold),
                  ),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerTAccountScreen(customerId: _toInt(c['id']))));
                    await _load();
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerTAccountScreen extends StatefulWidget {
  final int customerId;
  const CustomerTAccountScreen({super.key, required this.customerId});

  @override
  State<CustomerTAccountScreen> createState() => _CustomerTAccountScreenState();
}

class _CustomerTAccountScreenState extends State<CustomerTAccountScreen> {
  RowMap? _customer;
  RowList _credits = [];
  RowList _debits = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final cRows = await db.query('customers', where: 'id = ?', whereArgs: [widget.customerId]);
    final entries = await db.query('ledger_entries', where: 'customer_id = ?', whereArgs: [widget.customerId], orderBy: 'created_at DESC, id DESC');
    if (!mounted) return;
    setState(() {
      _customer = cRows.isNotEmpty ? cRows.first : null;
      _credits = entries.where((e) => _toDouble(e['credit']) > 0).toList();
      _debits = entries.where((e) => _toDouble(e['debit']) > 0).toList();
    });
  }

  Future<void> _jamaDialog() async {
    final c = _customer;
    if (c == null) return;
    final pending = _toDouble(c['balance']);
    if (pending <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No pending balance to receive payment')));
      return;
    }

    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String mode = 'Cash';

    final res = await showDialog>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Jama: ${c['name']} (Pending ₹${pending.toStringAsFixed(2)})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: amtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount (₹)')),
              DropdownButtonFormField<String>(
                value: mode,
                items: const [
                  DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                  DropdownMenuItem(value: 'Bank', child: Text('Bank')),
                ],
                onChanged: (v) => setS(() => mode = v ?? 'Cash'),
              ),
              TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Note (Optional)')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, {'amt': double.tryParse(amtCtrl.text.trim()) ?? 0.0, 'mode': mode, 'note': noteCtrl.text.trim()}),
              child: const Text('Save & Receipt'),
            ),
          ],
        ),
      ),
    );
    if (res == null) return;

    final amt = _round2(_toDouble(res['amt']));
    if (amt <= 0) return;
    if (amt > pending) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Blocked: Advance jama not allowed (Max ₹${pending.toStringAsFixed(2)})')),
      );
      return;
    }

    final db = await AppDatabase.instance.db;
    double rem = amt;
    final invs = await db.query('invoices', where: 'customer_id = ? AND pending_amount > 0', whereArgs: [widget.customerId], orderBy: 'id ASC');
    for (final inv in invs) {
      if (rem <= 0) break;
      final invP = _toDouble(inv['pending_amount']);
      final applied = rem >= invP ? invP : rem;
      await db.update(
        'invoices',
        {'paid_amount': _round2(_toDouble(inv['paid_amount']) + applied), 'pending_amount': _round2(invP - applied)},
        where: 'id = ?',
        whereArgs: [inv['id']],
      );
      rem = _round2(rem - applied);
    }

    final newBal = _round2(pending - amt);
    final now = DateTime.now().toIso8601String();
    final receiptNo = 'RCP-${DateTime.now().millisecondsSinceEpoch}';

    await db.update('customers', {'balance': newBal}, where: 'id = ?', whereArgs: [widget.customerId]);
    final payId = await db.insert('payments', {
      'receipt_no': receiptNo,
      'customer_id': widget.customerId,
      'amount': amt,
      'mode': res['mode'].toString(),
      'note': res['note'].toString(),
      'old_balance': pending,
      'new_balance': newBal,
      'created_at': now,
    });
    await db.insert('ledger_entries', {
      'customer_id': widget.customerId,
      'entry_type': 'PAYMENT',
      'ref_id': payId,
      'debit': 0,
      'credit': amt,
      'note': 'Receipt $receiptNo (${res['mode']})',
      'created_at': now,
    });

    await _load();
    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptPreviewScreen(paymentId: payId)));
  }

  @override
  Widget build(BuildContext context) {
    final c = _customer;
    final creditTotal = _credits.fold<double>(0, (s, e) => _round2(s + _toDouble(e['credit'])));
    final debitTotal = _debits.fold<double>(0, (s, e) => _round2(s + _toDouble(e['debit'])));

    return Scaffold(
      appBar: AppBar(title: Text(c == null ? 'Ledger' : '${c['name']} Ledger')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _jamaDialog,
        icon: const Icon(Icons.add),
        label: const Text('Jama Karein'),
      ),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                ListTile(
                  tileColor: Colors.white,
                  title: Text('Area: ${(c['area'] ?? '').toString().isEmpty ? 'Unassigned' : c['area']}  •  ${c['phone'] ?? ''}'),
                  trailing: Text('Pending: ₹${_toDouble(c['balance']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFB71C1C))),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: _LedgerSide(title: 'CREDIT / JAMA', total: creditTotal, rows: _credits, field: 'credit', color: const Color(0xFF1B5E20)),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: _LedgerSide(title: 'DEBIT / NAAM', total: debitTotal, rows: _debits, field: 'debit', color: const Color(0xFFB71C1C)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _LedgerSide extends StatelessWidget {
  final String title;
  final double total;
  final RowList rows;
  final String field;
  final Color color;
  const _LedgerSide({required this.title, required this.total, required this.rows, required this.field, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
              Text('₹${total.toStringAsFixed(0)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return ListTile(
                dense: true,
                title: Text('₹${_toDouble(r[field]).toStringAsFixed(2)}'),
                subtitle: Text('${_shortDate(r['created_at'])} • ${r['note'] ?? ''}'),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------- MULTI-ITEM LINE BUILDER (SHARED BY D.O. & BILL) ----------------
class _LineDraft {
  int itemId;
  String itemName;
  String baseUnit;
  String packLabel;
  double packSize;
  double rateBase;
  double? packRate;
  String soldUnit;
  double qty;
  double rate;
  bool updateMaster;

  _LineDraft({
    required this.itemId,
    required this.itemName,
    required this.baseUnit,
    required this.packLabel,
    required this.packSize,
    required this.rateBase,
    required this.packRate,
    required this.soldUnit,
    required this.qty,
    required this.rate,
    this.updateMaster = false,
  });

  double get qtyBase => (soldUnit == 'PACK' && packSize > 0) ? _round2(qty * packSize) : _round2(qty);
  double get lineTotal => _round2(qty * rate);
}

// ---------------- NEW D.O. (MULTI-ITEM + EDITABLE RATE) ----------------
class NewDoScreen extends StatefulWidget {
  const NewDoScreen({super.key});

  @override
  State<NewDoScreen> createState() => _NewDoScreenState();
}

class _NewDoScreenState extends State<NewDoScreen> {
  int? _customerId;
  RowList _customers = [];
  RowList _items = [];
  final List<_LineDraft> _lines = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final c = await db.query('customers', orderBy: 'name ASC');
    final it = await db.query('items', orderBy: 'name ASC');
    if (!mounted) return;
    setState(() {
      _customers = c;
      _items = it;
      _customerId = c.isNotEmpty ? _toInt(c.first['id']) : null;
      if (_lines.isEmpty && it.isNotEmpty) _addLineFromItem(it.first);
    });
  }

  void _addLineFromItem(RowMap it) {
    final pSize = _toDouble(it['pack_size']);
    final rBase = _toDouble(it['rate_per_base']);
    final pRate = it['pack_rate'] == null ? null : _toDouble(it['pack_rate']);
    final usePack = pSize > 0;
    setState(() {
      _lines.add(_LineDraft(
        itemId: _toInt(it['id']),
        itemName: it['name'].toString(),
        baseUnit: it['base_unit'].toString(),
        packLabel: it['pack_label'].toString(),
        packSize: pSize,
        rateBase: rBase,
        packRate: pRate,
        soldUnit: usePack ? 'PACK' : 'BASE',
        qty: 1,
        rate: usePack ? (pRate ?? _round2(rBase * pSize)) : rBase,
      ));
    });
  }

  Future<void> _saveDo() async {
    if (_customerId == null || _lines.isEmpty) return;
    final db = await AppDatabase.instance.db;
    final total = _round2(_lines.fold<double>(0, (s, l) => s + l.lineTotal));
    final now = DateTime.now().toIso8601String();
    final doNo = 'DO-${DateTime.now().millisecondsSinceEpoch}';

    final doId = await db.insert('delivery_orders', {
      'do_no': doNo,
      'customer_id': _customerId,
      'status': 'PENDING',
      'billed': 0,
      'total_amount': total,
      'created_at': now,
    });

    for (final l in _lines) {
      await db.insert('delivery_order_items', {
        'do_id': doId,
        'item_id': l.itemId,
        'item_name': l.itemName,
        'sold_unit': l.soldUnit == 'PACK' ? l.packLabel : l.baseUnit,
        'entered_qty': l.qty,
        'pack_size_snapshot': l.soldUnit == 'PACK' ? l.packSize : 0,
        'qty_base': l.qtyBase,
        'rate_snapshot': l.rate,
        'line_total': l.lineTotal,
      });

      final curRows = await db.query('items', where: 'id = ?', whereArgs: [l.itemId]);
      final curStock = curRows.isNotEmpty ? _toDouble(curRows.first['stock_base']) : 0.0;
      final updateMap = <String, Object?>{'stock_base': _round2(curStock - l.qtyBase)};
      if (l.updateMaster) {
        if (l.soldUnit == 'PACK' && l.packSize > 0) {
          updateMap['pack_rate'] = l.rate;
        } else {
          updateMap['rate_per_base'] = l.rate;
        }
      }
      await db.update('items', updateMap, where: 'id = ?', whereArgs: [l.itemId]);
      await db.insert('stock_movements', {
        'item_id': l.itemId,
        'movement_type': 'DO',
        'delta_base': -l.qtyBase,
        'note': doNo,
        'created_at': now,
      });
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$doNo saved (₹${total.toStringAsFixed(2)})')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final total = _round2(_lines.fold<double>(0, (s, l) => s + l.lineTotal));
    return Scaffold(
      appBar: AppBar(
        title: const Text('New D.O.'),
        actions: [
          if (_items.isNotEmpty)
            IconButton(icon: const Icon(Icons.add), onPressed: () => _addLineFromItem(_items.first)),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: DropdownButtonFormField<int>(
              value: _customerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: _customers.map((c) => DropdownMenuItem<int>(value: _toInt(c['id']), child: Text('${c['name']}'))).toList(),
              onChanged: (v) => setState(() => _customerId = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _lines.length,
              itemBuilder: (_, i) {
                final l = _lines[i];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButton<int>(
                                isExpanded: true,
                                value: l.itemId,
                                items: _items.map((it) => DropdownMenuItem<int>(value: _toInt(it['id']), child: Text('${it['name']}'))).toList(),
                                onChanged: (v) {
                                  if (v == null) return;
                                  final it = _items.firstWhere((e) => _toInt(e['id']) == v);
                                  final pSize = _toDouble(it['pack_size']);
                                  final rBase = _toDouble(it['rate_per_base']);
                                  final pRate = it['pack_rate'] == null ? null : _toDouble(it['pack_rate']);
                                  setState(() {
                                    l.itemId = v;
                                    l.itemName = it['name'].toString();
                                    l.baseUnit = it['base_unit'].toString();
                                    l.packLabel = it['pack_label'].toString();
                                    l.packSize = pSize;
                                    l.rateBase = rBase;
                                    l.packRate = pRate;
                                    l.soldUnit = pSize > 0 ? 'PACK' : 'BASE';
                                    l.rate = pSize > 0 ? (pRate ?? _round2(rBase * pSize)) : rBase;
                                  });
                                },
                              ),
                            ),
                            IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _lines.removeAt(i))),
                          ],
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                initialValue: l.qty.toString(),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(labelText: 'Qty'),
                                onChanged: (v) => setState(() => l.qty = double.tryParse(v) ?? 0),
                              ),
                            ),
                            const SizedBox(width: 8),
                            DropdownButton<String>(
                              value: l.soldUnit,
                              items: [
                                if (l.packSize > 0) DropdownMenuItem(value: 'PACK', child: Text(l.packLabel)),
                                DropdownMenuItem(value: 'BASE', child: Text(l.baseUnit)),
                              ],
                              onChanged: (v) => setState(() {
                                l.soldUnit = v ?? 'BASE';
                                l.rate = l.soldUnit == 'PACK' ? (l.packRate ?? _round2(l.rateBase * l.packSize)) : l.rateBase;
                              }),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('${l.itemId}-${l.soldUnit}-${l.rate}'),
                                initialValue: l.rate.toStringAsFixed(2),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(labelText: 'Rate (₹)'),
                                onChanged: (v) => setState(() => l.rate = double.tryParse(v) ?? 0),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Checkbox(value: l.updateMaster, onChanged: (v) => setState(() => l.updateMaster = v ?? false)),
                                const Text('Update Master Rate', style: TextStyle(fontSize: 12)),
                              ],
                            ),
                            Text('₹${l.lineTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(onPressed: _saveDo, child: Text('Save D.O. (₹${total.toStringAsFixed(2)})')),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- CREATE BILL (INV) (MULTI-ITEM + EDITABLE RATE) ----------------
class CreateBillScreen extends StatefulWidget {
  const CreateBillScreen({super.key});

  @override
  State<CreateBillScreen> createState() => _CreateBillScreenState();
}

class _CreateBillScreenState extends State<CreateBillScreen> {
  int? _customerId;
  RowList _customers = [];
  RowList _items = [];
  final List<_LineDraft> _lines = [];
  final _paidCtrl = TextEditingController(text: '0');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final c = await db.query('customers', orderBy: 'name ASC');
    final it = await db.query('items', orderBy: 'name ASC');
    if (!mounted) return;
    setState(() {
      _customers = c;
      _items = it;
      _customerId = c.isNotEmpty ? _toInt(c.first['id']) : null;
      if (_lines.isEmpty && it.isNotEmpty) {
        final first = it.first;
        final pSize = _toDouble(first['pack_size']);
        final rBase = _toDouble(first['rate_per_base']);
        final pRate = first['pack_rate'] == null ? null : _toDouble(first['pack_rate']);
        _lines.add(_LineDraft(
          itemId: _toInt(first['id']),
          itemName: first['name'].toString(),
          baseUnit: first['base_unit'].toString(),
          packLabel: first['pack_label'].toString(),
          packSize: pSize,
          rateBase: rBase,
          packRate: pRate,
          soldUnit: pSize > 0 ? 'PACK' : 'BASE',
          qty: 1,
          rate: pSize > 0 ? (pRate ?? _round2(rBase * pSize)) : rBase,
        ));
      }
    });
  }

  Future<void> _saveBill() async {
    if (_customerId == null || _lines.isEmpty) return;
    final total = _round2(_lines.fold<double>(0, (s, l) => s + l.lineTotal));
    if (total <= 0) return;
    final paid = _round2(double.tryParse(_paidCtrl.text.trim()) ?? 0).clamp(0, total).toDouble();
    final pending = _round2(total - paid);
    final now = DateTime.now().toIso8601String();
    final invNo = 'INV-${DateTime.now().millisecondsSinceEpoch}';

    final db = await AppDatabase.instance.db;
    final invId = await db.insert('invoices', {
      'invoice_no': invNo,
      'customer_id': _customerId,
      'source': 'DIRECT',
      'total_amount': total,
      'paid_amount': paid,
      'pending_amount': pending,
      'created_at': now,
    });

    for (final l in _lines) {
      await db.insert('invoice_items', {
        'invoice_id': invId,
        'item_id': l.itemId,
        'item_name': l.itemName,
        'sold_unit': l.soldUnit == 'PACK' ? l.packLabel : l.baseUnit,
        'entered_qty': l.qty,
        'pack_size_snapshot': l.soldUnit == 'PACK' ? l.packSize : 0,
        'qty_base': l.qtyBase,
        'rate_snapshot': l.rate,
        'line_total': l.lineTotal,
      });
      final curRows = await db.query('items', where: 'id = ?', whereArgs: [l.itemId]);
      final curStock = curRows.isNotEmpty ? _toDouble(curRows.first['stock_base']) : 0.0;
      await db.update('items', {'stock_base': _round2(curStock - l.qtyBase)}, where: 'id = ?', whereArgs: [l.itemId]);
    }

    final cRows = await db.query('customers', where: 'id = ?', whereArgs: [_customerId]);
    final bal = cRows.isNotEmpty ? _toDouble(cRows.first['balance']) : 0.0;
    await db.update('customers', {'balance': _round2(bal + pending)}, where: 'id = ?', whereArgs: [_customerId]);
    await db.insert('ledger_entries', {
      'customer_id': _customerId,
      'entry_type': 'INVOICE',
      'ref_id': invId,
      'debit': total,
      'credit': paid,
      'note': invNo,
      'created_at': now,
    });

    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => InvoiceCopyScreen(invoiceId: invId)));
  }

  @override
  Widget build(BuildContext context) {
    final total = _round2(_lines.fold<double>(0, (s, l) => s + l.lineTotal));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Bill (INV)'),
        actions: [
          if (_items.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.add),
              onPressed: () {
                final it = _items.first;
                final pSize = _toDouble(it['pack_size']);
                final rBase = _toDouble(it['rate_per_base']);
                final pRate = it['pack_rate'] == null ? null : _toDouble(it['pack_rate']);
                setState(() => _lines.add(_LineDraft(
                      itemId: _toInt(it['id']),
                      itemName: it['name'].toString(),
                      baseUnit: it['base_unit'].toString(),
                      packLabel: it['pack_label'].toString(),
                      packSize: pSize,
                      rateBase: rBase,
                      packRate: pRate,
                      soldUnit: pSize > 0 ? 'PACK' : 'BASE',
                      qty: 1,
                      rate: pSize > 0 ? (pRate ?? _round2(rBase * pSize)) : rBase,
                    )));
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: DropdownButtonFormField<int>(
              value: _customerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: _customers.map((c) => DropdownMenuItem<int>(value: _toInt(c['id']), child: Text('${c['name']}'))).toList(),
              onChanged: (v) => setState(() => _customerId = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _lines.length,
              itemBuilder: (_, i) {
                final l = _lines[i];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(l.itemName, style: const TextStyle(fontWeight: FontWeight.w600))),
                            IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _lines.removeAt(i))),
                          ],
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                initialValue: l.qty.toString(),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(labelText: 'Qty'),
                                onChanged: (v) => setState(() => l.qty = double.tryParse(v) ?? 0),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                initialValue: l.rate.toStringAsFixed(2),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(labelText: 'Rate (₹)'),
                                onChanged: (v) => setState(() => l.rate = double.tryParse(v) ?? 0),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text('₹${l.lineTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(controller: _paidCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Cash Paid Now (₹)')),
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, height: 48, child: ElevatedButton(onPressed: _saveBill, child: Text('Save Bill (₹${total.toStringAsFixed(2)})'))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- WEEKLY DO -> BILL (STRICT CUSTOMER LOCK) ----------------
class WeeklyDoToBillScreen extends StatefulWidget {
  const WeeklyDoToBillScreen({super.key});

  @override
  State<WeeklyDoToBillScreen> createState() => _WeeklyDoToBillScreenState();
}

class _WeeklyDoToBillScreenState extends State<WeeklyDoToBillScreen> {
  Map<int, List<RowMap>> _byCustomer = {};
  Map<int, String> _names = {};
  final Set<int> _selectedCustomers = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.rawQuery('''
      SELECT d.*, c.name AS customer_name
      FROM delivery_orders d
      JOIN customers c ON c.id = d.customer_id
      WHERE d.billed = 0 AND d.status != 'CANCELLED'
      ORDER BY d.id ASC
    ''');
    final map = <int, List<RowMap>>{};
    final names = <int, String>{};
    for (final r in rows) {
      final cid = _toInt(r['customer_id']);
      map.putIfAbsent(cid, () => []).add(r);
      names[cid] = r['customer_name'].toString();
    }
    if (!mounted) return;
    setState(() {
      _byCustomer = map;
      _names = names;
      _selectedCustomers
        ..clear()
        ..addAll(map.keys);
    });
  }

  Future<void> _mergeSelected() async {
    if (_selectedCustomers.isEmpty) return;
    final db = await AppDatabase.instance.db;
    final now = DateTime.now().toIso8601String();

    for (final cid in _selectedCustomers) {
      final dos = _byCustomer[cid] ?? [];
      if (dos.isEmpty) continue;
      final total = _round2(dos.fold<double>(0, (s, d) => s + _toDouble(d['total_amount'])));
      final invNo = 'WK-${DateTime.now().millisecondsSinceEpoch}-$cid';

      final invId = await db.insert('invoices', {
        'invoice_no': invNo,
        'customer_id': cid,
        'source': 'WEEKLY_DO',
        'total_amount': total,
        'paid_amount': 0,
        'pending_amount': total,
        'created_at': now,
      });

      for (final d in dos) {
        final doId = _toInt(d['id']);
        final doItems = await db.query('delivery_order_items', where: 'do_id = ?', whereArgs: [doId]);
        for (final di in doItems) {
          await db.insert('invoice_items', {
            'invoice_id': invId,
            'item_id': di['item_id'],
            'item_name': di['item_name'],
            'sold_unit': di['sold_unit'],
            'entered_qty': di['entered_qty'],
            'pack_size_snapshot': di['pack_size_snapshot'],
            'qty_base': di['qty_base'],
            'rate_snapshot': di['rate_snapshot'],
            'line_total': di['line_total'],
          });
        }
        await db.update('delivery_orders', {'billed': 1, 'status': 'BILLED'}, where: 'id = ?', whereArgs: [doId]);
      }

      final cRows = await db.query('customers', where: 'id = ?', whereArgs: [cid]);
      final bal = cRows.isNotEmpty ? _toDouble(cRows.first['balance']) : 0.0;
      await db.update('customers', {'balance': _round2(bal + total)}, where: 'id = ?', whereArgs: [cid]);
      await db.insert('ledger_entries', {
        'customer_id': cid,
        'entry_type': 'INVOICE',
        'ref_id': invId,
        'debit': total,
        'credit': 0,
        'note': 'Weekly DO $invNo',
        'created_at': now,
      });
    }

    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Selected customer D.O.s merged into bills')));
  }

  @override
  Widget build(BuildContext context) {
    final cids = _byCustomer.keys.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly DO -> Bill')),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: cids.length,
              itemBuilder: (_, i) {
                final cid = cids[i];
                final dos = _byCustomer[cid]!;
                final sum = _round2(dos.fold<double>(0, (s, d) => s + _toDouble(d['total_amount'])));
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: CheckboxListTile(
                    value: _selectedCustomers.contains(cid),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _selectedCustomers.add(cid);
                      } else {
                        _selectedCustomers.remove(cid);
                      }
                    }),
                    title: Text('${_names[cid]} (${dos.length} D.O.)'),
                    subtitle: Text(dos.map((d) => '${d['do_no']}: ₹${_toDouble(d['total_amount']).toStringAsFixed(0)}').join(', ')),
                    secondary: Text('₹${sum.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(onPressed: cids.isEmpty ? null : _mergeSelected, child: const Text('Merge Selected Customers')),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- REGISTERS (D.O. & INVOICE LISTS + CANCELLED TOGGLE) ----------------
class RegistersScreen extends StatefulWidget {
  const RegistersScreen({super.key});

  @override
  State<RegistersScreen> createState() => _RegistersScreenState();
}

class _RegistersScreenState extends State<RegistersScreen> {
  int _tab = 0;
  bool _showCancelled = true;
  RowList _dos = [];
  RowList _invs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final whereDo = _showCancelled ? '' : "WHERE d.status != 'CANCELLED'";
    final dos = await db.rawQuery('SELECT d.*, c.name AS customer_name FROM delivery_orders d JOIN customers c ON c.id = d.customer_id $whereDo ORDER BY d.id DESC');
    final invs = await db.rawQuery('SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id = i.customer_id ORDER BY i.id DESC');
    if (mounted) {
      setState(() {
        _dos = dos;
        _invs = invs;
      });
    }
  }

  Future<void> _cancelDo(RowMap d) async {
    if (d['status'] == 'CANCELLED' || _toInt(d['billed']) == 1) return;
    final db = await AppDatabase.instance.db;
    final doId = _toInt(d['id']);
    final items = await db.query('delivery_order_items', where: 'do_id = ?', whereArgs: [doId]);
    for (final it in items) {
      final itemId = _toInt(it['item_id']);
      final curRows = await db.query('items', where: 'id = ?', whereArgs: [itemId]);
      final curStock = curRows.isNotEmpty ? _toDouble(curRows.first['stock_base']) : 0.0;
      await db.update('items', {'stock_base': _round2(curStock + _toDouble(it['qty_base']))}, where: 'id = ?', whereArgs: [itemId]);
    }
    await db.update('delivery_orders', {'status': 'CANCELLED'}, where: 'id = ?', whereArgs: [doId]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _tab == 0 ? _dos : _invs;
    return Scaffold(
      appBar: AppBar(title: const Text('D.O. & Bill Registers')),
      body: Column(
        children: [
          Row(
            children: [
              Expanded(child: ChoiceChip(label: const Text('D.O. Register'), selected: _tab == 0, onSelected: (_) => setState(() => _tab = 0))),
              Expanded(child: ChoiceChip(label: const Text('Bill Register'), selected: _tab == 1, onSelected: (_) => setState(() => _tab = 1))),
              if (_tab == 0)
                Checkbox(
                  value: _showCancelled,
                  onChanged: (v) {
                    setState(() => _showCancelled = v ?? true);
                    _load();
                  },
                ),
            ],
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final r = list[i];
                final isCancelled = _tab == 0 && r['status'] == 'CANCELLED';
                return Opacity(
                  opacity: isCancelled ? 0.5 : 1.0,
                  child: ListTile(
                    title: Text(_tab == 0 ? '${r['do_no']} • ${r['customer_name']}' : '${r['invoice_no']} • ${r['customer_name']}'),
                    subtitle: Text(_tab == 0 ? 'Status: ${r['status']} • ${_shortDate(r['created_at'])}' : 'Pending: ₹${_toDouble(r['pending_amount']).toStringAsFixed(2)}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('₹${_toDouble(r[_tab == 0 ? 'total_amount' : 'total_amount']).toStringAsFixed(2)}'),
                        if (_tab == 0 && r['status'] == 'PENDING' && _toInt(r['billed']) == 0)
                          IconButton(icon: const Icon(Icons.cancel_outlined), onPressed: () => _cancelDo(r)),
                      ],
                    ),
                    onTap: () {
                      if (_tab == 1) {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceCopyScreen(invoiceId: _toInt(r['id']))));
                      }
                    },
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

// ---------------- INVOICE COPY + WHATSAPP PDF SHARE ----------------
class InvoiceCopyScreen extends StatefulWidget {
  final int invoiceId;
  const InvoiceCopyScreen({super.key, required this.invoiceId});

  @override
  State<InvoiceCopyScreen> createState() => _InvoiceCopyScreenState();
}

class _InvoiceCopyScreenState extends State<InvoiceCopyScreen> {
  RowMap? _inv;
  RowList _items = [];
  RowMap? _shop;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.rawQuery('''
      SELECT i.*, c.name AS customer_name, c.area
      FROM invoices i JOIN customers c ON c.id = i.customer_id
      WHERE i.id = ?
    ''', [widget.invoiceId]);
    final items = await db.query('invoice_items', where: 'invoice_id = ?', whereArgs: [widget.invoiceId]);
    final shops = await db.query('shop_profile', where: 'id = 1');
    if (mounted) {
      setState(() {
        _inv = rows.isNotEmpty ? rows.first : null;
        _items = items;
        _shop = shops.isNotEmpty ? shops.first : null;
      });
    }
  }

  Future<Uint8List> _buildPdf() async {
    final inv = _inv!;
    final shop = _shop ?? {};
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('${shop['shop_name'] ?? 'Kirana Khata'}', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
            pw.Text('${shop['address'] ?? ''} | ${shop['phone'] ?? ''}'),
            pw.Divider(),
            pw.Text('Invoice: ${inv['invoice_no']}  |  Date: ${_shortDate(inv['created_at'])}'),
            pw.Text('Customer: ${inv['customer_name']} (${inv['area'] ?? ''})'),
            pw.SizedBox(height: 10),
            ..._items.map((it) => pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('${it['item_name']} (${it['entered_qty']} ${it['sold_unit']} @ Rs.${_toDouble(it['rate_snapshot']).toStringAsFixed(2)})'),
                    pw.Text('Rs. ${_toDouble(it['line_total']).toStringAsFixed(2)}'),
                  ],
                )),
            pw.Divider(),
            pw.Text('Total: Rs. ${_toDouble(inv['total_amount']).toStringAsFixed(2)} | Paid: Rs. ${_toDouble(inv['paid_amount']).toStringAsFixed(2)} | Pending: Rs. ${_toDouble(inv['pending_amount']).toStringAsFixed(2)}'),
          ],
        ),
      ),
    );
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final inv = _inv;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Invoice Copy'),
        actions: [
          if (inv != null)
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: () async {
                final bytes = await _buildPdf();
                await Printing.sharePdf(bytes: bytes, filename: '${inv['invoice_no']}.pdf');
              },
            ),
        ],
      ),
      body: inv == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_shop?['shop_name'] ?? 'Kirana Khata'}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        Text('${inv['invoice_no']} • ${_shortDate(inv['created_at'])}'),
                        Text('Customer: ${inv['customer_name']}'),
                        const Divider(),
                        ..._items.map((it) => ListTile(
                              dense: true,
                              title: Text('${it['item_name']}'),
                              subtitle: Text('${it['entered_qty']} ${it['sold_unit']} × ₹${_toDouble(it['rate_snapshot']).toStringAsFixed(2)}'),
                              trailing: Text('₹${_toDouble(it['line_total']).toStringAsFixed(2)}'),
                            )),
                        const Divider(),
                        Text('Total: ₹${_toDouble(inv['total_amount']).toStringAsFixed(2)}'),
                        Text('Paid: ₹${_toDouble(inv['paid_amount']).toStringAsFixed(2)}'),
                        Text('Pending: ₹${_toDouble(inv['pending_amount']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFB71C1C))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

// ---------------- PAYMENT RECEIPT (DIGITS + WORDS + SIGNATURE) ----------------
class ReceiptPreviewScreen extends StatefulWidget {
  final int paymentId;
  const ReceiptPreviewScreen({super.key, required this.paymentId});

  @override
  State<ReceiptPreviewScreen> createState() => _ReceiptPreviewScreenState();
}

class _ReceiptPreviewScreenState extends State<ReceiptPreviewScreen> {
  RowMap? _payment;
  RowMap? _shop;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.rawQuery('''
      SELECT p.*, c.name AS customer_name
      FROM payments p JOIN customers c ON c.id = p.customer_id
      WHERE p.id = ?
    ''', [widget.paymentId]);
    final shops = await db.query('shop_profile', where: 'id = 1');
    if (mounted) {
      setState(() {
        _payment = rows.isNotEmpty ? rows.first : null;
        _shop = shops.isNotEmpty ? shops.first : null;
      });
    }
  }

  Future<Uint8List> _buildReceiptPdf() async {
    final p = _payment!;
    final shop = _shop ?? {};
    final strokes = _decodeStrokes((shop['signature_json'] ?? '[]').toString());
    final amt = _toDouble(p['amount']);

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('${shop['shop_name'] ?? 'Kirana Khata'} - RECEIPT', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.Divider(),
            pw.Text('Receipt No: ${p['receipt_no']}'),
            pw.Text('Date: ${_shortDate(p['created_at'])}'),
            pw.Text('Customer: ${p['customer_name']}'),
            pw.SizedBox(height: 8),
            pw.Text('Amount: Rs. ${amt.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Text('In Words: ${_amountInWords(amt)}'),
            pw.SizedBox(height: 24),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Column(
                children: [
                  pw.Container(
                    width: 140,
                    height: 45,
                    decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey)),
                    child: strokes.isEmpty ? pw.Center(child: pw.Text('Auth. Sign')) : pw.Center(child: pw.Text('Signed: ${shop['owner_name'] ?? ''}')),
                  ),
                  pw.Text('Authorized Signature'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final p = _payment;
    final strokes = _decodeStrokes((_shop?['signature_json'] ?? '[]').toString());
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment Receipt'),
        actions: [
          if (p != null)
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: () async {
                final bytes = await _buildReceiptPdf();
                await Printing.sharePdf(bytes: bytes, filename: '${p['receipt_no']}.pdf');
              },
            ),
        ],
      ),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('RECEIPT ${p['receipt_no']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      Text('Date: ${_shortDate(p['created_at'])}'),
                      Text('Customer: ${p['customer_name']}'),
                      const Divider(),
                      Text('Amount: ₹${_toDouble(p['amount']).toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      Text('In Words: ${_amountInWords(_toDouble(p['amount']))}'),
                      const Spacer(),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          children: [
                            Container(
                              width: 160,
                              height: 60,
                              decoration: BoxDecoration(border: Border.all(color: Colors.black26)),
                              child: CustomPaint(painter: _SignaturePainter(strokes: strokes)),
                            ),
                            const Text('Authorized Signature', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

// ---------------- AREA PENDING A4 PDF (3-COLUMN GRID + AS-ON DATE) ----------------
class AreaPendingScreen extends StatefulWidget {
  const AreaPendingScreen({super.key});

  @override
  State<AreaPendingScreen> createState() => _AreaPendingScreenState();
}

class _AreaPendingScreenState extends State<AreaPendingScreen> {
  String _selectedArea = 'ALL';
  List<String> _areas = ['ALL'];
  DateTime _asOnDate = DateTime.now();
  bool _showZeroSample = false;
  List> _cards = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final areaRows = await db.rawQuery("SELECT DISTINCT TRIM(area) AS area FROM customers WHERE TRIM(area) != '' ORDER BY area ASC");
    final areas = ['ALL', ...areaRows.map((r) => r['area'].toString())];
    if (!areas.contains(_selectedArea)) _selectedArea = 'ALL';

    final custs = _selectedArea == 'ALL'
        ? await db.query('customers', orderBy: 'name ASC')
        : await db.query('customers', where: 'area = ?', whereArgs: [_selectedArea], orderBy: 'name ASC');

    final endIso = DateTime(_asOnDate.year, _asOnDate.month, _asOnDate.day, 23, 59, 59).toIso8601String();
    final built = >[];

    for (final c in custs) {
      final cid = _toInt(c['id']);
      final invs = await db.query(
        'invoices',
        where: 'customer_id = ? AND pending_amount > 0 AND created_at <= ?',
        whereArgs: [cid, endIso],
        orderBy: 'created_at ASC, id ASC',
      );
      final sum = _round2(invs.fold<double>(0, (s, r) => s + _toDouble(r['pending_amount'])));
      final bal = sum > 0 ? sum : _toDouble(c['balance']);
      if (bal <= 0 && !_showZeroSample) continue;
      built.add({
        'name': c['name'].toString(),
        'total': bal,
        'bills': invs
            .map((r) => '${_toDouble(r['pending_amount']).toStringAsFixed(0)} - ${_shortDate(r['created_at'])}')
            .toList(),
      });
    }

    if (built.isEmpty && _showZeroSample) {
      built.add({'name': 'SAMPLE CUSTOMER (0 BAL)', 'total': 0.0, 'bills': <String>[]});
    }

    if (mounted) {
      setState(() {
        _areas = areas;
        _cards = built;
      });
    }
  }

  Future<Uint8List> _buildA4Pdf() async {
    final total = _round2(_cards.fold<double>(0, (s, c) => s + _toDouble(c['total'])));
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('AREA: $_selectedArea', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14)),
              pw.Text('AS ON: ${_fmtDate(_asOnDate)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14)),
              pw.Text('TOTAL: Rs. ${total.toStringAsFixed(0)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14)),
            ],
          ),
          pw.Divider(),
          pw.Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _cards.map((c) {
              final bills = (c['bills'] as List<String>);
              return pw.Container(
                width: 165,
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey600)),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(c['name'].toString().toUpperCase(), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                    pw.Text('TOTAL PENDING - ${_toDouble(c['total']).toStringAsFixed(0)}', style: const pw.TextStyle(fontSize: 9)),
                    pw.SizedBox(height: 4),
                    for (int i = 0; i < bills.length; i++)
                      pw.Text('${i + 1}. ${bills[i]}', style: const pw.TextStyle(fontSize: 8.5)),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final total = _round2(_cards.fold<double>(0, (s, c) => s + _toDouble(c['total'])));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Area Pending A4'),
        actions: [
          IconButton(
            icon: const Icon(Icons.date_range),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _asOnDate,
                firstDate: DateTime(2020),
                lastDate: DateTime(2035),
              );
              if (d != null) {
                setState(() => _asOnDate = d);
                _load();
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () async {
              final bytes = await _buildA4Pdf();
              await Printing.sharePdf(bytes: bytes, filename: 'area_pending_${_fmtDate(_asOnDate)}.pdf');
            },
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: _areas
                  .map((a) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(a == 'ALL' ? 'All Areas' : a),
                          selected: _selectedArea == a,
                          onSelected: (_) {
                            setState(() => _selectedArea = a);
                            _load();
                          },
                        ),
                      ))
                  .toList(),
            ),
          ),
          ListTile(
            title: Text('Area: $_selectedArea  |  As On: ${_fmtDate(_asOnDate)}'),
            trailing: Text('₹${total.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          Row(
            children: [
              Checkbox(
                value: _showZeroSample,
                onChanged: (v) {
                  setState(() => _showZeroSample = v ?? false);
                  _load();
                },
              ),
              const Text('Show Zero-Balance / Sample Row'),
            ],
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 0.72,
              ),
              itemCount: _cards.length,
              itemBuilder: (_, i) {
                final c = _cards[i];
                final bills = (c['bills'] as List<String>);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c['name'].toString().toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                        Text('TOTAL - ${_toDouble(c['total']).toStringAsFixed(0)}', style: const TextStyle(fontSize: 9)),
                        const Divider(height: 6),
                        ...List.generate(bills.length, (idx) => Text('${idx + 1}. ${bills[idx]}', style: const TextStyle(fontSize: 8.5))),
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

// ---------------- HELPERS ----------------
double _toDouble(Object? v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0;
int _toInt(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0);
double _round2(double v) => double.parse(v.toStringAsFixed(2));

String _fmtDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _shortDate(Object? iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  return d == null ? '' : _fmtDate(d);
}

String _encodeStrokes(StrokeList strokes) => jsonEncode(
      strokes.map((s) => s.map((o) => [o.dx, o.dy]).toList()).toList(),
    );

StrokeList _decodeStrokes(String raw) {
  try {
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((s) => (s as List<dynamic>).map((p) => Offset(_toDouble((p as List)[0]), _toDouble(p[1]))).toList())
        .toList();
  } catch (_) {
    return [];
  }
}

String _amountInWords(double amt) {
  final rupees = amt.floor();
  return 'Rupees $rupees Only';
}
