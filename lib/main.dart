import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img_pkg;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import 'db/app_database.dart';

typedef RowMap = Map<String, Object?>;
typedef RowList = List<RowMap>;
typedef Stroke = List<Offset>;
typedef StrokeList = List<Stroke>;
typedef BillLines = List<String>;
typedef PendingCard = Map<String, Object>;
typedef CardList = List<PendingCard>;

const Color _kForest = Color(0xFF1B5E20);
const Color _kForestDark = Color(0xFF103A14);
const Color _kGold = Color(0xFFF9E04B);
const Color _kSurface = Color(0xFFF3F6F3);
const Color _kBorder = Color(0xFFD8E3D9);
const Color _kDebitRed = Color(0xFFB71C1C);
const Color _kPaper = Color(0xFFFFFFFF);

// Offline HMAC-SHA256 license secret (keep consistent with tools/license_key_gen.dart)
const String _kLicenseSecret = 'KK_LABHAM_TENDUKHEDA_2026_SECRET_V1';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDatabase.instance.db;
  await _cleanupTempExports();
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
        colorScheme: ColorScheme.fromSeed(seedColor: _kForest, primary: _kForest),
        scaffoldBackgroundColor: _kSurface,
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: _kForest,
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: _kBorder),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFFAFDF9),
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _kBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _kBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _kForest, width: 1.5),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: _kForest,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ),
      ),
      home: const StartupGate(),
    );
  }
}

// ============================================================================
// OFFLINE ACTIVATION / PERMISSION GATE
// ============================================================================

String _computeActivationKey(String requestCode) {
  final clean = requestCode.trim().toUpperCase();
  final mac = Hmac(sha256, utf8.encode(_kLicenseSecret));
  final digest = mac.convert(utf8.encode(clean)).bytes;
  final h1 = digest.sublist(0, 4).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  final h2 = digest.sublist(4, 8).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  return 'ACT-$h1-$h2';
}

Future<String> _getOrCreateDeviceCode(DatabaseExecutor db) async {
  final rows = await db.query('app_license', where: 'id = 1');
  if (rows.isNotEmpty && (rows.first['device_code'] ?? '').toString().isNotEmpty) {
    return rows.first['device_code'].toString();
  }
  final rng = Random.secure();
  final parts = List.generate(3, (_) {
    final n = rng.nextInt(0xFFFF);
    return n.toHex4();
  });
  final code = 'KK-${parts.join('-')}';
  await db.insert(
    'app_license',
    {
      'id': 1,
      'device_code': code,
      'activation_key': '',
      'activated': 0,
      'activated_at': '',
    },
    conflictAlgorithm: ConflictAlgorithm.ignore,
  );
  return code;
}

extension _Hex4 on int {
  String toHex4() => (this & 0xFFFF).toRadixString(16).padLeft(4, '0').toUpperCase();
}

class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool _loading = true;
  bool _activated = false;
  bool _hasShop = false;
  String _deviceCode = '';

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final db = await AppDatabase.instance.db;
    final code = await _getOrCreateDeviceCode(db);
    final lic = await db.query('app_license', where: 'id = 1');
    final isAct = lic.isNotEmpty &&
        _toInt(lic.first['activated']) == 1 &&
        _computeActivationKey(code) == (lic.first['activation_key'] ?? '').toString().trim().toUpperCase();

    final rows = await db.query('shop_profile', where: 'id = 1');
    final ok = rows.isNotEmpty && (rows.first['shop_name'] ?? '').toString().trim().isNotEmpty;
    if (mounted) {
      setState(() {
        _deviceCode = code;
        _activated = isAct;
        _hasShop = ok;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!_activated) {
      return ActivationLockScreen(
        deviceCode: _deviceCode,
        onActivated: _check,
      );
    }
    if (!_hasShop) {
      return ShopSetupScreen(
        isFirstLaunch: true,
        onSaved: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeDashboardScreen())),
      );
    }
    return const HomeDashboardScreen();
  }
}

class ActivationLockScreen extends StatefulWidget {
  final String deviceCode;
  final VoidCallback onActivated;
  const ActivationLockScreen({super.key, required this.deviceCode, required this.onActivated});

  @override
  State<ActivationLockScreen> createState() => _ActivationLockScreenState();
}

class _ActivationLockScreenState extends State<ActivationLockScreen> {
  final _keyCtrl = TextEditingController();
  String? _error;

  Future<void> _verify() async {
    final entered = _keyCtrl.text.trim().toUpperCase();
    final expected = _computeActivationKey(widget.deviceCode);
    if (entered != expected) {
      setState(() => _error = 'Invalid Activation Key. Owner se request code ke against key lein.');
      return;
    }
    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      await txn.insert(
        'app_license',
        {
          'id': 1,
          'device_code': widget.deviceCode,
          'activation_key': entered,
          'activated': 1,
          'activated_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    widget.onActivated();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kirana Khata Activation')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_kForestDark, _kForest]),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('PERMISSION REQUIRED', style: TextStyle(color: _kGold, fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 6),
                const Text('Bina owner permission ke app unlock nahi hogi. Request Code WhatsApp par bhejein.', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
                  child: SelectableText(widget.deviceCode, style: const TextStyle(color: _kGold, fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _keyCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Activation Key (ACT-XXXX-XXXX)'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: const TextStyle(color: _kDebitRed, fontSize: 12.5)),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _verify,
                      icon: const Icon(Icons.lock_open),
                      label: const Text('Activate App'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async => Share.share('Kirana Khata Request Code: ${widget.deviceCode}'),
                      icon: const Icon(Icons.share),
                      label: const Text('Share Request Code'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// SESSION HELPERS (APRIL - MARCH)
// ============================================================================

String _sessionForDate(DateTime d) {
  final startYear = d.month >= 4 ? d.year : d.year - 1;
  final endShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
  return '$startYear-$endShort';
}

// ============================================================================
// SHOP SETUP & SIGNATURE (WITH COMPRESSED GALLERY UPLOAD)
// ============================================================================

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
  Stroke _current = [];
  String _sigBase64 = '';
  String _activeSession = '2026-27';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.query('shop_profile', where: 'id = 1');
    if (rows.isEmpty || !mounted) return;
    final r = rows.first;
    _shopCtrl.text = (r['shop_name'] ?? '').toString();
    _ownerCtrl.text = (r['owner_name'] ?? '').toString();
    _phoneCtrl.text = (r['phone'] ?? '').toString();
    _addrCtrl.text = (r['address'] ?? '').toString();
    _gstCtrl.text = (r['gst_no'] ?? '').toString();
    setState(() {
      _strokes = _decodeStrokes((r['signature_json'] ?? '[]').toString());
      _sigBase64 = (r['signature_image_base64'] ?? '').toString();
      _activeSession = (r['active_session'] ?? _sessionForDate(DateTime.now())).toString();
    });
  }

  Future<void> _browseSignature() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 600, imageQuality: 75);
    if (picked == null) return;
    final raw = await File(picked.path).readAsBytes();
    final decoded = img_pkg.decodeImage(raw);
    final compressed = decoded != null
        ? Uint8List.fromList(img_pkg.encodeJpg(
            decoded.width > 480 ? img_pkg.copyResize(decoded, width: 480) : decoded,
            quality: 72,
          ))
        : raw;
    if (mounted) setState(() => _sigBase64 = base64Encode(compressed));
  }

  Future<void> _save() async {
    if (_shopCtrl.text.trim().isEmpty) return;
    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      await txn.insert(
        'shop_profile',
        {
          'id': 1,
          'shop_name': _shopCtrl.text.trim(),
          'owner_name': _ownerCtrl.text.trim(),
          'phone': _phoneCtrl.text.trim(),
          'address': _addrCtrl.text.trim(),
          'gst_no': _gstCtrl.text.trim(),
          'signature_json': _encodeStrokes(_strokes),
          'signature_image_base64': _sigBase64,
          'active_session': _activeSession,
          'updated_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    if (widget.onSaved != null) {
      widget.onSaved!();
    } else if (mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.isFirstLaunch ? 'Owner & Shop Setup' : 'Shop Settings')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_kForestDark, _kForest]),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('KIRANA KHATA', style: TextStyle(color: _kGold, fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 4),
                Text('Active Session: $_activeSession (Apr–Mar) • Auto-print on vouchers.', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  TextField(controller: _shopCtrl, decoration: const InputDecoration(labelText: 'Shop Name *')),
                  const SizedBox(height: 10),
                  TextField(controller: _ownerCtrl, decoration: const InputDecoration(labelText: 'Owner Name')),
                  const SizedBox(height: 10),
                  TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile / WhatsApp')),
                  const SizedBox(height: 10),
                  TextField(controller: _addrCtrl, decoration: const InputDecoration(labelText: 'Address / City')),
                  const SizedBox(height: 10),
                  TextField(controller: _gstCtrl, decoration: const InputDecoration(labelText: 'Tagline / GST No.')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: ['2025-26', '2026-27', '2027-28'].contains(_activeSession) ? _activeSession : '2026-27',
                    decoration: const InputDecoration(labelText: 'Financial Session (Apr–Mar)'),
                    items: const [
                      DropdownMenuItem(value: '2025-26', child: Text('2025-26 (01 Apr 2025 – 31 Mar 2026)')),
                      DropdownMenuItem(value: '2026-27', child: Text('2026-27 (01 Apr 2026 – 31 Mar 2027)')),
                      DropdownMenuItem(value: '2027-28', child: Text('2027-28 (01 Apr 2027 – 31 Mar 2028)')),
                    ],
                    onChanged: (v) => setState(() => _activeSession = v ?? '2026-27'),
                  ),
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
                      const Text('Owner Digital Signature', style: TextStyle(fontWeight: FontWeight.w700, color: _kForest)),
                      Row(children: [
                        TextButton.icon(icon: const Icon(Icons.upload_file, size: 18), label: const Text('Browse'), onPressed: _browseSignature),
                        TextButton(onPressed: () => setState(() { _strokes = []; _sigBase64 = ''; }), child: const Text('Clear')),
                      ]),
                    ],
                  ),
                  Container(
                    height: 120,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAFDF9),
                      border: Border.all(color: _kBorder),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: GestureDetector(
                      onPanStart: (d) => setState(() => _current = [d.localPosition]),
                      onPanUpdate: (d) => setState(() => _current.add(d.localPosition)),
                      onPanEnd: (_) => setState(() {
                        if (_current.isNotEmpty) {
                          _strokes.add(Stroke.from(_current));
                          _current = [];
                        }
                      }),
                      child: _buildSafeSignatureWidget(_sigBase64, _current.isEmpty ? _strokes : [..._strokes, _current]),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(height: 50, child: ElevatedButton(onPressed: _save, child: const Text('Save & Continue'))),
        ],
      ),
    );
  }
}

Widget _buildSafeSignatureWidget(String base64Str, StrokeList strokes) {
  final bytes = _tryDecodeBase64(base64Str);
  if (bytes != null && bytes.isNotEmpty) {
    return Image.memory(bytes, fit: BoxFit.contain, errorBuilder: (_, __, ___) => CustomPaint(painter: _SigPainter(strokes)));
  }
  return CustomPaint(painter: _SigPainter(strokes));
}

class _SigPainter extends CustomPainter {
  final StrokeList strokes;
  _SigPainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = _kForestDark
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final s in strokes) {
      if (s.length < 2) continue;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (int i = 1; i < s.length; i++) {
        path.lineTo(s[i].dx, s[i].dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SigPainter oldDelegate) => true;
}

// ============================================================================
// SERIAL NUMBERS & SEARCH PICKERS
// ============================================================================

Future<void> _showSerialSettingsDialog(BuildContext context) async {
  final db = await AppDatabase.instance.db;
  final rows = await db.query('serial_counters');
  final map = <String, RowMap>{for (final r in rows) r['doc_type'].toString(): r};

  final doPrefix = TextEditingController(text: (map['DO']?['prefix'] ?? 'DO-').toString());
  final doNext = TextEditingController(text: (map['DO']?['next_number'] ?? 1).toString());
  final invPrefix = TextEditingController(text: (map['INV']?['prefix'] ?? 'INV-').toString());
  final invNext = TextEditingController(text: (map['INV']?['next_number'] ?? 1).toString());
  final rcpPrefix = TextEditingController(text: (map['RCP']?['prefix'] ?? 'RCP-').toString());
  final rcpNext = TextEditingController(text: (map['RCP']?['next_number'] ?? 1).toString());

  if (!context.mounted) return;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Serial Number Sequence'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _serialRow('D.O.', doPrefix, doNext),
            const SizedBox(height: 8),
            _serialRow('Invoice', invPrefix, invNext),
            const SizedBox(height: 8),
            _serialRow('Receipt', rcpPrefix, rcpNext),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
      ],
    ),
  );
  if (saved != true) return;

  await db.transaction((txn) async {
    await txn.insert('serial_counters', {'doc_type': 'DO', 'prefix': doPrefix.text.trim(), 'next_number': _toInt(doNext.text.trim()).clamp(1, 999999999)}, conflictAlgorithm: ConflictAlgorithm.replace);
    await txn.insert('serial_counters', {'doc_type': 'INV', 'prefix': invPrefix.text.trim(), 'next_number': _toInt(invNext.text.trim()).clamp(1, 999999999)}, conflictAlgorithm: ConflictAlgorithm.replace);
    await txn.insert('serial_counters', {'doc_type': 'RCP', 'prefix': rcpPrefix.text.trim(), 'next_number': _toInt(rcpNext.text.trim()).clamp(1, 999999999)}, conflictAlgorithm: ConflictAlgorithm.replace);
  });
}

Widget _serialRow(String label, TextEditingController pCtrl, TextEditingController nCtrl) {
  return Row(
    children: [
      SizedBox(width: 60, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
      Expanded(child: TextField(controller: pCtrl, decoration: const InputDecoration(labelText: 'Prefix'))),
      const SizedBox(width: 8),
      SizedBox(width: 82, child: TextField(controller: nCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Next #'))),
    ],
  );
}

Future<RowMap?> _pickCustomer(BuildContext context, RowList customers) async {
  return showModalBottomSheet<RowMap>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _SearchPickerSheet(
      title: 'Select Customer',
      rows: customers,
      labelOf: (r) => '${r['name']} (${(r['area'] ?? '').toString().isEmpty ? 'No Area' : r['area']})',
      subOf: (r) => 'Bal: ₹${_toDouble(r['balance']).toStringAsFixed(2)} • ${r['phone'] ?? ''}',
    ),
  );
}

Future<RowMap?> _pickItem(BuildContext context, RowList items) async {
  return showModalBottomSheet<RowMap>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _SearchPickerSheet(
      title: 'Select Item',
      rows: items,
      labelOf: (r) => '${r['name']} • ₹${_toDouble(r['rate_per_base']).toStringAsFixed(2)}/${r['base_unit']}',
      subOf: (r) => 'Stock: ${_toDouble(r['stock_base']).toStringAsFixed(2)} ${r['base_unit']} (${r['pack_label']} ${_toDouble(r['pack_size']).toStringAsFixed(0)})',
    ),
  );
}

class _SearchPickerSheet extends StatefulWidget {
  final String title;
  final RowList rows;
  final String Function(RowMap) labelOf;
  final String Function(RowMap) subOf;

  const _SearchPickerSheet({required this.title, required this.rows, required this.labelOf, required this.subOf});

  @override
  State<_SearchPickerSheet> createState() => _SearchPickerSheetState();
}

class _SearchPickerSheetState extends State<_SearchPickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.rows.where((r) => '${widget.labelOf(r)} ${widget.subOf(r)}'.toLowerCase().contains(_q.toLowerCase())).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            ListTile(title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.bold, color: _kForest))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search by name / area...'),
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final r = filtered[i];
                  return ListTile(
                    title: Text(widget.labelOf(r)),
                    subtitle: Text(widget.subOf(r)),
                    onTap: () => Navigator.pop(context, r),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// ATOMIC FIFO LEDGER RECALCULATION
// ============================================================================

Future<void> _recalculateCustomerLedgerTxn(DatabaseExecutor exec, int customerId) async {
  final cRows = await exec.query('customers', where: 'id = ?', whereArgs: [customerId]);
  if (cRows.isEmpty) return;

  final openRows = await exec.query(
    'ledger_entries',
    where: "customer_id = ? AND entry_type = 'OPENING'",
    whereArgs: [customerId],
  );
  double opening = 0.0;
  for (final r in openRows) {
    opening = _round2(opening + _toDouble(r['debit']) - _toDouble(r['credit']));
  }

  final invs = await exec.query('invoices', where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'created_at ASC, id ASC');
  final pays = await exec.query('payments', where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'created_at ASC, id ASC');

  await exec.delete('ledger_entries', where: "customer_id = ? AND entry_type = 'OPENING_SETTLE'", whereArgs: [customerId]);
  for (final inv in invs) {
    final invId = _toInt(inv['id']);
    await exec.delete('payment_allocations', where: 'invoice_id = ?', whereArgs: [invId]);
    await exec.update(
      'invoices',
      {'paid_amount': 0.0, 'pending_amount': _round2(_toDouble(inv['total_amount']))},
      where: 'id = ?',
      whereArgs: [invId],
    );
  }

  double runningBal = opening;
  double openPending = opening > 0 ? opening : 0.0;
  final invState = <int, double>{
    for (final inv in invs) _toInt(inv['id']): _round2(_toDouble(inv['total_amount'])),
  };
  final invPaid = <int, double>{
    for (final inv in invs) _toInt(inv['id']): 0.0,
  };

  final now = DateTime.now().toIso8601String();
  for (final pay in pays) {
    final payId = _toInt(pay['id']);
    final amt = _round2(_toDouble(pay['amount']));
    final oldBal = runningBal;
    runningBal = _round2(runningBal - amt);
    await exec.update('payments', {'old_balance': oldBal, 'new_balance': runningBal}, where: 'id = ?', whereArgs: [payId]);

    double rem = amt;
    // FIFO Step 1: Clear Opening / Carry-Forward debit first (capped strictly to openPending)
    if (opening > 0 && openPending > 0) {
      final appliedOpen = rem >= openPending ? openPending : rem;
      openPending = _round2(openPending - appliedOpen);
      rem = _round2(rem - appliedOpen);
      if (appliedOpen > 0) {
        await exec.insert('ledger_entries', {
          'customer_id': customerId,
          'entry_type': 'OPENING_SETTLE',
          'ref_id': payId,
          'debit': 0,
          'credit': appliedOpen,
          'note': 'FIFO Settled Opening by ${(pay['receipt_no'] ?? 'RCP').toString()}',
          'session_label': (pay['session_label'] ?? _sessionForDate(DateTime.now())).toString(),
          'created_at': (pay['created_at'] ?? now).toString(),
        });
      }
    }
    // FIFO Step 2: Clear invoices in chronological order
    for (final inv in invs) {
      if (rem <= 0) break;
      final invId = _toInt(inv['id']);
      final p = invState[invId] ?? 0.0;
      if (p <= 0) continue;
      final applied = rem >= p ? p : rem;
      invState[invId] = _round2(p - applied);
      invPaid[invId] = _round2((invPaid[invId] ?? 0.0) + applied);
      rem = _round2(rem - applied);
      await exec.insert('payment_allocations', {
        'payment_id': payId,
        'invoice_id': invId,
        'allocated_amount': applied,
        'created_at': (pay['created_at'] ?? now).toString(),
      });
    }
  }

  double totalDebit = opening;
  for (final inv in invs) {
    final invId = _toInt(inv['id']);
    final pending = invState[invId] ?? 0.0;
    final paid = invPaid[invId] ?? 0.0;
    totalDebit = _round2(totalDebit + _toDouble(inv['total_amount']));
    await exec.update(
      'invoices',
      {'paid_amount': paid, 'pending_amount': pending},
      where: 'id = ?',
      whereArgs: [invId],
    );
  }
  final totalPaid = pays.fold<double>(0.0, (s, p) => _round2(s + _toDouble(p['amount'])));
  final finalBal = _round2(totalDebit - totalPaid);
  await exec.update('customers', {'balance': finalBal}, where: 'id = ?', whereArgs: [customerId]);
}

// ============================================================================
// HOME DASHBOARD
// ============================================================================

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  double _pending = 0;
  int _doCount = 0;
  String _shopName = 'Kirana Khata';
  String _activeSession = '2026-27';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final db = await AppDatabase.instance.db;
    final s = await db.query('shop_profile', where: 'id = 1');
    final p = await db.rawQuery('SELECT COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0) AS t FROM customers');
    final d = await db.rawQuery("SELECT COUNT(*) AS c FROM delivery_orders WHERE billed = 0 AND status != 'CANCELLED'");
    if (!mounted) return;
    setState(() {
      if (s.isNotEmpty) {
        final sn = (s.first['shop_name'] ?? '').toString().trim();
        if (sn.isNotEmpty) _shopName = sn;
        _activeSession = (s.first['active_session'] ?? _sessionForDate(DateTime.now())).toString();
      }
      _pending = _round2(_toDouble(p.first['t']));
      _doCount = _toInt(d.first['c']);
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
        title: Text('$_shopName ($_activeSession)'),
        actions: [
          IconButton(icon: const Icon(Icons.backup), tooltip: 'Backup & Session Archive', onPressed: () => _open(const BackupSessionScreen())),
          IconButton(icon: const Icon(Icons.format_list_numbered), tooltip: 'Serial No.', onPressed: () => _showSerialSettingsDialog(context)),
          IconButton(icon: const Icon(Icons.settings), tooltip: 'Shop Settings', onPressed: () => _open(const ShopSetupScreen())),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_kForestDark, _kForest]),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Expanded(child: _HeroStat('Total Pending', '₹${_pending.toStringAsFixed(2)}', _kGold)),
                  Container(width: 1, height: 42, color: Colors.white24),
                  Expanded(child: _HeroStat('Pending D.O.', '$_doCount Orders', Colors.white)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.12,
              children: [
                _Tile(Icons.receipt_long, 'Create Bill (INV)', () => _open(const DocBuilderScreen(docType: 'INV'))),
                _Tile(Icons.local_shipping, 'New D.O.', () => _open(const DocBuilderScreen(docType: 'DO'))),
                _Tile(Icons.call_merge, 'Weekly DO -> Bill', () => _open(const WeeklyDoToBillScreen())),
                _Tile(Icons.folder_copy, 'D.O., Bill & Receipt\nRegister', () => _open(const RegistersScreen())),
                _Tile(Icons.account_balance_wallet, 'Customer Ledger', () => _open(const CustomerLedgerScreen())),
                _Tile(Icons.inventory_2, 'Items & Stock', () => _open(const ItemsStockScreen())),
                _Tile(Icons.picture_as_pdf, 'Area Pending A4', () => _open(const AreaPendingScreen())),
                _Tile(Icons.history_edu, 'Session Archive &\nBackup', () => _open(const BackupSessionScreen())),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  final String label, val;
  final Color color;
  const _HeroStat(this.label, this.val, this.color);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 4),
            Text(val, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.bold)),
          ],
        ),
      );
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Tile(this.icon, this.label, this.onTap);

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFEAF3EB), borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 28, color: _kForest),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ),
            ],
          ),
        ),
      );
}

// ============================================================================
// ITEMS & STOCK (WITH ATOMIC TRANSACTIONS & LOW-STOCK INDICATOR)
// ============================================================================

class ItemsStockScreen extends StatefulWidget {
  const ItemsStockScreen({super.key});

  @override
  State<ItemsStockScreen> createState() => _ItemsStockScreenState();
}

class _ItemsStockScreenState extends State<ItemsStockScreen> {
  final _name = TextEditingController();
  final _base = TextEditingController(text: 'kg');
  final _packLabel = TextEditingController(text: 'Bori');
  final _packSize = TextEditingController(text: '30');
  final _rate = TextEditingController();
  final _packRate = TextEditingController();
  final _open = TextEditingController();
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
    if (_name.text.trim().isEmpty) return;
    final pSize = _round2(double.tryParse(_packSize.text.trim()) ?? 0);
    final rate = _round2(double.tryParse(_rate.text.trim()) ?? 0);
    final pRateRaw = double.tryParse(_packRate.text.trim());
    final pRate = (pRateRaw != null && pRateRaw > 0) ? _round2(pRateRaw) : null;
    final openVal = _round2(double.tryParse(_open.text.trim()) ?? 0);
    final stockBase = (_openMode == 'PACK' && pSize > 0) ? _round2(openVal * pSize) : openVal;

    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      final id = await txn.insert('items', {
        'name': _name.text.trim(),
        'base_unit': _base.text.trim().isEmpty ? 'kg' : _base.text.trim(),
        'pack_label': _packLabel.text.trim().isEmpty ? 'Bori' : _packLabel.text.trim(),
        'pack_size': pSize,
        'rate_per_base': rate,
        'pack_rate': pRate,
        'stock_base': stockBase,
        'created_at': DateTime.now().toIso8601String(),
      });
      await txn.insert('stock_movements', {'item_id': id, 'movement_type': 'OPENING', 'delta_base': stockBase, 'note': 'Opening Stock', 'created_at': DateTime.now().toIso8601String()});
    });
    _name.clear();
    _rate.clear();
    _packRate.clear();
    _open.clear();
    await _load();
  }

  Future<void> _bulkStockDialog(RowMap item, bool isAdd) async {
    final qtyCtrl = TextEditingController(text: '10');
    final pSize = _toDouble(item['pack_size']);
    String mode = pSize > 0 ? 'PACK' : 'BASE';
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('${isAdd ? 'Add Purchase' : 'Deduct Stock'}: ${item['name']}'),
          content: Row(
            children: [
              Expanded(child: TextField(controller: qtyCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Qty'))),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: mode,
                items: [
                  if (pSize > 0) DropdownMenuItem(value: 'PACK', child: Text('${item['pack_label']}')),
                  DropdownMenuItem(value: 'BASE', child: Text('${item['base_unit']}')),
                ],
                onChanged: (v) => setS(() => mode = v ?? 'BASE'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(isAdd ? 'Add Stock' : 'Deduct')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final entered = _round2(double.tryParse(qtyCtrl.text.trim()) ?? 0);
    if (entered <= 0) return;
    final deltaBase = (mode == 'PACK' && pSize > 0) ? _round2(entered * pSize) : entered;
    final signedDelta = isAdd ? deltaBase : -deltaBase;

    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      final cur = await txn.query('items', where: 'id = ?', whereArgs: [item['id']]);
      final stock = cur.isNotEmpty ? _toDouble(cur.first['stock_base']) : _toDouble(item['stock_base']);
      final next = _round2(stock + signedDelta);
      await txn.update('items', {'stock_base': next}, where: 'id = ?', whereArgs: [item['id']]);
      await txn.insert('stock_movements', {'item_id': _toInt(item['id']), 'movement_type': isAdd ? 'PURCHASE' : 'ADJUST', 'delta_base': signedDelta, 'note': 'Bulk $entered $mode', 'created_at': DateTime.now().toIso8601String()});
    });
    await _load();
  }

  Future<void> _editItemDialog(RowMap item) async {
    final itemId = _toInt(item['id']);
    final nameCtrl = TextEditingController(text: (item['name'] ?? '').toString());
    final baseCtrl = TextEditingController(text: (item['base_unit'] ?? 'kg').toString());
    final packLabelCtrl = TextEditingController(text: (item['pack_label'] ?? 'Bori').toString());
    final packSizeCtrl = TextEditingController(text: _toDouble(item['pack_size']).toStringAsFixed(0));
    final rateCtrl = TextEditingController(text: _toDouble(item['rate_per_base']).toStringAsFixed(2));
    final packRateCtrl = TextEditingController(text: item['pack_rate'] == null ? '' : _toDouble(item['pack_rate']).toStringAsFixed(2));

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Edit Item: ${item['name']}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Item Name *')),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: baseCtrl, decoration: const InputDecoration(labelText: 'Base Unit'))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: packLabelCtrl, decoration: const InputDecoration(labelText: 'Pack Label'))),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: packSizeCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '1 Pack = ?'))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: rateCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Rate / Base (₹)'))),
              ]),
              const SizedBox(height: 8),
              TextField(controller: packRateCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Pack Rate (Opt ₹)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Update')),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;

    final pSize = _round2(double.tryParse(packSizeCtrl.text.trim()) ?? 0);
    final rate = _round2(double.tryParse(rateCtrl.text.trim()) ?? 0);
    final pRateRaw = double.tryParse(packRateCtrl.text.trim());
    final pRate = (pRateRaw != null && pRateRaw > 0) ? _round2(pRateRaw) : null;

    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      await txn.update(
        'items',
        {
          'name': nameCtrl.text.trim(),
          'base_unit': baseCtrl.text.trim().isEmpty ? 'kg' : baseCtrl.text.trim(),
          'pack_label': packLabelCtrl.text.trim().isEmpty ? 'Bori' : packLabelCtrl.text.trim(),
          'pack_size': pSize,
          'rate_per_base': rate,
          'pack_rate': pRate,
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
    });
    await _load();
  }

  Future<void> _deleteItem(RowMap item) async {
    final itemId = _toInt(item['id']);
    final db = await AppDatabase.instance.db;
    final invRef = await db.rawQuery('SELECT COUNT(*) AS c FROM invoice_items WHERE item_id = ?', [itemId]);
    final doRef = await db.rawQuery('SELECT COUNT(*) AS c FROM delivery_order_items WHERE item_id = ?', [itemId]);
    final refCount = _toInt(invRef.first['c']) + _toInt(doRef.first['c']);

    if (!mounted) return;
    if (refCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Delete blocked: ${item['name']} $refCount bill/D.O. entries mein use ho chuka hai.')),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Delete ${item['name']}?'),
        content: const Text('Ye item aur uske stock movements permanent delete ho jayenge.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _kDebitRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    await db.transaction((txn) async {
      await txn.delete('stock_movements', where: 'item_id = ?', whereArgs: [itemId]);
      await txn.delete('items', where: 'id = ?', whereArgs: [itemId]);
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final pSize = double.tryParse(_packSize.text.trim()) ?? 0;
    final rate = double.tryParse(_rate.text.trim()) ?? 0;
    final estPack = double.tryParse(_packRate.text.trim()) ?? (rate * pSize);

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
                    TextField(controller: _name, decoration: const InputDecoration(labelText: 'Item Name (Atta, Rice, Sugar)')),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: TextField(controller: _base, decoration: const InputDecoration(labelText: 'Base Unit'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: _packLabel, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Pack Label'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: _packSize, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '1 Pack = ?'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: TextField(controller: _rate, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Rate / Base (₹)'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: _packRate, onChanged: (_) => setState(() {}), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Pack Rate (Opt ₹)'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: TextField(controller: _open, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Opening Stock'))),
                      const SizedBox(width: 8),
                      DropdownButton<String>(
                        value: _openMode,
                        items: [
                          DropdownMenuItem(value: 'PACK', child: Text(_packLabel.text.trim().isEmpty ? 'Pack' : _packLabel.text.trim())),
                          DropdownMenuItem(value: 'BASE', child: Text(_base.text.trim().isEmpty ? 'Base' : _base.text.trim())),
                        ],
                        onChanged: (v) => setState(() => _openMode = v ?? 'PACK'),
                      ),
                    ]),
                    if (pSize > 0)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text('1 ${_packLabel.text.trim()} = ${pSize.toStringAsFixed(0)} ${_base.text.trim()} | Est Pack: ₹${estPack.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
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
                final size = _toDouble(it['pack_size']);
                final stock = _toDouble(it['stock_base']);
                final packs = size > 0 ? (stock / size).floor() : 0;
                final rem = size > 0 ? _round2(stock - packs * size) : stock;
                final isLow = stock <= (size > 0 ? size * 2 : 10);
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: ListTile(
                    title: Row(children: [
                      Expanded(child: Text('${it['name']} • ₹${_toDouble(it['rate_per_base']).toStringAsFixed(2)}/${it['base_unit']}')),
                      if (isLow)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(6)),
                          child: const Text('LOW', style: TextStyle(color: _kDebitRed, fontSize: 10, fontWeight: FontWeight.bold)),
                        ),
                    ]),
                    subtitle: Text(size > 0 ? '${stock.toStringAsFixed(2)} ${it['base_unit']} ($packs ${it['pack_label']} + ${rem.toStringAsFixed(2)})' : '${stock.toStringAsFixed(2)} ${it['base_unit']}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(icon: const Icon(Icons.add_box_outlined, color: _kForest), tooltip: 'Add Stock', onPressed: () => _bulkStockDialog(it, true)),
                      IconButton(icon: const Icon(Icons.indeterminate_check_box_outlined, color: _kDebitRed), tooltip: 'Deduct Stock', onPressed: () => _bulkStockDialog(it, false)),
                      IconButton(icon: const Icon(Icons.edit_outlined, color: _kForest), tooltip: 'Edit Item', onPressed: () => _editItemDialog(it)),
                      IconButton(icon: const Icon(Icons.delete_outline, color: _kDebitRed), tooltip: 'Delete Item', onPressed: () => _deleteItem(it)),
                    ]),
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

// ============================================================================
// DOC BUILDER (D.O. & INVOICE WITH BACK-DATE & ATOMIC TRANSACTION)
// ============================================================================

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
  late final TextEditingController qtyCtrl;
  late final TextEditingController rateCtrl;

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
  }) {
    qtyCtrl = TextEditingController(text: qty.toString());
    rateCtrl = TextEditingController(text: rate.toStringAsFixed(2));
  }

  void dispose() {
    qtyCtrl.dispose();
    rateCtrl.dispose();
  }

  double get qtyBase => (soldUnit == 'PACK' && packSize > 0) ? _round2(qty * packSize) : _round2(qty);
  double get lineTotal => _round2(qty * rate);
}

class DocBuilderScreen extends StatefulWidget {
  final String docType;
  final int? editDocId;
  const DocBuilderScreen({super.key, required this.docType, this.editDocId});

  @override
  State<DocBuilderScreen> createState() => _DocBuilderScreenState();
}

class _DocBuilderScreenState extends State<DocBuilderScreen> {
  RowMap? _customer;
  RowList _customers = [];
  RowList _items = [];
  final List<_LineDraft> _lines = [];
  final _paidCtrl = TextEditingController(text: '0');
  String _existingDocNo = '';
  String _existingCreatedAt = '';
  DateTime _docDate = DateTime.now();
  bool _loading = true;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _paidCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final c = await db.query('customers', orderBy: 'name ASC');
    final it = await db.query('items', orderBy: 'name ASC');

    if (widget.editDocId != null) {
      final isDo = widget.docType == 'DO';
      final rows = await db.query(isDo ? 'delivery_orders' : 'invoices', where: 'id = ?', whereArgs: [widget.editDocId]);
      if (rows.isNotEmpty) {
        final d = rows.first;
        _existingDocNo = (isDo ? d['do_no'] : d['invoice_no']).toString();
        _existingCreatedAt = (d['created_at'] ?? DateTime.now().toIso8601String()).toString();
        final parsed = DateTime.tryParse(_existingCreatedAt);
        if (parsed != null) _docDate = parsed;
        final cid = _toInt(d['customer_id']);
        for (final cr in c) {
          if (_toInt(cr['id']) == cid) {
            _customer = cr;
            break;
          }
        }
        if (!isDo) {
          _paidCtrl.text = _toDouble(d['paid_amount']).toStringAsFixed(2);
        }
        final itemRows = await db.query(isDo ? 'delivery_order_items' : 'invoice_items', where: isDo ? 'do_id = ?' : 'invoice_id = ?', whereArgs: [widget.editDocId]);
        for (final ir in itemRows) {
          final itemId = _toInt(ir['item_id']);
          RowMap? master;
          for (final mi in it) {
            if (_toInt(mi['id']) == itemId) {
              master = mi;
              break;
            }
          }
          final pSize = _toDouble(ir['pack_size_snapshot']);
          _lines.add(_LineDraft(
            itemId: itemId,
            itemName: (ir['item_name'] ?? '').toString(),
            baseUnit: (master?['base_unit'] ?? 'kg').toString(),
            packLabel: (master?['pack_label'] ?? 'Bori').toString(),
            packSize: pSize > 0 ? pSize : _toDouble(master?['pack_size']),
            rateBase: _toDouble(master?['rate_per_base']),
            packRate: master?['pack_rate'] == null ? null : _toDouble(master?['pack_rate']),
            soldUnit: pSize > 0 ? 'PACK' : 'BASE',
            qty: _toDouble(ir['entered_qty']),
            rate: _toDouble(ir['rate_snapshot']),
          ));
        }
      }
    }

    if (mounted) {
      setState(() {
        _customers = c;
        _items = it;
        _loading = false;
      });
    }
  }

  Future<void> _addItemRow() async {
    final picked = await _pickItem(context, _items);
    if (picked == null) return;
    final pSize = _toDouble(picked['pack_size']);
    final rBase = _toDouble(picked['rate_per_base']);
    final pRate = picked['pack_rate'] == null ? null : _toDouble(picked['pack_rate']);
    final usePack = pSize > 0;
    setState(() {
      _lines.add(_LineDraft(
        itemId: _toInt(picked['id']),
        itemName: picked['name'].toString(),
        baseUnit: picked['base_unit'].toString(),
        packLabel: picked['pack_label'].toString(),
        packSize: pSize,
        rateBase: rBase,
        packRate: pRate,
        soldUnit: usePack ? 'PACK' : 'BASE',
        qty: 1,
        rate: usePack ? (pRate ?? _round2(rBase * pSize)) : rBase,
      ));
    });
  }

  Future<void> _save() async {
    if (_customer == null || _lines.isEmpty) return;
    final total = _round2(_lines.fold<double>(0, (s, l) => s + l.lineTotal));
    if (total <= 0) return;

    final db = await AppDatabase.instance.db;
    final cid = _toInt(_customer!['id']);
    final docDateTime = DateTime(_docDate.year, _docDate.month, _docDate.day, 12, 0, 0);
    final now = docDateTime.toIso8601String();
    final sessionLabel = _sessionForDate(docDateTime);
    final isEdit = widget.editDocId != null;

    int savedId = 0;
    await db.transaction((txn) async {
      if (widget.docType == 'DO') {
        String doNo;
        if (isEdit) {
          savedId = widget.editDocId!;
          doNo = _existingDocNo;
          final oldItems = await txn.query('delivery_order_items', where: 'do_id = ?', whereArgs: [savedId]);
          for (final oi in oldItems) {
            final oid = _toInt(oi['item_id']);
            final cur = await txn.query('items', where: 'id = ?', whereArgs: [oid]);
            if (cur.isNotEmpty) {
              await txn.update('items', {'stock_base': _round2(_toDouble(cur.first['stock_base']) + _toDouble(oi['qty_base']))}, where: 'id = ?', whereArgs: [oid]);
            }
          }
          await txn.delete('delivery_order_items', where: 'do_id = ?', whereArgs: [savedId]);
          await txn.update('delivery_orders', {'customer_id': cid, 'total_amount': total, 'session_label': sessionLabel, 'created_at': now}, where: 'id = ?', whereArgs: [savedId]);
        } else {
          doNo = await AppDatabase.instance.nextSerial('DO', txn: txn);
          savedId = await txn.insert('delivery_orders', {'do_no': doNo, 'customer_id': cid, 'status': 'PENDING', 'billed': 0, 'total_amount': total, 'session_label': sessionLabel, 'created_at': now});
        }
        for (final l in _lines) {
          await txn.insert('delivery_order_items', {'do_id': savedId, 'item_id': l.itemId, 'item_name': l.itemName, 'sold_unit': l.soldUnit == 'PACK' ? l.packLabel : l.baseUnit, 'entered_qty': l.qty, 'pack_size_snapshot': l.soldUnit == 'PACK' ? l.packSize : 0, 'qty_base': l.qtyBase, 'rate_snapshot': l.rate, 'line_total': l.lineTotal});
          await _applyStockTxn(txn, l, doNo, now);
        }
      } else {
        String invNo;
        int? oldCustomerId;
        if (isEdit) {
          savedId = widget.editDocId!;
          invNo = _existingDocNo;
          final oldInv = await txn.query('invoices', where: 'id = ?', whereArgs: [savedId]);
          if (oldInv.isNotEmpty) oldCustomerId = _toInt(oldInv.first['customer_id']);
          final oldItems = await txn.query('invoice_items', where: 'invoice_id = ?', whereArgs: [savedId]);
          for (final oi in oldItems) {
            final oid = _toInt(oi['item_id']);
            if (oid <= 0) continue;
            final cur = await txn.query('items', where: 'id = ?', whereArgs: [oid]);
            if (cur.isNotEmpty) {
              await txn.update('items', {'stock_base': _round2(_toDouble(cur.first['stock_base']) + _toDouble(oi['qty_base']))}, where: 'id = ?', whereArgs: [oid]);
            }
          }
          await txn.delete('invoice_items', where: 'invoice_id = ?', whereArgs: [savedId]);
          await txn.update('invoices', {'customer_id': cid, 'total_amount': total, 'session_label': sessionLabel, 'created_at': now}, where: 'id = ?', whereArgs: [savedId]);
          await txn.update('ledger_entries', {'customer_id': cid, 'debit': total, 'note': invNo, 'session_label': sessionLabel, 'created_at': now}, where: "entry_type = 'INVOICE' AND ref_id = ?", whereArgs: [savedId]);
        } else {
          invNo = await AppDatabase.instance.nextSerial('INV', txn: txn);
          final paid = _round2(double.tryParse(_paidCtrl.text.trim()) ?? 0).clamp(0, total).toDouble();
          final pending = _round2(total - paid);
          savedId = await txn.insert('invoices', {'invoice_no': invNo, 'customer_id': cid, 'source': 'DIRECT', 'total_amount': total, 'paid_amount': paid, 'pending_amount': pending, 'session_label': sessionLabel, 'created_at': now});
          await txn.insert('ledger_entries', {'customer_id': cid, 'entry_type': 'INVOICE', 'ref_id': savedId, 'debit': total, 'credit': paid, 'note': invNo, 'session_label': sessionLabel, 'created_at': now});
        }
        for (final l in _lines) {
          await txn.insert('invoice_items', {'invoice_id': savedId, 'item_id': l.itemId, 'item_name': l.itemName, 'sold_unit': l.soldUnit == 'PACK' ? l.packLabel : l.baseUnit, 'entered_qty': l.qty, 'pack_size_snapshot': l.soldUnit == 'PACK' ? l.packSize : 0, 'qty_base': l.qtyBase, 'rate_snapshot': l.rate, 'line_total': l.lineTotal});
          await _applyStockTxn(txn, l, invNo, now);
        }
        if (oldCustomerId != null && oldCustomerId != cid) {
          await _recalculateCustomerLedgerTxn(txn, oldCustomerId);
        }
        await _recalculateCustomerLedgerTxn(txn, cid);
      }
    });

    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => DocCopyScreen(docType: widget.docType, docId: savedId)));
  }

  Future<void> _applyStockTxn(Transaction txn, _LineDraft l, String ref, String now) async {
    final cur = await txn.query('items', where: 'id = ?', whereArgs: [l.itemId]);
    final stock = cur.isNotEmpty ? _toDouble(cur.first['stock_base']) : 0.0;
    final upd = <String, Object?>{'stock_base': _round2(stock - l.qtyBase)};
    if (l.updateMaster) {
      if (l.soldUnit == 'PACK' && l.packSize > 0) {
        upd['pack_rate'] = l.rate;
      } else {
        upd['rate_per_base'] = l.rate;
      }
    }
    await txn.update('items', upd, where: 'id = ?', whereArgs: [l.itemId]);
    await txn.insert('stock_movements', {'item_id': l.itemId, 'movement_type': widget.docType, 'delta_base': -l.qtyBase, 'note': ref, 'created_at': now});
  }

  @override
  Widget build(BuildContext context) {
    final total = _round2(_lines.fold<double>(0, (s, l) => s + l.lineTotal));
    final isDo = widget.docType == 'DO';
    final isEdit = widget.editDocId != null;
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Edit $_existingDocNo' : (isDo ? 'New D.O.' : 'Create Bill (INV)')),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: _kGold),
            icon: const Icon(Icons.calendar_today, size: 16),
            label: Text(_fmtDate(_docDate), style: const TextStyle(fontSize: 12)),
            onPressed: () async {
              final picked = await showDatePicker(context: context, initialDate: _docDate, firstDate: DateTime(2020), lastDate: DateTime(2035));
              if (picked != null) setState(() => _docDate = picked);
            },
          ),
          IconButton(icon: const Icon(Icons.add), onPressed: _addItemRow),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.person_search, color: _kForest),
                title: Text(_customer == null ? 'Tap to search & select customer' : '${_customer!['name']}'),
                subtitle: Text(_customer == null ? 'Required' : 'Area: ${_customer!['area'] ?? ''} • Bal: ₹${_toDouble(_customer!['balance']).toStringAsFixed(2)}'),
                onTap: () async {
                  final p = await _pickCustomer(context, _customers);
                  if (p != null) setState(() => _customer = p);
                },
              ),
            ),
          ),
          Expanded(
            child: _lines.isEmpty
                ? Center(child: ElevatedButton.icon(onPressed: _addItemRow, icon: const Icon(Icons.add), label: const Text('Select Item')))
                : ListView.builder(
                    itemCount: _lines.length,
                    itemBuilder: (_, i) {
                      final l = _lines[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              Row(children: [
                                Expanded(child: Text(l.itemName, style: const TextStyle(fontWeight: FontWeight.w700))),
                                IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() { final removed = _lines.removeAt(i); removed.dispose(); })),
                              ]),
                              Row(children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: l.qtyCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: const InputDecoration(labelText: 'Qty'),
                                    onChanged: (v) => setState(() => l.qty = double.tryParse(v.trim()) ?? 0),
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
                                    l.rateCtrl.text = l.rate.toStringAsFixed(2);
                                  }),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: l.rateCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: const InputDecoration(labelText: 'Rate (₹)'),
                                    onChanged: (v) => setState(() => l.rate = double.tryParse(v.trim()) ?? 0),
                                  ),
                                ),
                              ]),
                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                Row(children: [Checkbox(value: l.updateMaster, onChanged: (v) => setState(() => l.updateMaster = v ?? false)), const Text('Update Master Rate', style: TextStyle(fontSize: 12))]),
                                Text('₹${l.lineTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                              ]),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              if (!isDo && !isEdit) TextField(controller: _paidCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Cash Paid Now (₹)')),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, height: 50, child: ElevatedButton(onPressed: _save, child: Text('${isEdit ? 'Update' : 'Save'} ${isDo ? 'D.O.' : 'Bill'} (₹${total.toStringAsFixed(2)})'))),
            ]),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// WEEKLY DO TO BILL (ATOMIC)
// ============================================================================

class WeeklyDoToBillScreen extends StatefulWidget {
  const WeeklyDoToBillScreen({super.key});

  @override
  State<WeeklyDoToBillScreen> createState() => _WeeklyDoToBillScreenState();
}

class _WeeklyDoToBillScreenState extends State<WeeklyDoToBillScreen> {
  Map<int, RowList> _byCust = {};
  Map<int, String> _names = {};
  final Set<int> _selected = {};
  DateTime _mergeDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.rawQuery("SELECT d.*, c.name AS customer_name FROM delivery_orders d JOIN customers c ON c.id = d.customer_id WHERE d.billed = 0 AND d.status != 'CANCELLED' ORDER BY d.id ASC");
    final map = <int, RowList>{};
    final names = <int, String>{};
    for (final r in rows) {
      final cid = _toInt(r['customer_id']);
      map.putIfAbsent(cid, () => []).add(r);
      names[cid] = r['customer_name'].toString();
    }
    if (mounted) {
      setState(() {
        _byCust = map;
        _names = names;
        _selected..clear()..addAll(map.keys);
      });
    }
  }

  Future<void> _merge() async {
    if (_selected.isEmpty) return;
    final db = await AppDatabase.instance.db;
    final dt = DateTime(_mergeDate.year, _mergeDate.month, _mergeDate.day, 12, 0, 0);
    final now = dt.toIso8601String();
    final session = _sessionForDate(dt);

    await db.transaction((txn) async {
      for (final cid in _selected) {
        final dos = _byCust[cid] ?? [];
        if (dos.isEmpty) continue;
        final total = _round2(dos.fold<double>(0, (s, d) => s + _toDouble(d['total_amount'])));
        final invNo = await AppDatabase.instance.nextSerial('INV', txn: txn);
        final invId = await txn.insert('invoices', {'invoice_no': invNo, 'customer_id': cid, 'source': 'WEEKLY_DO', 'total_amount': total, 'paid_amount': 0, 'pending_amount': total, 'session_label': session, 'created_at': now});
        for (final d in dos) {
          final doId = _toInt(d['id']);
          final items = await txn.query('delivery_order_items', where: 'do_id = ?', whereArgs: [doId]);
          for (final it in items) {
            await txn.insert('invoice_items', {'invoice_id': invId, 'item_id': it['item_id'], 'item_name': it['item_name'], 'sold_unit': it['sold_unit'], 'entered_qty': it['entered_qty'], 'pack_size_snapshot': it['pack_size_snapshot'], 'qty_base': it['qty_base'], 'rate_snapshot': it['rate_snapshot'], 'line_total': it['line_total']});
          }
          await txn.update('delivery_orders', {'billed': 1, 'status': 'BILLED'}, where: 'id = ?', whereArgs: [doId]);
        }
        await txn.insert('ledger_entries', {'customer_id': cid, 'entry_type': 'INVOICE', 'ref_id': invId, 'debit': total, 'credit': 0, 'note': invNo, 'session_label': session, 'created_at': now});
        await _recalculateCustomerLedgerTxn(txn, cid);
      }
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cids = _byCust.keys.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Weekly DO -> Bill'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: _kGold),
            icon: const Icon(Icons.calendar_today, size: 16),
            label: Text(_fmtDate(_mergeDate), style: const TextStyle(fontSize: 12)),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _mergeDate, firstDate: DateTime(2020), lastDate: DateTime(2035));
              if (d != null) setState(() => _mergeDate = d);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: cids.length,
              itemBuilder: (_, i) {
                final cid = cids[i];
                final dos = _byCust[cid]!;
                final sum = _round2(dos.fold<double>(0, (s, d) => s + _toDouble(d['total_amount'])));
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: CheckboxListTile(
                    value: _selected.contains(cid),
                    onChanged: (v) => setState(() => v == true ? _selected.add(cid) : _selected.remove(cid)),
                    title: Text('${_names[cid]} (${dos.length} D.O.)'),
                    subtitle: Text(dos.map((d) => '${d['do_no']}: ₹${_toDouble(d['total_amount']).toStringAsFixed(0)}').join(', ')),
                    secondary: Text('₹${sum.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                );
              },
            ),
          ),
          Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: double.infinity, height: 50, child: ElevatedButton(onPressed: cids.isEmpty ? null : _merge, child: const Text('Merge Selected Customers')))),
        ],
      ),
    );
  }
}

// ============================================================================
// REGISTERS (EDIT + DATE PICKER + DELETE/VOID WITH CONFIRMATION)
// ============================================================================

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
  RowList _rcps = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final w = _showCancelled ? '' : "WHERE d.status != 'CANCELLED'";
    final dos = await db.rawQuery('SELECT d.*, c.name AS customer_name FROM delivery_orders d JOIN customers c ON c.id = d.customer_id $w ORDER BY d.id DESC');
    final invs = await db.rawQuery('SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id = i.customer_id ORDER BY i.id DESC');
    final rcps = await db.rawQuery('SELECT p.*, c.name AS customer_name FROM payments p JOIN customers c ON c.id = p.customer_id ORDER BY p.id DESC');
    if (mounted) {
      setState(() {
        _dos = dos;
        _invs = invs;
        _rcps = rcps;
      });
    }
  }

  Future<bool> _confirmDelete(String title, String msg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: Text(msg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _kDebitRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _cancelDo(RowMap d) async {
    if (d['status'] == 'CANCELLED' || _toInt(d['billed']) == 1) return;
    final db = await AppDatabase.instance.db;
    final doId = _toInt(d['id']);
    await db.transaction((txn) async {
      final items = await txn.query('delivery_order_items', where: 'do_id = ?', whereArgs: [doId]);
      for (final it in items) {
        final itemId = _toInt(it['item_id']);
        final cur = await txn.query('items', where: 'id = ?', whereArgs: [itemId]);
        final stock = cur.isNotEmpty ? _toDouble(cur.first['stock_base']) : 0.0;
        await txn.update('items', {'stock_base': _round2(stock + _toDouble(it['qty_base']))}, where: 'id = ?', whereArgs: [itemId]);
      }
      await txn.update('delivery_orders', {'status': 'CANCELLED'}, where: 'id = ?', whereArgs: [doId]);
    });
    await _load();
  }

  Future<void> _deleteInvoice(RowMap inv) async {
    final invId = _toInt(inv['id']);
    final cid = _toInt(inv['customer_id']);
    final ok = await _confirmDelete('Delete ${inv['invoice_no']}?', 'Stock revert hoga aur customer FIFO ledger recalculate hoga.');
    if (!ok) return;
    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      final items = await txn.query('invoice_items', where: 'invoice_id = ?', whereArgs: [invId]);
      for (final it in items) {
        final itemId = _toInt(it['item_id']);
        if (itemId <= 0) continue;
        final cur = await txn.query('items', where: 'id = ?', whereArgs: [itemId]);
        if (cur.isNotEmpty) {
          await txn.update('items', {'stock_base': _round2(_toDouble(cur.first['stock_base']) + _toDouble(it['qty_base']))}, where: 'id = ?', whereArgs: [itemId]);
        }
      }
      await txn.delete('ledger_entries', where: "entry_type = 'INVOICE' AND ref_id = ?", whereArgs: [invId]);
      await txn.delete('invoices', where: 'id = ?', whereArgs: [invId]);
      await _recalculateCustomerLedgerTxn(txn, cid);
    });
    await _load();
  }

  Future<void> _deleteReceipt(RowMap r) async {
    final payId = _toInt(r['id']);
    final cid = _toInt(r['customer_id']);
    final ok = await _confirmDelete('Delete ${r['receipt_no']}?', 'Receipt delete hogi aur customer FIFO ledger recalculate hoga.');
    if (!ok) return;
    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      await txn.delete('payment_allocations', where: 'payment_id = ?', whereArgs: [payId]);
      await txn.delete('ledger_entries', where: "entry_type = 'PAYMENT' AND ref_id = ?", whereArgs: [payId]);
      await txn.delete('payments', where: 'id = ?', whereArgs: [payId]);
      await _recalculateCustomerLedgerTxn(txn, cid);
    });
    await _load();
  }

  Future<void> _editReceipt(RowMap r) async {
    final payId = _toInt(r['id']);
    final cid = _toInt(r['customer_id']);
    final amtCtrl = TextEditingController(text: _toDouble(r['amount']).toStringAsFixed(2));
    String mode = (r['mode'] ?? 'Cash').toString();
    DateTime editDate = DateTime.tryParse((r['created_at'] ?? '').toString()) ?? DateTime.now();

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Edit ${r['receipt_no']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: amtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount (₹)')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: mode,
                items: const [
                  DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
                  DropdownMenuItem(value: 'UPI / Card', child: Text('UPI / Card')),
                  DropdownMenuItem(value: 'Other', child: Text('Other')),
                ],
                onChanged: (v) => setS(() => mode = v ?? 'Cash'),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today, color: _kForest),
                title: Text('Date: ${_fmtDate(editDate)}'),
                onTap: () async {
                  final d = await showDatePicker(context: ctx, initialDate: editDate, firstDate: DateTime(2020), lastDate: DateTime(2035));
                  if (d != null) setS(() => editDate = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Update')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final newAmt = _round2(double.tryParse(amtCtrl.text.trim()) ?? 0);
    if (newAmt <= 0) return;

    final dt = DateTime(editDate.year, editDate.month, editDate.day, 12, 0, 0);
    final iso = dt.toIso8601String();
    final session = _sessionForDate(dt);

    final db = await AppDatabase.instance.db;
    await db.transaction((txn) async {
      await txn.update('payments', {'amount': newAmt, 'mode': mode, 'session_label': session, 'created_at': iso}, where: 'id = ?', whereArgs: [payId]);
      await txn.update('ledger_entries', {'credit': newAmt, 'note': '${r['receipt_no']} ($mode)', 'session_label': session, 'created_at': iso}, where: "entry_type = 'PAYMENT' AND ref_id = ?", whereArgs: [payId]);
      await _recalculateCustomerLedgerTxn(txn, cid);
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _tab == 0 ? _dos : (_tab == 1 ? _invs : _rcps);
    return Scaffold(
      appBar: AppBar(title: const Text('D.O., Bill & Receipt\nRegister')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              Expanded(child: ChoiceChip(label: const Text('D.O.'), selected: _tab == 0, onSelected: (_) => setState(() => _tab = 0))),
              const SizedBox(width: 6),
              Expanded(child: ChoiceChip(label: const Text('Bills'), selected: _tab == 1, onSelected: (_) => setState(() => _tab = 1))),
              const SizedBox(width: 6),
              Expanded(child: ChoiceChip(label: const Text('Receipts'), selected: _tab == 2, onSelected: (_) => setState(() => _tab = 2))),
              if (_tab == 0)
                Checkbox(value: _showCancelled, onChanged: (v) { setState(() => _showCancelled = v ?? true); _load(); }),
            ]),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final r = list[i];
                final cancelled = _tab == 0 && r['status'] == 'CANCELLED';
                final billed = _tab == 0 && _toInt(r['billed']) == 1;
                final title = _tab == 0
                    ? '${r['do_no']} • ${r['customer_name']}'
                    : (_tab == 1 ? '${r['invoice_no']} • ${r['customer_name']}' : '${r['receipt_no']} • ${r['customer_name']}');
                final subtitle = _tab == 0
                    ? '${r['status']} • ${_shortDate(r['created_at'])}'
                    : (_tab == 1 ? 'Pending: ₹${_toDouble(r['pending_amount']).toStringAsFixed(2)} • ${_shortDate(r['created_at'])}' : '${r['mode']} • ${_shortDate(r['created_at'])}');
                final amt = _toDouble(_tab == 2 ? r['amount'] : r['total_amount']);
                return Opacity(
                  opacity: cancelled ? 0.45 : 1.0,
                  child: Card(
                    margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: ListTile(
                      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(subtitle),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('₹${amt.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (billed)
                          const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.lock, size: 16, color: _kForest)),
                        if (_tab == 0 && !cancelled && !billed) ...[
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, color: _kForest),
                            onPressed: () async {
                              await Navigator.push(context, MaterialPageRoute(builder: (_) => DocBuilderScreen(docType: 'DO', editDocId: _toInt(r['id']))));
                              await _load();
                            },
                          ),
                          IconButton(icon: const Icon(Icons.cancel_outlined, color: _kDebitRed), onPressed: () => _cancelDo(r)),
                        ],
                        if (_tab == 1) ...[
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, color: _kForest),
                            onPressed: () async {
                              await Navigator.push(context, MaterialPageRoute(builder: (_) => DocBuilderScreen(docType: 'INV', editDocId: _toInt(r['id']))));
                              await _load();
                            },
                          ),
                          IconButton(icon: const Icon(Icons.delete_outline, color: _kDebitRed), onPressed: () => _deleteInvoice(r)),
                        ],
                        if (_tab == 2) ...[
                          IconButton(icon: const Icon(Icons.edit_outlined, color: _kForest), onPressed: () => _editReceipt(r)),
                          IconButton(icon: const Icon(Icons.delete_outline, color: _kDebitRed), onPressed: () => _deleteReceipt(r)),
                        ],
                      ]),
                      onTap: () {
                        if (_tab == 0) {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => DocCopyScreen(docType: 'DO', docId: _toInt(r['id']))));
                        } else if (_tab == 1) {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => DocCopyScreen(docType: 'INV', docId: _toInt(r['id']))));
                        } else {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptPreviewScreen(paymentId: _toInt(r['id']))));
                        }
                      },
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

// ============================================================================
// DOC COPY SCREEN (DIRECT REPAINTBOUNDARY JPG SHARE)
// ============================================================================

class DocCopyScreen extends StatefulWidget {
  final String docType;
  final int docId;
  const DocCopyScreen({super.key, required this.docType, required this.docId});

  @override
  State<DocCopyScreen> createState() => _DocCopyScreenState();
}

class _DocCopyScreenState extends State<DocCopyScreen> {
  final GlobalKey _captureKey = GlobalKey();
  RowMap? _doc;
  RowList _items = [];
  RowMap? _shop;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final shop = await db.query('shop_profile', where: 'id = 1');
    final isDo = widget.docType == 'DO';
    final rows = await db.rawQuery(
      isDo
          ? 'SELECT d.*, c.name AS customer_name, c.area, c.phone FROM delivery_orders d JOIN customers c ON c.id = d.customer_id WHERE d.id = ?'
          : 'SELECT i.*, c.name AS customer_name, c.area, c.phone FROM invoices i JOIN customers c ON c.id = i.customer_id WHERE i.id = ?',
      [widget.docId],
    );
    final items = await db.query(isDo ? 'delivery_order_items' : 'invoice_items', where: isDo ? 'do_id = ?' : 'invoice_id = ?', whereArgs: [widget.docId]);
    if (mounted) setState(() { _doc = rows.isNotEmpty ? rows.first : null; _items = items; _shop = shop.isNotEmpty ? shop.first : null; });
  }

  @override
  Widget build(BuildContext context) {
    final d = _doc;
    final s = _shop ?? {};
    final isDo = widget.docType == 'DO';
    return Scaffold(
      appBar: AppBar(
        title: Text(isDo ? 'Delivery Order Copy' : 'Invoice Copy'),
        actions: [
          if (d != null)
            IconButton(
              icon: const Icon(Icons.share),
              tooltip: 'Share JPG',
              onPressed: () async => _shareBoundaryAsJpg(_captureKey, '${isDo ? d['do_no'] : d['invoice_no']}', context: context),
            ),
        ],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: RepaintBoundary(
                key: _captureKey,
                child: Container(
                  color: _kPaper,
                  padding: const EdgeInsets.all(6),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: _kForest, borderRadius: BorderRadius.circular(14)),
                        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${s['shop_name'] ?? 'Kirana Khata'}', style: const TextStyle(color: _kGold, fontSize: 18, fontWeight: FontWeight.bold)),
                            Text('${s['address'] ?? ''} • ${s['phone'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          ])),
                          Text(isDo ? 'DELIVERY\nORDER' : 'INVOICE', textAlign: TextAlign.right, style: const TextStyle(color: _kGold, fontWeight: FontWeight.bold, fontSize: 16)),
                        ]),
                      ),
                      Card(
                        margin: const EdgeInsets.only(top: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('To: ${d['customer_name']} (${d['area'] ?? ''})', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text('No: ${isDo ? d['do_no'] : d['invoice_no']}  •  Date: ${_shortDate(d['created_at'])}'),
                            const Divider(),
                            ..._items.map((it) => ListTile(dense: true, title: Text('${it['item_name']}'), subtitle: Text('${it['entered_qty']} ${it['sold_unit']} × ₹${_toDouble(it['rate_snapshot']).toStringAsFixed(2)}'), trailing: Text('₹${_toDouble(it['line_total']).toStringAsFixed(2)}'))),
                            const Divider(),
                            Align(alignment: Alignment.centerRight, child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text('Total: ₹${_toDouble(d['total_amount']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                              if (!isDo) Text('Paid: ₹${_toDouble(d['paid_amount']).toStringAsFixed(2)}'),
                              Text('Balance Due: ₹${(isDo ? _toDouble(d['total_amount']) : _toDouble(d['pending_amount'])).toStringAsFixed(2)}', style: const TextStyle(color: _kDebitRed, fontWeight: FontWeight.bold)),
                            ])),
                          ]),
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

// ============================================================================
// CUSTOMER LEDGER & T-ACCOUNT (WITH OPENING ROW & JPG/PDF EXPORT)
// ============================================================================

class CustomerLedgerScreen extends StatefulWidget {
  const CustomerLedgerScreen({super.key});

  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  final _searchCtrl = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _area = TextEditingController();
  final _open = TextEditingController();
  final _examples = const ['Tendukheda', 'Kareli', 'Narsinghpur'];
  RowList _customers = [];
  String _q = '';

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

  Future<void> _add() async {
    if (_name.text.trim().isEmpty) return;
    final opening = _round2(double.tryParse(_open.text.trim()) ?? 0);
    final db = await AppDatabase.instance.db;
    final now = DateTime.now().toIso8601String();
    final session = _sessionForDate(DateTime.now());
    await db.transaction((txn) async {
      final id = await txn.insert('customers', {'name': _name.text.trim(), 'phone': _phone.text.trim(), 'area': _area.text.trim(), 'balance': opening, 'created_at': now});
      if (opening != 0) {
        await txn.insert('ledger_entries', {
          'customer_id': id,
          'entry_type': 'OPENING',
          'debit': opening > 0 ? opening : 0,
          'credit': opening < 0 ? opening.abs() : 0,
          'note': 'Opening',
          'session_label': session,
          'created_at': now,
        });
      }
    });
    _name.clear();
    _phone.clear();
    _area.clear();
    _open.clear();
    await _load();
  }

  Future<void> _editCustomerDialog(RowMap c) async {
    final cid = _toInt(c['id']);
    final nameCtrl = TextEditingController(text: (c['name'] ?? '').toString());
    final phoneCtrl = TextEditingController(text: (c['phone'] ?? '').toString());
    final areaCtrl = TextEditingController(text: (c['area'] ?? '').toString());
    final db = await AppDatabase.instance.db;
    final openRows = await db.query('ledger_entries', where: "customer_id = ? AND entry_type = 'OPENING'", whereArgs: [cid]);
    double openVal = 0.0;
    for (final r in openRows) {
      openVal = _round2(openVal + _toDouble(r['debit']) - _toDouble(r['credit']));
    }
    final openCtrl = TextEditingController(text: openVal.toStringAsFixed(2));

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Edit Customer: ${c['name']}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name *')),
              const SizedBox(height: 8),
              TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile')),
              const SizedBox(height: 8),
              TextField(controller: areaCtrl, decoration: const InputDecoration(labelText: 'Area')),
              const SizedBox(height: 8),
              TextField(controller: openCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Opening Balance ₹')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Update')),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;

    final newOpen = _round2(double.tryParse(openCtrl.text.trim()) ?? 0);
    final session = _sessionForDate(DateTime.now());
    final now = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      await txn.update(
        'customers',
        {
          'name': nameCtrl.text.trim(),
          'phone': phoneCtrl.text.trim(),
          'area': areaCtrl.text.trim(),
        },
        where: 'id = ?',
        whereArgs: [cid],
      );
      await txn.delete('ledger_entries', where: "customer_id = ? AND entry_type = 'OPENING'", whereArgs: [cid]);
      if (newOpen != 0) {
        await txn.insert('ledger_entries', {
          'customer_id': cid,
          'entry_type': 'OPENING',
          'debit': newOpen > 0 ? newOpen : 0,
          'credit': newOpen < 0 ? newOpen.abs() : 0,
          'note': 'Opening',
          'session_label': session,
          'created_at': now,
        });
      }
      await _recalculateCustomerLedgerTxn(txn, cid);
    });
    await _load();
  }

  Future<void> _deleteCustomer(RowMap c) async {
    final cid = _toInt(c['id']);
    final db = await AppDatabase.instance.db;
    final invRef = await db.rawQuery('SELECT COUNT(*) AS c FROM invoices WHERE customer_id = ?', [cid]);
    final payRef = await db.rawQuery('SELECT COUNT(*) AS c FROM payments WHERE customer_id = ?', [cid]);
    final doRef = await db.rawQuery('SELECT COUNT(*) AS c FROM delivery_orders WHERE customer_id = ?', [cid]);
    final txCount = _toInt(invRef.first['c']) + _toInt(payRef.first['c']) + _toInt(doRef.first['c']);

    if (!mounted) return;
    if (txCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Delete blocked: ${c['name']} ke $txCount bills/receipts/D.O. record hain. Pehle unhe delete karein.')),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Delete ${c['name']}?'),
        content: const Text('Customer aur uski opening ledger entry permanent delete ho jayegi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _kDebitRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    await db.transaction((txn) async {
      await txn.delete('ledger_entries', where: 'customer_id = ?', whereArgs: [cid]);
      await txn.delete('customers', where: 'id = ?', whereArgs: [cid]);
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _customers.where((c) => '${c['name']} ${c['area']} ${c['phone']}'.toLowerCase().contains(_q.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Customer Ledger')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
            child: TextField(controller: _searchCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search customer by name, area, mobile...'), onChanged: (v) => setState(() => _q = v.trim())),
          ),
          ExpansionTile(
            title: const Text('+ Add New Customer'),
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(children: [
                  Row(children: [
                    Expanded(child: TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Mobile'))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: TextField(controller: _area, decoration: const InputDecoration(labelText: 'Area (Custom)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _open, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Opening ₹'))),
                  ]),
                  Wrap(spacing: 6, children: _examples.map((e) => ActionChip(label: Text(e), onPressed: () => _area.text = e)).toList()),
                  ElevatedButton(onPressed: _add, child: const Text('Save Customer')),
                ]),
              ),
            ],
          ),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final c = filtered[i];
                final bal = _toDouble(c['balance']);
                return ListTile(
                  title: Text('${c['name']}'),
                  subtitle: Text('${c['area'] ?? ''} • ${c['phone'] ?? ''}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('₹${bal.toStringAsFixed(2)}', style: TextStyle(fontWeight: FontWeight.bold, color: bal > 0 ? _kDebitRed : _kForest)),
                    IconButton(icon: const Icon(Icons.edit_outlined, color: _kForest), tooltip: 'Edit Customer', onPressed: () => _editCustomerDialog(c)),
                    IconButton(icon: const Icon(Icons.delete_outline, color: _kDebitRed), tooltip: 'Delete Customer', onPressed: () => _deleteCustomer(c)),
                  ]),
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
  final GlobalKey _ledgerKey = GlobalKey();
  RowMap? _customer;
  RowMap? _shop;
  double _openingBal = 0.0;
  double _openingSettled = 0.0;
  String _openingRemark = 'Opening Balance';
  CardList _blocks = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final cRows = await db.query('customers', where: 'id = ?', whereArgs: [widget.customerId]);
    final sRows = await db.query('shop_profile', where: 'id = 1');
    final openRows = await db.query('ledger_entries', where: "customer_id = ? AND entry_type = 'OPENING'", whereArgs: [widget.customerId], orderBy: 'id ASC');
    double opening = 0.0;
    final remarks = <String>[];
    for (final r in openRows) {
      opening = _round2(opening + _toDouble(r['debit']) - _toDouble(r['credit']));
      final note = (r['note'] ?? '').toString().trim();
      if (note.isNotEmpty && !remarks.contains(note)) remarks.add(note);
    }
    final settleRows = await db.query('ledger_entries', where: "customer_id = ? AND entry_type = 'OPENING_SETTLE'", whereArgs: [widget.customerId], orderBy: 'id ASC');
    double settledOpen = 0.0;
    for (final r in settleRows) {
      settledOpen = _round2(settledOpen + _toDouble(r['credit']));
    }
    if (opening > 0 && settledOpen > opening) {
      settledOpen = opening;
    }
    final invs = await db.query('invoices', where: 'customer_id = ?', whereArgs: [widget.customerId], orderBy: 'created_at ASC, id ASC');

    final CardList blocks = [];
    for (final inv in invs) {
      final invId = _toInt(inv['id']);
      final allocs = await db.rawQuery(
        'SELECT pa.payment_id, pa.allocated_amount, p.receipt_no, p.created_at FROM payment_allocations pa JOIN payments p ON p.id = pa.payment_id WHERE pa.invoice_id = ? ORDER BY pa.id ASC',
        [invId],
      );
      final totalAmt = _toDouble(inv['total_amount']);
      final pending = _toDouble(inv['pending_amount']);
      blocks.add({
        'invoice_id': invId,
        'invoice_no': inv['invoice_no'].toString(),
        'date': _shortDate(inv['created_at']),
        'debit': totalAmt,
        'pending': pending,
        'settled': pending <= 0.009,
        'credits': allocs,
      });
    }

    if (mounted) {
      setState(() {
        _customer = cRows.isNotEmpty ? cRows.first : null;
        _shop = sRows.isNotEmpty ? sRows.first : null;
        _openingBal = opening;
        _openingSettled = settledOpen;
        _openingRemark = remarks.isEmpty ? 'Opening Balance' : remarks.join(' / ');
        _blocks = blocks;
      });
    }
  }

  Future<void> _jama() async {
    final c = _customer;
    if (c == null) return;
    final pending = _toDouble(c['balance']);
    if (pending <= 0) return;

    final amtCtrl = TextEditingController();
    String mode = 'Cash';
    DateTime jamaDate = DateTime.now();
    final res = await showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Jama (Max ₹${pending.toStringAsFixed(2)})'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: amtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount ₹')),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: mode,
              items: const [
                DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
                DropdownMenuItem(value: 'UPI / Card', child: Text('UPI / Card')),
                DropdownMenuItem(value: 'Other', child: Text('Other')),
              ],
              onChanged: (v) => setS(() => mode = v ?? 'Cash'),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today, color: _kForest),
              title: Text('Date: ${_fmtDate(jamaDate)}'),
              onTap: () async {
                final d = await showDatePicker(context: ctx, initialDate: jamaDate, firstDate: DateTime(2020), lastDate: DateTime(2035));
                if (d != null) setS(() => jamaDate = d);
              },
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, <String, Object?>{'amt': double.tryParse(amtCtrl.text.trim()) ?? 0.0, 'mode': mode, 'date': jamaDate}), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (res is! RowMap) return;
    final amt = _round2(_toDouble(res['amt']));
    if (amt <= 0) return;
    if (amt > pending) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Blocked: Advance jama not allowed')));
      return;
    }

    final db = await AppDatabase.instance.db;
    final jDate = (res['date'] as DateTime?) ?? DateTime.now();
    final dt = DateTime(jDate.year, jDate.month, jDate.day, 12, 0, 0);
    final now = dt.toIso8601String();
    final session = _sessionForDate(dt);
    final newBal = _round2(pending - amt);

    int payId = 0;
    await db.transaction((txn) async {
      final rcpNo = await AppDatabase.instance.nextSerial('RCP', txn: txn);
      payId = await txn.insert('payments', {'receipt_no': rcpNo, 'customer_id': widget.customerId, 'amount': amt, 'mode': res['mode'].toString(), 'note': '', 'old_balance': pending, 'new_balance': newBal, 'session_label': session, 'created_at': now});
      await txn.insert('ledger_entries', {'customer_id': widget.customerId, 'entry_type': 'PAYMENT', 'ref_id': payId, 'debit': 0, 'credit': amt, 'note': rcpNo, 'session_label': session, 'created_at': now});
      await _recalculateCustomerLedgerTxn(txn, widget.customerId);
    });
    await _load();
    if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptPreviewScreen(paymentId: payId)));
  }

  Future<Uint8List> _ledgerPdf() async {
    final c = _customer!;
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Text('${_shop?['shop_name'] ?? 'Kirana Khata'} - Ledger: ${c['name']}', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          pw.Text('Opening: Rs. ${_openingBal.toStringAsFixed(2)}  |  Pending Balance: Rs. ${_toDouble(c['balance']).toStringAsFixed(2)}'),
          pw.Divider(),
          ..._blocks.map((b) {
            final credits = b['credits'] as RowList;
            final settled = b['settled'] == true;
            return pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 8),
              decoration: pw.BoxDecoration(border: pw.Border(bottom: settled ? const pw.BorderSide(width: 2) : pw.BorderSide.none)),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Expanded(child: pw.Text(credits.map((x) => '${_shortDate(x['created_at'])} Jama Rs.${_toDouble(x['allocated_amount']).toStringAsFixed(0)}').join('\n'))),
                pw.Expanded(child: pw.Text('${b['date']} ${b['invoice_no']} Debit Rs.${_toDouble(b['debit']).toStringAsFixed(0)} (Pend: ${_toDouble(b['pending']).toStringAsFixed(0)})', textAlign: pw.TextAlign.right)),
              ]),
            );
          }),
        ],
      ),
    );
    return pdf.save();
  }

  @override
  Widget build(BuildContext context) {
    final c = _customer;
    return Scaffold(
      appBar: AppBar(
        title: Text(c == null ? 'Ledger' : '${c['name']} Ledger'),
        actions: [
          if (c != null) ...[
            IconButton(icon: const Icon(Icons.image), tooltip: 'Share JPG', onPressed: () async => _shareBoundaryAsJpg(_ledgerKey, 'ledger_${c['name']}', context: context)),
            IconButton(icon: const Icon(Icons.picture_as_pdf), tooltip: 'Share PDF', onPressed: () async => _sharePdfFile(await _ledgerPdf(), 'ledger_${c['name']}')),
          ],
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: _jama, icon: const Icon(Icons.payments), label: const Text('Jama')),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : RepaintBoundary(
              key: _ledgerKey,
              child: Container(
                color: _kSurface,
                child: Column(
                  children: [
                    ListTile(
                      tileColor: Colors.white,
                      title: Text('Pending: ₹${_toDouble(c['balance']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: _kDebitRed)),
                      subtitle: Text('Opening / Carry-Forward: ₹${_openingBal.toStringAsFixed(2)}'),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('CREDIT / JAMA', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)), Text('DEBIT / NAAM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600))]),
                    ),
                    if (_openingBal > 0) ...[
                      Builder(builder: (_) {
                        final openPending = (_openingBal - _openingSettled).clamp(0.0, _openingBal);
                        final openCleared = openPending <= 0.009;
                        return Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFCE8),
                            border: Border(
                              bottom: BorderSide(width: openCleared ? 2.5 : 1.0, color: openCleared ? _kForest : _kGold),
                            ),
                          ),
                          padding: const EdgeInsets.all(10),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(
                                  openCleared
                                      ? 'Cleared by Jama: ₹${_openingSettled.toStringAsFixed(0)}'
                                      : 'FIFO Settled: ₹${_openingSettled.toStringAsFixed(0)}',
                                  style: const TextStyle(color: _kForest, fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                                const Text('Remarks: Opening / Carry Forward', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                              ]),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Text('OPENING / CF ($_openingRemark)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _kForestDark)),
                                Text('₹${_openingBal.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: _kDebitRed)),
                                Text(openCleared ? 'Settled' : 'Pend: ₹${openPending.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11)),
                              ]),
                            ),
                          ]),
                        );
                      }),
                    ],
                    Expanded(
                      child: ListView.builder(
                        itemCount: _blocks.length,
                        itemBuilder: (_, i) {
                          final b = _blocks[i];
                          final credits = b['credits'] as RowList;
                          final settled = b['settled'] == true;
                          final invId = _toInt(b['invoice_id']);
                          return Container(
                            decoration: BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(width: settled ? 2.5 : 0.6, color: settled ? _kForest : Colors.black12))),
                            padding: const EdgeInsets.all(10),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: credits.isEmpty
                                      ? [const Text('-', style: TextStyle(color: Colors.black38))]
                                      : credits.map((x) => InkWell(
                                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptPreviewScreen(paymentId: _toInt(x['payment_id'])))),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 2),
                                              child: Text('${_shortDate(x['created_at'])} • ₹${_toDouble(x['allocated_amount']).toStringAsFixed(0)}', style: const TextStyle(color: _kForest, fontSize: 12, decoration: TextDecoration.underline)),
                                            ),
                                          )).toList(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: InkWell(
                                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DocCopyScreen(docType: 'INV', docId: invId))),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                    Text('${b['invoice_no']} (${b['date']})', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                                    Text('₹${_toDouble(b['debit']).toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: _kDebitRed, decoration: TextDecoration.underline)),
                                    if (!settled) Text('Pend: ₹${_toDouble(b['pending']).toStringAsFixed(0)}', style: const TextStyle(fontSize: 11)),
                                  ]),
                                ),
                              ),
                            ]),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

// ============================================================================
// RECEIPT PREVIEW (DIRECT REPAINTBOUNDARY JPG SHARE)
// ============================================================================

class ReceiptPreviewScreen extends StatefulWidget {
  final int paymentId;
  const ReceiptPreviewScreen({super.key, required this.paymentId});

  @override
  State<ReceiptPreviewScreen> createState() => _ReceiptPreviewScreenState();
}

class _ReceiptPreviewScreenState extends State<ReceiptPreviewScreen> {
  final GlobalKey _receiptCaptureKey = GlobalKey();
  RowMap? _pay;
  RowMap? _shop;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final rows = await db.rawQuery('SELECT p.*, c.name AS customer_name FROM payments p JOIN customers c ON c.id = p.customer_id WHERE p.id = ?', [widget.paymentId]);
    final shops = await db.query('shop_profile', where: 'id = 1');
    if (mounted) setState(() { _pay = rows.isNotEmpty ? rows.first : null; _shop = shops.isNotEmpty ? shops.first : null; });
  }

  @override
  Widget build(BuildContext context) {
    final p = _pay;
    final s = _shop ?? {};
    final strokes = _decodeStrokes((s['signature_json'] ?? '[]').toString());
    final mode = (p?['mode'] ?? 'Cash').toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment Receipt'),
        actions: [
          if (p != null)
            IconButton(
              icon: const Icon(Icons.share),
              tooltip: 'Share JPG',
              onPressed: () async => _shareBoundaryAsJpg(_receiptCaptureKey, '${p['receipt_no']}', context: context),
            ),
        ],
      ),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: RepaintBoundary(
                key: _receiptCaptureKey,
                child: Card(
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(colors: [_kForestDark, _kForest]),
                          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                        ),
                        child: Column(children: [
                          Text('${s['shop_name'] ?? 'Kirana Khata'}', style: const TextStyle(color: _kGold, fontSize: 19, fontWeight: FontWeight.bold)),
                          if ((s['gst_no'] ?? '').toString().isNotEmpty) Text('${s['gst_no']}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                          Text('${s['address'] ?? ''}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                          Text('Mobile: ${s['phone'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Text('Receipt # ${p['receipt_no']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            const Text('Receipt', style: TextStyle(color: _kForest, fontWeight: FontWeight.bold, fontSize: 15)),
                            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(border: Border.all(color: _kForest), borderRadius: BorderRadius.circular(8)), child: Text(_shortDate(p['created_at']))),
                          ]),
                          const SizedBox(height: 14),
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(
                              flex: 3,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                _voucherLine('Received from', '${p['customer_name']}'),
                                _voucherLine('In word', _amountInWords(_toDouble(p['amount']), roundNearest: true)),
                                const SizedBox(height: 10),
                                const Text('Signature', style: TextStyle(fontSize: 12, color: Colors.black54)),
                                Container(
                                  width: 170,
                                  height: 56,
                                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.black54))),
                                  child: _buildSafeSignatureWidget((s['signature_image_base64'] ?? '').toString(), strokes),
                                ),
                              ]),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(border: Border.all(color: _kForest), borderRadius: BorderRadius.circular(10), color: const Color(0xFFFFFCE8)),
                                  child: Text('₹${_toDouble(p['amount']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                ),
                                const SizedBox(height: 8),
                                _modeRow('Cash', mode == 'Cash'),
                                _modeRow('Cheque', mode == 'Cheque'),
                                _modeRow('UPI / Card', mode == 'UPI / Card'),
                                _modeRow('Other', mode == 'Other'),
                              ]),
                            ),
                          ]),
                        ]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _voucherLine(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$label: $value', style: const TextStyle(fontSize: 13.5)),
          const Divider(height: 6, color: Colors.black38),
        ]),
      );

  Widget _modeRow(String label, bool checked) => Row(children: [
        Icon(checked ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: _kForest),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12.5)),
      ]);
}

// ============================================================================
// AREA PENDING A4 (3-COLUMN PDF EXPORT)
// ============================================================================

class AreaPendingScreen extends StatefulWidget {
  const AreaPendingScreen({super.key});

  @override
  State<AreaPendingScreen> createState() => _AreaPendingScreenState();
}

class _AreaPendingScreenState extends State<AreaPendingScreen> {
  String _area = 'ALL';
  List<String> _areas = ['ALL'];
  DateTime _asOn = DateTime.now();
  bool _showZero = false;
  CardList _cards = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final aRows = await db.rawQuery("SELECT DISTINCT TRIM(area) AS area FROM customers WHERE TRIM(area) != '' ORDER BY area ASC");
    final areas = ['ALL', ...aRows.map((r) => r['area'].toString())];
    if (!areas.contains(_area)) _area = 'ALL';

    final custs = _area == 'ALL'
        ? await db.query('customers', orderBy: 'name ASC')
        : await db.query('customers', where: 'area = ?', whereArgs: [_area], orderBy: 'name ASC');

    final endIso = DateTime(_asOn.year, _asOn.month, _asOn.day, 23, 59, 59).toIso8601String();
    final CardList built = [];
    for (final c in custs) {
      final cid = _toInt(c['id']);
      final invs = await db.query('invoices', where: 'customer_id = ? AND pending_amount > 0 AND created_at <= ?', whereArgs: [cid, endIso], orderBy: 'created_at ASC, id ASC');
      final invPendSum = _round2(invs.fold<double>(0, (s, r) => s + _toDouble(r['pending_amount'])));

      final openRows = await db.query(
        'ledger_entries',
        where: "customer_id = ? AND entry_type = 'OPENING' AND created_at <= ?",
        whereArgs: [cid, endIso],
        orderBy: 'id ASC',
      );
      double opening = 0.0;
      final remarks = <String>[];
      for (final r in openRows) {
        opening = _round2(opening + _toDouble(r['debit']) - _toDouble(r['credit']));
        final note = (r['note'] ?? '').toString().trim();
        if (note.isNotEmpty && !remarks.contains(note)) remarks.add(note);
      }
      final settleRows = await db.query(
        'ledger_entries',
        where: "customer_id = ? AND entry_type = 'OPENING_SETTLE' AND created_at <= ?",
        whereArgs: [cid, endIso],
      );
      double settledOpen = 0.0;
      for (final r in settleRows) {
        settledOpen = _round2(settledOpen + _toDouble(r['credit']));
      }
      final openPending = opening > 0 ? (opening - settledOpen).clamp(0.0, opening).toDouble() : 0.0;
      final openRemark = remarks.isEmpty ? 'Opening / CF' : remarks.join(' / ');

      final custBal = _round2(_toDouble(c['balance']));
      final total = (invPendSum + openPending) > 0 ? _round2(invPendSum + openPending) : custBal;
      if (total <= 0 && !_showZero) continue;

      final BillLines bills = [];
      if (openPending > 0.009) {
        bills.add('${openPending.toStringAsFixed(0)} - CF ($openRemark)');
      }
      for (final r in invs) {
        bills.add('${_toDouble(r['pending_amount']).toStringAsFixed(0)} - ${_shortDate(r['created_at'])}');
      }
      built.add({'name': c['name'].toString(), 'total': total, 'bills': bills});
    }
    if (built.isEmpty && _showZero) {
      final BillLines sample = [];
      built.add({'name': 'SAMPLE CUSTOMER (0 BAL)', 'total': 0.0, 'bills': sample});
    }
    if (mounted) setState(() { _areas = areas; _cards = built; });
  }

  Future<Uint8List> _pdf() async {
    final total = _round2(_cards.fold<double>(0, (s, c) => s + _toDouble(c['total'])));
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('AREA: $_area', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13)),
            pw.Text('AS ON: ${_fmtDate(_asOn)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13)),
            pw.Text('TOTAL: Rs. ${total.toStringAsFixed(0)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13)),
          ]),
          pw.Divider(),
          pw.Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _cards.map((c) {
              final bills = c['bills'] as BillLines;
              return pw.Container(
                width: 165,
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey600)),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text(c['name'].toString().toUpperCase(), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                  pw.Text('TOTAL PENDING - ${_toDouble(c['total']).toStringAsFixed(0)}', style: const pw.TextStyle(fontSize: 9)),
                  for (int i = 0; i < bills.length; i++) pw.Text('${i + 1}. ${bills[i]}', style: const pw.TextStyle(fontSize: 8.5)),
                ]),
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
              final d = await showDatePicker(context: context, initialDate: _asOn, firstDate: DateTime(2020), lastDate: DateTime(2035));
              if (d != null) { setState(() => _asOn = d); _load(); }
            },
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf),
            tooltip: 'Export / Share PDF',
            onPressed: () async => _sharePdfFile(await _pdf(), 'area_pending_${_asOn.year}${_asOn.month.toString().padLeft(2, '0')}${_asOn.day.toString().padLeft(2, '0')}'),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: Row(children: _areas.map((a) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(label: Text(a == 'ALL' ? 'All Areas' : a), selected: _area == a, onSelected: (_) { setState(() => _area = a); _load(); }),
            )).toList()),
          ),
          ListTile(title: Text('Area: $_area • As On: ${_fmtDate(_asOn)}'), trailing: Text('₹${total.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
          Row(children: [Checkbox(value: _showZero, onChanged: (v) { setState(() => _showZero = v ?? false); _load(); }), const Text('Show Zero-Balance / Sample')]),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 6, mainAxisSpacing: 6, childAspectRatio: 0.72),
              itemCount: _cards.length,
              itemBuilder: (_, i) {
                final c = _cards[i];
                final bills = c['bills'] as BillLines;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c['name'].toString().toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                      Text('TOTAL - ${_toDouble(c['total']).toStringAsFixed(0)}', style: const TextStyle(fontSize: 9)),
                      const Divider(height: 6),
                      ...List.generate(bills.length, (idx) => Text('${idx + 1}. ${bills[idx]}', style: const TextStyle(fontSize: 8.5))),
                    ]),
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

// ============================================================================
// BACKUP, RESTORE & SESSION ARCHIVE + CARRY-FORWARD + VACUUM
// ============================================================================

class BackupSessionScreen extends StatefulWidget {
  const BackupSessionScreen({super.key});

  @override
  State<BackupSessionScreen> createState() => _BackupSessionScreenState();
}

class _BackupSessionScreenState extends State<BackupSessionScreen> {
  String _archiveSession = '2025-26';
  String _nextSession = '2026-27';
  RowList _archives = [];
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.db;
    final s = await db.query('shop_profile', where: 'id = 1');
    final arch = await db.query('session_archives', orderBy: 'id DESC');
    if (!mounted) return;
    setState(() {
      if (s.isNotEmpty) {
        final active = (s.first['active_session'] ?? '2026-27').toString();
        _nextSession = active;
        _archiveSession = active == '2026-27' ? '2025-26' : '2026-27';
      }
      _archives = arch;
    });
  }

  Future<void> _exportJsonBackup({String? sessionFilter}) async {
    final db = await AppDatabase.instance.db;
    final payload = <String, Object?>{
      'app': 'Kirana Khata',
      'exported_at': DateTime.now().toIso8601String(),
      'session_filter': sessionFilter ?? 'ALL',
      'shop_profile': await db.query('shop_profile'),
      'serial_counters': await db.query('serial_counters'),
      'items': await db.query('items'),
      'customers': await db.query('customers'),
      'invoices': sessionFilter == null
          ? await db.query('invoices')
          : await db.query('invoices', where: 'session_label = ?', whereArgs: [sessionFilter]),
      'payments': sessionFilter == null
          ? await db.query('payments')
          : await db.query('payments', where: 'session_label = ?', whereArgs: [sessionFilter]),
      'delivery_orders': sessionFilter == null
          ? await db.query('delivery_orders')
          : await db.query('delivery_orders', where: 'session_label = ?', whereArgs: [sessionFilter]),
      'ledger_entries': await db.query('ledger_entries'),
    };
    final dir = await getTemporaryDirectory();
    final tag = sessionFilter ?? 'full_backup';
    final file = File('${dir.path}/kirana_khata_$tag.json');
    await file.writeAsString(jsonEncode(payload), flush: true);
    await Share.shareXFiles([XFile(file.path, mimeType: 'application/json')], text: 'Kirana Khata Backup ($tag)');
    if (mounted) setState(() => _status = 'Backup exported: ${file.path.split('/').last}');
  }

  Future<void> _restoreFromJsonFile() async {
    // Fallback: let user paste JSON if file picker isn't needed, or pick via dialog
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Restore Backup JSON'),
        content: TextField(controller: ctrl, maxLines: 6, decoration: const InputDecoration(hintText: 'Paste backup JSON content here...')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restore')),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return;
    try {
      final map = jsonDecode(ctrl.text.trim()) as Map<String, dynamic>;
      final db = await AppDatabase.instance.db;
      await db.transaction((txn) async {
        for (final t in ['payment_allocations', 'invoice_items', 'delivery_order_items', 'ledger_entries', 'payments', 'invoices', 'delivery_orders', 'customers', 'items', 'serial_counters']) {
          await txn.delete(t);
        }
        for (final r in (map['serial_counters'] as List? ?? [])) {
          await txn.insert('serial_counters', Map<String, Object?>.from(r as Map), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final r in (map['items'] as List? ?? [])) {
          await txn.insert('items', Map<String, Object?>.from(r as Map), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final r in (map['customers'] as List? ?? [])) {
          await txn.insert('customers', Map<String, Object?>.from(r as Map), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final r in (map['invoices'] as List? ?? [])) {
          await txn.insert('invoices', Map<String, Object?>.from(r as Map), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final r in (map['payments'] as List? ?? [])) {
          await txn.insert('payments', Map<String, Object?>.from(r as Map), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final r in (map['delivery_orders'] as List? ?? [])) {
          await txn.insert('delivery_orders', Map<String, Object?>.from(r as Map), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final r in (map['ledger_entries'] as List? ?? [])) {
          await txn.insert('ledger_entries', Map<String, Object?>.from(r as Map), conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      if (mounted) setState(() => _status = 'Backup restored successfully.');
    } catch (e) {
      if (mounted) setState(() => _status = 'Restore failed: $e');
    }
  }

  Future<void> _archiveAndPurgeSession() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Archive & Purge $_archiveSession?'),
        content: Text('Pehle $_archiveSession ka JSON backup share hoga. Uske baad pending balances carry-forward honge, purana session data delete hoga, aur SQLite VACUUM chalega.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _kDebitRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Backup & Purge'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await _exportJsonBackup(sessionFilter: _archiveSession);
    final db = await AppDatabase.instance.db;
    final now = DateTime.now().toIso8601String();
    double cfTotal = 0.0;
    int invCount = 0;
    int payCount = 0;
    int doCount = 0;

    await db.transaction((txn) async {
      invCount = _toInt((await txn.rawQuery('SELECT COUNT(*) AS c FROM invoices WHERE session_label = ?', [_archiveSession])).first['c']);
      payCount = _toInt((await txn.rawQuery('SELECT COUNT(*) AS c FROM payments WHERE session_label = ?', [_archiveSession])).first['c']);
      doCount = _toInt((await txn.rawQuery('SELECT COUNT(*) AS c FROM delivery_orders WHERE session_label = ?', [_archiveSession])).first['c']);

      final custs = await txn.query('customers');
      for (final c in custs) {
        final cid = _toInt(c['id']);
        final bal = _round2(_toDouble(c['balance']));
        await txn.delete('ledger_entries', where: 'customer_id = ? AND session_label = ?', whereArgs: [cid, _archiveSession]);
        if (bal != 0) {
          cfTotal = _round2(cfTotal + (bal > 0 ? bal : 0));
          await txn.insert('ledger_entries', {
            'customer_id': cid,
            'entry_type': 'OPENING',
            'debit': bal > 0 ? bal : 0,
            'credit': bal < 0 ? bal.abs() : 0,
            'note': 'CF from $_archiveSession',
            'session_label': _nextSession,
            'created_at': now,
          });
        }
      }
      await txn.delete('invoices', where: 'session_label = ?', whereArgs: [_archiveSession]);
      await txn.delete('payments', where: 'session_label = ?', whereArgs: [_archiveSession]);
      await txn.delete('delivery_orders', where: 'session_label = ?', whereArgs: [_archiveSession]);
      await txn.update('shop_profile', {'active_session': _nextSession, 'updated_at': now}, where: 'id = 1');
      await txn.insert('session_archives', {
        'session_label': _archiveSession,
        'archived_at': now,
        'invoice_count': invCount,
        'payment_count': payCount,
        'do_count': doCount,
        'carry_forward_total': cfTotal,
        'note': 'Carried forward to $_nextSession',
      });
    });

    await db.execute('VACUUM');
    await _cleanupTempExports();
    await _load();
    if (mounted) setState(() => _status = 'Session $_archiveSession archived, purged & VACUUM completed.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & Session Archive')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Full Backup & Restore', style: TextStyle(fontWeight: FontWeight.bold, color: _kForest, fontSize: 15)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: ElevatedButton.icon(onPressed: () => _exportJsonBackup(), icon: const Icon(Icons.upload), label: const Text('Export JSON'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: _restoreFromJsonFile, icon: const Icon(Icons.download), label: const Text('Restore JSON'))),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Session Archive & Purge (Apr–Mar)', style: TextStyle(fontWeight: FontWeight.bold, color: _kForest, fontSize: 15)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _archiveSession,
                      decoration: const InputDecoration(labelText: 'Archive Session'),
                      items: const [
                        DropdownMenuItem(value: '2025-26', child: Text('2025-26')),
                        DropdownMenuItem(value: '2026-27', child: Text('2026-27')),
                      ],
                      onChanged: (v) => setState(() => _archiveSession = v ?? '2025-26'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _nextSession,
                      decoration: const InputDecoration(labelText: 'Carry To'),
                      items: const [
                        DropdownMenuItem(value: '2026-27', child: Text('2026-27')),
                        DropdownMenuItem(value: '2027-28', child: Text('2027-28')),
                      ],
                      onChanged: (v) => setState(() => _nextSession = v ?? '2026-27'),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: _kDebitRed),
                    onPressed: _archiveAndPurgeSession,
                    icon: const Icon(Icons.cleaning_services),
                    label: const Text('Backup, Carry-Forward, Purge & VACUUM'),
                  ),
                ),
              ]),
            ),
          ),
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Text(_status, style: const TextStyle(color: _kForest, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 8),
          const Text('Archive Log', style: TextStyle(fontWeight: FontWeight.bold, color: _kForest)),
          ..._archives.map((a) => Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  title: Text('Session ${a['session_label']} • CF ₹${_toDouble(a['carry_forward_total']).toStringAsFixed(0)}'),
                  subtitle: Text('INV: ${a['invoice_count']} | RCP: ${a['payment_count']} | DO: ${a['do_count']} • ${_shortDate(a['archived_at'])}'),
                ),
              )),
        ],
      ),
    );
  }
}

// ============================================================================
// JPG / PDF EXPORT & UTILITIES
// ============================================================================

Future<void> _shareBoundaryAsJpg(
  GlobalKey boundaryKey,
  String fileBaseName, {
  BuildContext? context,
}) async {
  try {
    await WidgetsBinding.instance.endOfFrame;
    final obj = boundaryKey.currentContext?.findRenderObject();
    if (obj is! RenderRepaintBoundary) {
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Preview render nahi hua, dobara try karein.')),
        );
      }
      return;
    }
    final ui.Image image = await obj.toImage(pixelRatio: 3.0);
    final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    final pngBytes = byteData.buffer.asUint8List();
    final decoded = img_pkg.decodeImage(pngBytes);
    final jpgBytes = decoded != null ? Uint8List.fromList(img_pkg.encodeJpg(decoded, quality: 90)) : pngBytes;
    final ext = decoded != null ? 'jpg' : 'png';
    final mime = decoded != null ? 'image/jpeg' : 'image/png';
    final safeName = fileBaseName.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$safeName.$ext');
    await file.writeAsBytes(jpgBytes, flush: true);
    await Share.shareXFiles([XFile(file.path, mimeType: mime, name: '$safeName.$ext')], text: safeName);
  } catch (e) {
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('JPG share error: $e')));
    }
  }
}

Future<void> _sharePdfFile(Uint8List pdfBytes, String fileBaseName) async {
  try {
    final safeName = fileBaseName.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$safeName.pdf');
    await file.writeAsBytes(pdfBytes, flush: true);
    await Share.shareXFiles([XFile(file.path, mimeType: 'application/pdf', name: '$safeName.pdf')], text: safeName);
  } catch (_) {
    await Printing.sharePdf(bytes: pdfBytes, filename: '$fileBaseName.pdf');
  }
}

Future<void> _cleanupTempExports() async {
  try {
    final dir = await getTemporaryDirectory();
    for (final entity in dir.listSync()) {
      if (entity is File && (entity.path.endsWith('.jpg') || entity.path.endsWith('.png') || entity.path.endsWith('.pdf'))) {
        final age = DateTime.now().difference(entity.lastModifiedSync());
        if (age.inHours > 48) {
          entity.deleteSync();
        }
      }
    }
  } catch (_) {}
}

Uint8List? _tryDecodeBase64(String raw) {
  if (raw.trim().isEmpty) return null;
  try {
    return base64Decode(raw.trim());
  } catch (_) {
    return null;
  }
}

double _toDouble(Object? v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0;
int _toInt(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0);
double _round2(double v) => double.parse(v.toStringAsFixed(2));
String _fmtDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _shortDate(Object? iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  return d == null ? '' : _fmtDate(d);
}
String _encodeStrokes(StrokeList s) => jsonEncode(s.map((st) => st.map((o) => [o.dx, o.dy]).toList()).toList());
StrokeList _decodeStrokes(String raw) {
  try {
    final dec = jsonDecode(raw) as List<dynamic>;
    return dec.map((st) => (st as List<dynamic>).map((p) => Offset(_toDouble((p as List)[0]), _toDouble(p[1]))).toList()).toList();
  } catch (_) {
    return [];
  }
}

String _amountInWords(double amt, {bool roundNearest = false}) {
  int n = roundNearest ? amt.round() : amt.floor();
  if (n <= 0) return 'Zero Only /-';
  const ones = [
    '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
    'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
    'Seventeen', 'Eighteen', 'Nineteen'
  ];
  const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

  String twoDigits(int num) {
    if (num < 20) return ones[num];
    final t = tens[num ~/ 10];
    final o = ones[num % 10];
    return o.isEmpty ? t : '$t $o';
  }

  String threeDigits(int num) {
    final h = num ~/ 100;
    final rem = num % 100;
    if (h == 0) return twoDigits(rem);
    if (rem == 0) return '${ones[h]} Hundred';
    return '${ones[h]} Hundred ${twoDigits(rem)}';
  }

  final parts = <String>[];
  final crore = n ~/ 10000000;
  n %= 10000000;
  final lakh = n ~/ 100000;
  n %= 100000;
  final thousand = n ~/ 1000;
  n %= 1000;

  if (crore > 0) parts.add('${twoDigits(crore)} Crore');
  if (lakh > 0) parts.add('${twoDigits(lakh)} Lakh');
  if (thousand > 0) parts.add('${twoDigits(thousand)} Thousand');
  if (n > 0) parts.add(threeDigits(n));

  return '${parts.join(' ')} Only /-';
}
