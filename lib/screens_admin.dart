// Reports (spec §11), append-only audit log (§13), Settings (§6 rules).
// Framework split (Flutter 3.50): package:flutter/material.dart is deprecated
// in favour of package:material_ui — migration deferred; the import still works.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'excel_io.dart';
import 'models.dart';
import 'screens_draw.dart' show saveAndShare;
import 'store.dart';
import 'widgets.dart';

// ---------------- Reports ----------------
class ReportsScreen extends StatelessWidget {
  final AppState state;
  const ReportsScreen({super.key, required this.state});

  Future<void> _exportAll(BuildContext context) async {
    final bytes = buildFullExport(
      units: state.units,
      contributors: state.contributors,
      draws: state.draws,
      swaps: state.swaps,
      unitNumber: (id) => state.unitById(id)?.number ?? id,
      contributorName: (id) => state.contributorById(id)?.name ?? id,
    );
    await saveAndShare(context, bytes, 'quraa-report.xlsx');
  }

  @override
  Widget build(BuildContext context) {
    final draw = state.approvedDraw;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            onPressed: () => _exportAll(context),
            icon: const Icon(Icons.file_download),
            label: const Text('تصدير التقرير الشامل (Excel)'),
          ),
          const SectionTitle('تقرير تخصيصات كل مساهم'),
          if (draw == null)
            const Card(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد قرعة معتمدة بعد.')))
          else
            ...state.contributors.map((c) {
              var shares = 0;
              var value = 0.0;
              final lines = <String>[];
              for (final alloc in draw.allocations) {
                for (final item in alloc.items) {
                  if (item.contributorId == c.id) {
                    shares += item.shares;
                    final u = state.unitById(alloc.unitId);
                    if (u != null) {
                      value += u.valuePerShare * item.shares;
                      lines.add('وحدة ${u.number}: ${fmtShares(item.shares)} سهم');
                    }
                  }
                }
              }
              return Card(
                child: ListTile(
                  title: Text(c.name),
                  subtitle: Text(lines.isEmpty
                      ? 'بلا تخصيص'
                      : lines.join(' • ')),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${fmtShares(shares)} / ${fmtShares(c.shares)} سهم',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(fmtMoney(value),
                          style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              );
            }),
          const SectionTitle('تقرير المساهمين المشتركين في كل وحدة'),
          if (draw == null)
            const Card(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد قرعة معتمدة بعد.')))
          else
            ...draw.allocations.map((alloc) {
              final unit = state.unitById(alloc.unitId);
              if (unit == null) return const SizedBox.shrink();
              final owners = alloc.items
                  .map((i) =>
                      '${state.contributorById(i.contributorId)?.name ?? '?'} (${fmtShares(i.shares)} سهم — ${unit.shares > 0 ? (i.shares * 100 / unit.shares).toStringAsFixed(1) : '0'}%)')
                  .join('\n');
              return Card(
                child: ListTile(
                  title: Text('وحدة ${unit.number} — ${unit.typeLabel}'),
                  subtitle: Text(owners),
                  trailing: Text('${fmtShares(alloc.totalShares)} سهم',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              );
            }),
          const SectionTitle('تقرير التعويضات المالية'),
          if (state.swaps.isEmpty)
            const Card(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد مبادلات أو تعويضات مسجلة.')))
          else
            ...state.swaps.map((s) {
              final to = state.contributorById(s.compensatedPartyId);
              return Card(
                child: ListTile(
                  title: Text(
                      '${state.contributorById(s.fromContributorId)?.name} ⇄ ${state.contributorById(s.toContributorId)?.name}'),
                  subtitle: Text(
                      'الفرق: ${fmtMoney(s.difference)} — المستحق: ${to?.name ?? 'لا يوجد'}'),
                  trailing: StatusChip(
                      s.compensationStatus == 'paid'
                          ? 'تم السداد'
                          : s.compensationStatus == 'pending'
                              ? 'معلّق'
                              : 'لا يوجد',
                      s.compensationStatus == 'paid'
                          ? Colors.green
                          : Colors.orange),
                ),
              );
            }),
          const SectionTitle('تقرير نسخ القرعة'),
          if (state.draws.isEmpty)
            const Card(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد نسخ قرعة بعد.')))
          else
            ...state.draws.map((d) => Card(
                  child: ListTile(
                    title: Text('القرعة رقم ${d.number}'),
                    subtitle: Text(
                        '${d.status.label} • البذرة ${d.seed} • ${fmtDateTime(d.startedAt)}'),
                    trailing: Text(
                        d.fingerprint.isEmpty
                            ? '—'
                            : d.fingerprint.substring(0, 8),
                        style: const TextStyle(fontFamily: 'monospace')),
                  ),
                )),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'ملاحظة: تقارير PDF بالعربية غير متوفرة في هذه النسخة (تشكيل الحروف العربية في ملفات PDF يحتاج مكتبة تشكيل إضافية) — التقارير متاحة كاملة بصيغة Excel وCSV وعلى الشاشة.',
              style: TextStyle(color: kMidGrey, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Audit log ----------------
class AuditScreen extends StatelessWidget {
  final AppState state;
  const AuditScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final entries = [...state.audit]
      ..sort((a, b) => b.at.compareTo(a.at));
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          color: kLightGrey,
          child: const Text(
            'سجل تدقيق غير قابل للتعديل أو الحذف من الواجهة — كل عملية تُسجل باسم منفذها ووقتها.',
            style: TextStyle(fontSize: 13),
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? const EmptyState('لا توجد عمليات مسجلة بعد.',
                  icon: Icons.history_outlined)
              : ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (ctx, i) {
                    final e = entries[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: const Icon(Icons.history, color: kNavy),
                        title: Text(e.action),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.details),
                            if (e.oldValue != null)
                              Text('قبل: ${e.oldValue}',
                                  style:
                                      const TextStyle(color: kMidGrey)),
                            if (e.newValue != null)
                              Text('بعد: ${e.newValue}',
                                  style:
                                      const TextStyle(color: kMidGrey)),
                            Text(fmtDateTime(e.at),
                                style: const TextStyle(
                                    color: kMidGrey, fontSize: 12)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ---------------- Settings ----------------
class SettingsScreen extends StatefulWidget {
  final AppState state;
  const SettingsScreen({super.key, required this.state});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final s = widget.state.settings;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('قواعد التخصيص'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('توزيع أسهم المساهم على أكثر من وحدة'),
                  subtitle: const Text(
                      'إذا أُغلق: تُخصص أسهم المساهم كاملة في وحدة واحدة فقط.'),
                  value: s.splitAllowed,
                  onChanged: (v) async {
                    final ns = DrawSettings.fromJson(s.toJson())
                      ..splitAllowed = v
                      ..isDefault = false;
                    await widget.state.updateSettings(ns);
                  },
                ),
                SwitchListTile(
                  title:
                      const Text('اشتراك أكثر من مساهم في وحدة واحدة'),
                  subtitle: const Text(
                      'إذا أُغلق: كل وحدة يملكها مساهم واحد فقط.'),
                  value: s.coOwnershipAllowed,
                  onChanged: (v) async {
                    final ns = DrawSettings.fromJson(s.toJson())
                      ..coOwnershipAllowed = v
                      ..isDefault = false;
                    await widget.state.updateSettings(ns);
                  },
                ),
                ListTile(
                  title: const Text('الحد الأقصى للمشتركين في الوحدة'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: s.maxCoOwners > 1
                            ? () async {
                                final ns = DrawSettings.fromJson(s.toJson())
                                  ..maxCoOwners = s.maxCoOwners - 1
                                  ..isDefault = false;
                                await widget.state.updateSettings(ns);
                              }
                            : null,
                      ),
                      Text('${s.maxCoOwners}',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: () async {
                          final ns = DrawSettings.fromJson(s.toJson())
                            ..maxCoOwners = s.maxCoOwners + 1
                            ..isDefault = false;
                          await widget.state.updateSettings(ns);
                        },
                      ),
                    ],
                  ),
                ),
                ListTile(
                  title: const Text('مهلة البحث لكل نسخة (ثوانٍ)'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: s.timeLimitSeconds > 5
                            ? () async {
                                final ns = DrawSettings.fromJson(s.toJson())
                                  ..timeLimitSeconds = s.timeLimitSeconds - 5
                                  ..isDefault = false;
                                await widget.state.updateSettings(ns);
                              }
                            : null,
                      ),
                      Text('${s.timeLimitSeconds}',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: () async {
                          final ns = DrawSettings.fromJson(s.toJson())
                            ..timeLimitSeconds = s.timeLimitSeconds + 5
                            ..isDefault = false;
                          await widget.state.updateSettings(ns);
                        },
                      ),
                    ],
                  ),
                ),
                ListTile(
                  title: const Text('عدد نسخ القرعة المطلوبة'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: s.versionsRequested > 1
                            ? () async {
                                final ns = DrawSettings.fromJson(s.toJson())
                                  ..versionsRequested = s.versionsRequested - 1
                                  ..isDefault = false;
                                await widget.state.updateSettings(ns);
                              }
                            : null,
                      ),
                      Text('${s.versionsRequested}',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: s.versionsRequested < 10
                            ? () async {
                                final ns = DrawSettings.fromJson(s.toJson())
                                  ..versionsRequested = s.versionsRequested + 1
                                  ..isDefault = false;
                                await widget.state.updateSettings(ns);
                              }
                            : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (s.isDefault)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'هذه إعدادات افتراضية مؤقتة (القسم 20 من المواصفات) — لم تُعتمد نهائياً بعد. أي تغيير أعلاه يلغي صفة "افتراضي" ويُسجل في سجل التدقيق.',
                style: TextStyle(color: kOrange, fontSize: 13),
              ),
            ),
          const SectionTitle('الأمان'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.lock_outlined, color: kNavy),
              title: const Text('تغيير رمز الدخول (PIN)'),
              subtitle: const Text('الرمز الحالي الافتراضي: 1234'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => _changePin(),
            ),
          ),
          const SectionTitle('البيانات'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading:
                      const Icon(Icons.play_arrow_outlined, color: kNavy),
                  title: const Text('تحميل البيانات التجريبية'),
                  subtitle:
                      const Text('برج تجريبي: 8 وحدات و9 مساهمين (450 سهماً).'),
                  onTap: () async {
                    final ok = await confirmDialog(context, 'تحميل البيانات التجريبية',
                        'سيتم استبدال الوحدات والمساهمين الحاليين بالبيانات التجريبية. هل أنت متأكد؟');
                    if (ok) {
                      await widget.state.loadDemoData();
                      if (context.mounted) showMsg(context, 'تم تحميل البيانات التجريبية.');
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_forever_outlined,
                      color: Colors.red),
                  title: const Text('مسح جميع البيانات',
                      style: TextStyle(color: Colors.red)),
                  subtitle: const Text(
                      'يمسح الوحدات والمساهمين والقرعات والمبادلات (سجل التدقيق يبقى).'),
                  onTap: () async {
                    final ok = await confirmDialog(context, 'مسح جميع البيانات',
                        'هذا الإجراء لا يمكن التراجع عنه. هل أنت متأكد تماماً؟',
                        okLabel: 'مسح الكل');
                    if (ok) {
                      await widget.state.clearAll();
                      if (context.mounted) showMsg(context, 'تم مسح جميع البيانات.');
                    }
                  },
                ),
              ],
            ),
          ),
          const SectionTitle('عن التطبيق'),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('القرعة العادلة — الإصدار 1.0.0',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  SizedBox(height: 6),
                  Text(
                      'منظومة القرعة العقارية الذكية. النسخة الأولى تعمل محلياً بالكامل على الجهاز (بدون خادم): إدارة الوحدات والمساهمين، استيراد Excel، محرك قرعة دقيق (حل كامل أو إثبات عدم وجود حل)، نسخ متعددة ببصمة SHA-256، مبادلات وتعويضات، تقارير Excel، وسجل تدقيق.'),
                  SizedBox(height: 6),
                  Text(
                      'ما لم يُنفذ بعد في هذه النسخة: خادم خلفي وقاعدة بيانات PostgreSQL، صلاحيات متعددة المستخدمين على الخادم، وتقارير PDF بالعربية.',
                      style: TextStyle(color: kMidGrey, fontSize: 13)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _changePin() async {
    final c1 = TextEditingController();
    final c2 = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تغيير رمز الدخول'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: c1,
                keyboardType: TextInputType.number,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'الرمز الجديد (4 أرقام على الأقل)')),
            const SizedBox(height: 8),
            TextField(
                controller: c2,
                keyboardType: TextInputType.number,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'تأكيد الرمز الجديد')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () {
              if (c1.text.trim().length < 4 || c1.text != c2.text) {
                showMsg(context, 'الرمزان غير متطابقين أو أقل من 4 أرقام.',
                    error: true);
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.state.setPin(c1.text.trim());
      if (mounted) showMsg(context, 'تم تغيير رمز الدخول.');
    }
  }
}
