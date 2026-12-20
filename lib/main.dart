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
        scaffoldBackgroundColor: const Color(0xFFF8FAF8),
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

class HomeDashboardScreen extends StatelessWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final actions = [
      ('Create Bill (INV)', Icons.receipt_long),
      ('New D.O.', Icons.local_shipping),
      ('Weekly DO -> Bill', Icons.merge_type),
      ('Customer Ledger', Icons.account_balance_wallet),
      ('Items & Stock', Icons.inventory_2),
      ('Area Pending A4', Icons.picture_as_pdf),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Kirana Khata')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: const [
                Expanded(child: _SummaryCard(title: 'Total Pending', value: '₹0.00', color: Color(0xFFC62828))),
                SizedBox(width: 12),
                Expanded(child: _SummaryCard(title: 'Pending D.O.', value: '0 Orders', color: Color(0xFF1B5E20))),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: GridView.builder(
                itemCount: actions.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.35,
                ),
                itemBuilder: (ctx, i) => Card(
                  color: Colors.white,
                  child: InkWell(
                    onTap: () => ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('${actions[i].$1} module ready to wire.')),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(actions[i].$2, size: 32, color: const Color(0xFF1B5E20)),
                        const SizedBox(height: 8),
                        Text(actions[i].$1, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final Color color;
  const _SummaryCard({required this.title, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 6),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }
}
