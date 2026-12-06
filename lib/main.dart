// القرعة العادلة — Real Estate Lottery Management System (v1, local-first).
// Design: Jiro — Deep Navy #16294D, Vibrant Orange #FF7A1A, Cairo font, RTL.
// Framework split (Flutter 3.50): package:flutter/material.dart is deprecated
// in favour of package:material_ui — migration deferred; the import still works.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'models.dart';
import 'screens_admin.dart';
import 'screens_data.dart';
import 'screens_draw.dart';
import 'screens_swaps.dart';
import 'store.dart';
import 'widgets.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.load();
  runApp(QuraaApp(state: state));
}

class QuraaApp extends StatelessWidget {
  final AppState state;
  const QuraaApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'القرعة العادلة',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate, // ignore: deprecated_member_use
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate, // ignore: deprecated_member_use
      ],
      theme: ThemeData(
        fontFamily: 'Cairo',
        primaryColor: kNavy,
        scaffoldBackgroundColor: Colors.white,
        colorScheme: ColorScheme.fromSeed(
          seedColor: kNavy,
          primary: kNavy,
          secondary: kOrange,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: kNavy,
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 2,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: kOrange,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
            padding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          ),
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: kOrange,
          foregroundColor: Colors.white,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      home: PinGate(state: state),
    );
  }
}

// ---- PIN gate (local admin lock; default PIN 1234 until changed) ----
class PinGate extends StatefulWidget {
  final AppState state;
  const PinGate({super.key, required this.state});

  @override
  State<PinGate> createState() => _PinGateState();
}

class _PinGateState extends State<PinGate> {
  bool _checking = true;
  bool _unlocked = false;
  final _pinCtrl = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final unlocked = await widget.state.isUnlockedSession();
    setState(() {
      _unlocked = unlocked;
      _checking = false;
    });
  }

  Future<void> _submit() async {
    final ok = await widget.state.checkPin(_pinCtrl.text.trim());
    if (!mounted) return;
    if (ok) {
      await widget.state.markUnlocked();
      setState(() => _unlocked = true);
    } else {
      setState(() => _error = 'رمز الدخول غير صحيح.');
      _pinCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator(color: kOrange)));
    }
    if (_unlocked) return HomeShell(state: widget.state);
    return Scaffold(
      backgroundColor: kNavy,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('assets/icon.png', width: 110, height: 110),
              const SizedBox(height: 16),
              const Text('القرعة العادلة',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text('منظومة القرعة العقارية الذكية',
                  style: TextStyle(color: Colors.white70, fontSize: 15)),
              const SizedBox(height: 32),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    const Text('تسجيل الدخول',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    const Text('أدخل رمز الدخول (الافتراضي: 1234)',
                        style: TextStyle(color: kMidGrey, fontSize: 13)),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _pinCtrl,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 8,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(
                          hintText: '••••', counterText: ''),
                      onSubmitted: (_) => _submit(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!,
                          style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                          onPressed: _submit, child: const Text('دخول')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Home shell ----
class HomeShell extends StatefulWidget {
  final AppState state;
  const HomeShell({super.key, required this.state});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  late final List<Widget> _pages;
  static const _titles = [
    'لوحة التحكم',
    'الوحدات العقارية',
    'المساهمون',
    'الاستيراد والتحقق',
    'القرعة',
    'المبادلات',
    'التقارير',
    'سجل التدقيق',
    'الإعدادات',
  ];

  @override
  void initState() {
    super.initState();
    _pages = [
      DashboardScreen(state: widget.state, onNavigate: _go),
      UnitsScreen(state: widget.state),
      ContributorsScreen(state: widget.state),
      ImportScreen(state: widget.state),
      DrawScreen(state: widget.state),
      SwapsScreen(state: widget.state),
      ReportsScreen(state: widget.state),
      AuditScreen(state: widget.state),
      SettingsScreen(state: widget.state),
    ];
  }

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/icon.png', width: 30, height: 30),
                const SizedBox(width: 8),
                Text(_titles[_index]),
              ],
            ),
          ),
          drawer: Drawer(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                DrawerHeader(
                  decoration: const BoxDecoration(color: kNavy),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Image.asset('assets/icon.png', width: 56, height: 56),
                      const SizedBox(height: 10),
                      const Text('القرعة العادلة',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold)),
                      const Text('منظومة القرعة العقارية الذكية',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 13)),
                    ],
                  ),
                ),
                ...List.generate(_titles.length, (i) {
                  const icons = [
                    Icons.dashboard_outlined,
                    Icons.apartment_outlined,
                    Icons.people_outlined,
                    Icons.upload_file_outlined,
                    Icons.casino_outlined,
                    Icons.swap_horiz_outlined,
                    Icons.bar_chart_outlined,
                    Icons.history_outlined,
                    Icons.settings_outlined,
                  ];
                  return ListTile(
                    leading: Icon(icons[i],
                        color: _index == i ? kOrange : kNavy),
                    title: Text(_titles[i]),
                    selected: _index == i,
                    selectedTileColor: kOrange.withValues(alpha: 0.08),
                    onTap: () {
                      _go(i);
                      Navigator.pop(context);
                    },
                  );
                }),
              ],
            ),
          ),
          body: IndexedStack(index: _index, children: _pages),
        );
      },
    );
  }
}

// ---- Dashboard ----
class DashboardScreen extends StatelessWidget {
  final AppState state;
  final void Function(int) onNavigate;
  const DashboardScreen(
      {super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final allocatedUnits = state.approvedDraw?.allocations.length ?? 0;
    final allocatedContributors = <String>{};
    for (final a in state.approvedDraw?.allocations ?? <DrawAllocation>[]) {
      for (final i in a.items) {
        allocatedContributors.add(i.contributorId);
      }
    }
    final completion = state.units.isEmpty
        ? 0.0
        : allocatedUnits / state.units.length;
    final pendingComp = state.swaps
        .where((s) => s.compensationStatus == 'pending')
        .length;
    final completeDraws =
        state.draws.where((d) => d.status == DrawStatus.complete).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.approvedDraw != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.green[50],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.green),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified, color: Colors.green),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'القرعة المعتمدة: النسخة رقم ${state.approvedDraw!.number} — بصمة ${state.approvedDraw!.fingerprint.substring(0, 12)}…',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          if (!state.totalsMatch && state.units.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.red[50],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.red),
              ),
              child: Text(
                'تنبيه: إجمالي أسهم الوحدات (${fmtShares(state.totalUnitShares)}) لا يساوي إجمالي أسهم المساهمين (${fmtShares(state.totalContributorShares)}) — الفارق ${fmtShares(state.totalUnitShares - state.totalContributorShares)}. لا يمكن تشغيل القرعة قبل التطابق.',
                style: const TextStyle(color: Colors.red),
              ),
            ),
          const SectionTitle('المؤشرات'),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.9,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              StatCard(
                  label: 'المساهمون',
                  value: fmtInt(state.contributors.length),
                  icon: Icons.people_outlined),
              StatCard(
                  label: 'الوحدات',
                  value: fmtInt(state.units.length),
                  icon: Icons.apartment_outlined),
              StatCard(
                  label: 'إجمالي الأسهم',
                  value: fmtShares(state.totalContributorShares),
                  icon: Icons.pie_chart_outline,
                  color: kOrange),
              StatCard(
                  label: 'الوحدات المخصصة',
                  value: '$allocatedUnits / ${state.units.length}',
                  icon: Icons.check_circle_outlined,
                  color: Colors.green),
              StatCard(
                  label: 'المساهمون المخصصون',
                  value:
                      '${allocatedContributors.length} / ${state.contributors.length}',
                  icon: Icons.person_search_outlined,
                  color: Colors.green),
              StatCard(
                  label: 'نسبة اكتمال التوزيع',
                  value: '${(completion * 100).toStringAsFixed(0)}%',
                  icon: Icons.percent_outlined,
                  color: kOrange),
              StatCard(
                  label: 'نسخ القرعة الصحيحة',
                  value: fmtInt(completeDraws),
                  icon: Icons.casino_outlined),
              StatCard(
                  label: 'طلبات المبادلة',
                  value: fmtInt(state.swaps.length),
                  icon: Icons.swap_horiz_outlined),
              StatCard(
                  label: 'تعويضات معلقة',
                  value: fmtInt(pendingComp),
                  icon: Icons.account_balance_wallet_outlined,
                  color: pendingComp > 0 ? Colors.red : kNavy),
            ],
          ),
          const SectionTitle('إجراءات سريعة'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                  onPressed: () => onNavigate(1),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة وحدة')),
              ElevatedButton.icon(
                  onPressed: () => onNavigate(2),
                  icon: const Icon(Icons.person_add),
                  label: const Text('إضافة مساهم')),
              ElevatedButton.icon(
                  onPressed: () => onNavigate(3),
                  icon: const Icon(Icons.upload_file),
                  label: const Text('استيراد Excel')),
              ElevatedButton.icon(
                  onPressed: () => onNavigate(4),
                  icon: const Icon(Icons.casino),
                  label: const Text('تشغيل القرعة')),
            ],
          ),
          if (!state.demoLoaded) ...[
            const SectionTitle('ابدأ بسرعة'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('بيانات تجريبية جاهزة',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    const Text(
                        'برج تجريبي صغير: 8 وحدات و9 مساهمين بتوزيع صحيح كامل (450 سهماً)، لتجربة القرعة فوراً. يمكنك مسحها لاحقاً من الإعدادات.'),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () async {
                        await state.loadDemoData();
                        if (context.mounted) {
                          showMsg(context, 'تم تحميل البيانات التجريبية.');
                        }
                      },
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('تحميل البيانات التجريبية'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SectionTitle('قواعد التخصيص الحالية'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ruleRow('توزيع أسهم المساهم على أكثر من وحدة',
                      state.settings.splitAllowed),
                  _ruleRow('اشتراك أكثر من مساهم في وحدة واحدة',
                      state.settings.coOwnershipAllowed),
                  _ruleRow(
                      'الحد الأقصى للمشتركين في الوحدة: ${state.settings.maxCoOwners}',
                      true),
                  if (state.settings.isDefault)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'هذه إعدادات افتراضية مؤقتة (لم تُعتمد نهائياً بعد) — يمكن تغييرها من صفحة الإعدادات قبل القرعة.',
                        style: TextStyle(color: kOrange, fontSize: 13),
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

  Widget _ruleRow(String label, bool value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(value ? Icons.check_circle : Icons.cancel,
              color: value ? Colors.green : Colors.red, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}
