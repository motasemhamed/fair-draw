// Import + validation (spec §5) and the draw engine UI (spec §6, §7, §16).
import 'dart:io';

import 'package:file_picker/file_picker.dart';
// Framework split (Flutter 3.50): package:flutter/material.dart is deprecated
// in favour of package:material_ui — migration deferred; the import still works.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'excel_io.dart';
import 'models.dart';
import 'store.dart';
import 'widgets.dart';

Future<void> saveAndShare(
    BuildContext context, List<int> bytes, String filename) async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: filename);
  } catch (e) {
    if (context.mounted) showMsg(context, 'تعذر حفظ الملف: $e', error: true);
  }
}

// ---------------- Import ----------------
class ImportScreen extends StatefulWidget {
  final AppState state;
  const ImportScreen({super.key, required this.state});

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  ImportReport? _unitsReport;
  ImportReport? _contributorsReport;
  String? _unitsFileName;
  String? _contributorsFileName;
  bool _busy = false;

  Future<void> _pick(bool isUnits) async {
    setState(() => _busy = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv'],
        withData: true,
      );
      if (result == null || result.files.single.bytes == null) return;
      final file = result.files.single;
      final bytes = file.bytes!;
      final name = file.name;
      List<List<String>> rows;
      if (name.toLowerCase().endsWith('.csv')) {
        rows = parseCsv(String.fromCharCodes(bytes));
      } else {
        rows = parseXlsx(bytes);
      }
      final report =
          isUnits ? parseUnitsRows(rows) : parseContributorsRows(rows);
      setState(() {
        if (isUnits) {
          _unitsReport = report;
          _unitsFileName = name;
        } else {
          _contributorsReport = report;
          _contributorsFileName = name;
        }
      });
    } catch (e) {
      if (mounted) showMsg(context, 'تعذر قراءة الملف: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmImport(bool isUnits) async {
    final report = isUnits ? _unitsReport : _contributorsReport;
    if (report == null || report.hasErrors) return;
    final ok = await confirmDialog(
      context,
      'تأكيد الاستيراد',
      isUnits
          ? 'سيتم استبدال جميع الوحدات الحالية بـ ${report.units.length} وحدة من الملف. هل أنت متأكد؟'
          : 'سيتم استبدال جميع المساهمين الحاليين بـ ${report.contributors.length} مساهم من الملف. هل أنت متأكد؟',
    );
    if (!ok) return;
    if (isUnits) {
      await widget.state.replaceAllData(
        newUnits: report.units,
        newContributors: widget.state.contributors,
        details:
            'استيراد ${report.units.length} وحدة من ملف ${_unitsFileName ?? ''} — إجمالي الأسهم ${fmtShares(report.totalUnitShares)}.',
      );
      setState(() => _unitsReport = null);
    } else {
      await widget.state.replaceAllData(
        newUnits: widget.state.units,
        newContributors: report.contributors,
        details:
            'استيراد ${report.contributors.length} مساهم من ملف ${_contributorsFileName ?? ''} — إجمالي الأسهم ${fmtShares(report.totalContributorShares)}.',
      );
      setState(() => _contributorsReport = null);
    }
    if (mounted) showMsg(context, 'تم الاستيراد بنجاح.');
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.state.totalUnitShares;
    final c = widget.state.totalContributorShares;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('التحقق من إجمالي الأسهم',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('أسهم الوحدات: ${fmtShares(u)}'),
                  Text('أسهم المساهمين: ${fmtShares(c)}'),
                  Text(
                    'الفارق: ${fmtShares(u - c)}',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: u == c ? Colors.green : Colors.red),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.state.totalsMatch
                        ? 'الإجماليان متطابقان — يمكن تشغيل القرعة.'
                        : 'الإجماليان غير متطابقين — لا يمكن تشغيل القرعة الرسمية قبل التطابق.',
                    style: TextStyle(
                        color:
                            widget.state.totalsMatch ? Colors.green : Colors.red),
                  ),
                ],
              ),
            ),
          ),
          const SectionTitle('استيراد ملفات Excel'),
          if (_busy) const LinearProgressIndicator(color: kOrange),
          _importCard(
            title: 'ملف الوحدات العقارية',
            fileName: _unitsFileName,
            report: _unitsReport,
            onPick: () => _pick(true),
            onConfirm: () => _confirmImport(true),
            summary: _unitsReport == null
                ? null
                : 'الوحدات: ${_unitsReport!.units.length} — إجمالي الأسهم: ${fmtShares(_unitsReport!.totalUnitShares)}${_unitsReport!.skippedCount > 0 ? ' • تم تخطي ${_unitsReport!.skippedCount} صف' : ''}${_unitsReport!.warnings.isNotEmpty ? ' • تحذيرات: ${_unitsReport!.warnings.length}' : ''}',
          ),
          const SizedBox(height: 12),
          _importCard(
            title: 'ملف المساهمين',
            fileName: _contributorsFileName,
            report: _contributorsReport,
            onPick: () => _pick(false),
            onConfirm: () => _confirmImport(false),
            summary: _contributorsReport == null
                ? null
                : 'المساهمون: ${_contributorsReport!.contributors.length} — إجمالي الأسهم: ${fmtShares(_contributorsReport!.totalContributorShares)}${_contributorsReport!.skippedCount > 0 ? ' • تم تخطي ${_contributorsReport!.skippedCount} صف' : ''}${_contributorsReport!.warnings.isNotEmpty ? ' • تحذيرات: ${_contributorsReport!.warnings.length}' : ''}',
          ),
          const SectionTitle('قوالب Excel جاهزة'),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => saveAndShare(
                      context, buildUnitsTemplate(), 'units-template.xlsx'),
                  icon: const Icon(Icons.download),
                  label: const Text('قالب الوحدات'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => saveAndShare(context,
                      buildContributorsTemplate(), 'contributors-template.xlsx'),
                  icon: const Icon(Icons.download),
                  label: const Text('قالب المساهمين'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'تنبيه: الاستيراد يستبدل البيانات الحالية من نفس النوع. يتم تسجيل كل عملية استيراد في سجل التدقيق.',
            style: TextStyle(color: kMidGrey, fontSize: 13),
          ),
        ],
      ),
    );
  }

  /// Preview lines for the import card: name, effective shares, phone and
  /// address for contributors; number and shares for units (first 5 rows).
  List<Widget> _previewLines(ImportReport report) {
    if (report.contributors.isNotEmpty) {
      return report.contributors.take(5).map((c) {
        final parts = <String>[
          c.serial.isEmpty ? c.name : '${c.serial} — ${c.name}',
          '${fmtShares(c.shares)} سهم',
          if (c.phone.isNotEmpty) c.phone,
          if (c.address.isNotEmpty) c.address,
        ];
        return Text('• ${parts.join(' • ')}');
      }).toList();
    }
    return report.units.take(5).map((u) {
      return Text('• وحدة ${u.number} — ${u.typeLabel} — ${fmtShares(u.shares)} سهم');
    }).toList();
  }

  Widget _importCard({
    required String title,
    required String? fileName,
    required ImportReport? report,
    required VoidCallback onPick,
    required VoidCallback onConfirm,
    required String? summary,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              children: [
                ElevatedButton.icon(
                    onPressed: onPick,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('اختيار ملف (XLSX / CSV)')),
                if (fileName != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(fileName,
                          overflow: TextOverflow.ellipsis)),
                ],
              ],
            ),
            if (report != null) ...[
              const SizedBox(height: 10),
              if (summary != null)
                Text(summary, style: const TextStyle(fontWeight: FontWeight.bold)),
              if (report.errors.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('الأخطاء (${report.errors.length}):',
                    style: const TextStyle(
                        color: Colors.red, fontWeight: FontWeight.bold)),
                ...report.errors.map((e) => Text(
                    '• الصف ${e.row}: ${e.message}',
                    style: const TextStyle(color: Colors.red))),
              ],
              if (report.warnings.isNotEmpty) ...[
                const SizedBox(height: 6),
                const Text('التحذيرات:',
                    style: TextStyle(
                        color: Colors.orange, fontWeight: FontWeight.bold)),
                ...report.warnings.map((w) => Text('• $w',
                    style: const TextStyle(color: Colors.orange))),
              ],
              if (report.imported > 0) ...[
                const SizedBox(height: 6),
                const Text('معاينة (أول 5 صفوف):',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                ..._previewLines(report),
              ],
              if (report.skipped.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('صفوف تم تخطيها (${report.skipped.length}):',
                    style: const TextStyle(
                        color: kMidGrey, fontWeight: FontWeight.bold)),
                ...report.skipped
                    .take(10)
                    .map((s) => Text('• الصف ${s.row}: ${s.reason}',
                        style: const TextStyle(color: kMidGrey))),
                if (report.skipped.length > 10)
                  Text('… و${report.skipped.length - 10} صف آخر.',
                      style: const TextStyle(color: kMidGrey)),
              ],
              if (report.errors.isEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                      onPressed: onConfirm,
                      child: const Text('تأكيد الاستيراد')),
                ),
              ] else
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                      'يوجد أخطاء مؤثرة — صحح الملف وأعد المحاولة. لا يمكن الاستيراد قبل إصلاحها.',
                      style: TextStyle(color: Colors.red)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------- Draw ----------------
class DrawScreen extends StatefulWidget {
  final AppState state;
  const DrawScreen({super.key, required this.state});

  @override
  State<DrawScreen> createState() => _DrawScreenState();
}

class _DrawScreenState extends State<DrawScreen> {
  bool _running = false;
  String? _runMessage;
  final _selectedForCompare = <String>{};

  Future<void> _run() async {
    if (!widget.state.totalsMatch) {
      showMsg(context,
          'لا يمكن تشغيل القرعة: إجمالي الأسهم غير متطابق. راجع صفحة الاستيراد.',
          error: true);
      return;
    }
    setState(() {
      _running = true;
      _runMessage = null;
    });
    // Let the progress indicator paint before the (synchronous) solver runs.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final results = await widget.state.runDraw();
    if (!mounted) return;
    setState(() {
      _running = false;
      final first = results.first;
      if (first.status == DrawStatus.complete) {
        final complete =
            results.where((r) => r.status == DrawStatus.complete).length;
        _runMessage =
            'تم إنشاء $complete نسخة صحيحة مختلفة من القرعة.';
      } else {
        _runMessage = '${first.status.label}: ${first.message ?? ''}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final draws = [...widget.state.draws]..sort((a, b) => b.number.compareTo(a.number));
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('تشغيل محرك القرعة',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text('الوحدات: ${widget.state.units.length} • المساهمون: ${widget.state.contributors.length}'),
                  Text('إجمالي الأسهم: ${fmtShares(widget.state.totalUnitShares)} (وحدات) / ${fmtShares(widget.state.totalContributorShares)} (مساهمون)'),
                  Text('النسخ المطلوبة: ${widget.state.settings.versionsRequested} • المهلة: ${widget.state.settings.timeLimitSeconds} ثانية لكل نسخة'),
                  if (widget.state.settings.isDefault)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('إعدادات افتراضية مؤقتة — راجع صفحة الإعدادات قبل الاعتماد.',
                          style: TextStyle(color: kOrange, fontSize: 13)),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _running ? null : _run,
                      icon: const Icon(Icons.casino),
                      label: const Text('تشغيل القرعة'),
                    ),
                  ),
                  if (_running) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(color: kOrange),
                    const SizedBox(height: 6),
                    const Text('جارٍ البحث عن توزيع كامل وصحيح…',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kMidGrey)),
                  ],
                  if (_runMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(_runMessage!,
                        style: TextStyle(
                            color: _runMessage!.startsWith('تم إنشاء')
                                ? Colors.green
                                : Colors.red)),
                  ],
                ],
              ),
            ),
          ),
          const SectionTitle('نسخ القرعة'),
          if (draws.isEmpty)
            const EmptyState('لا توجد نسخ بعد. شغّل القرعة لإنشاء أول نسخة.',
                icon: Icons.casino_outlined),
          ...draws.map((d) => _drawCard(d)),
          if (_selectedForCompare.length == 2)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ElevatedButton.icon(
                onPressed: () {
                  final a = draws.firstWhere(
                      (d) => d.id == _selectedForCompare.first);
                  final b = draws.firstWhere(
                      (d) => d.id == _selectedForCompare.last);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => CompareScreen(
                            state: widget.state, first: a, second: b)),
                  );
                },
                icon: const Icon(Icons.compare_arrows),
                label: const Text('قارن بين النسختين المحددتين'),
              ),
            ),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'للمقارنة: حدد نسختين صحيحتين من القائمة أعلاه.',
              style: TextStyle(color: kMidGrey, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _drawCard(DrawVersion d) {
    final color = switch (d.status) {
      DrawStatus.complete => Colors.green,
      DrawStatus.noSolution => Colors.red,
      DrawStatus.timeout => Colors.orange,
      DrawStatus.dataError => Colors.red,
    };
    final selected = _selectedForCompare.contains(d.id);
    return Card(
      color: d.approved ? Colors.green[50] : null,
      child: ListTile(
        leading: Checkbox(
          value: selected,
          onChanged: d.status == DrawStatus.complete
              ? (v) {
                  setState(() {
                    if (v == true) {
                      if (_selectedForCompare.length >= 2) {
                        _selectedForCompare.remove(_selectedForCompare.first);
                      }
                      _selectedForCompare.add(d.id);
                    } else {
                      _selectedForCompare.remove(d.id);
                    }
                  });
                }
              : null,
        ),
        title: Text(
            'القرعة رقم ${d.number}${d.approved ? ' — المعتمدة رسمياً ✓' : ''}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StatusChip(d.status.label, color),
            const SizedBox(height: 4),
            Text('البذرة: ${d.seed} • المحاولات: ${fmtInt(d.attempts)} • ${fmtDateTime(d.startedAt)}'),
            if (d.fingerprint.isNotEmpty)
              Text('البصمة: ${d.fingerprint.substring(0, 16)}…',
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            if (d.message != null && d.status != DrawStatus.complete)
              Text(d.message!, style: const TextStyle(color: Colors.red)),
          ],
        ),
        isThreeLine: true,
        onTap: d.status == DrawStatus.complete
            ? () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) =>
                          DrawDetailScreen(state: widget.state, draw: d)),
                )
            : null,
      ),
    );
  }
}

// ---------------- Draw detail ----------------
class DrawDetailScreen extends StatelessWidget {
  final AppState state;
  final DrawVersion draw;
  const DrawDetailScreen(
      {super.key, required this.state, required this.draw});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('القرعة رقم ${draw.number}')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StatusChip(draw.status.label, Colors.green),
                    const SizedBox(height: 8),
                    Text('البذرة: ${draw.seed}'),
                    Text('الخوارزمية: ${draw.algorithmVersion}'),
                    Text('بدأت: ${fmtDateTime(draw.startedAt)}'),
                    Text('انتهت: ${fmtDateTime(draw.finishedAt)}'),
                    Text('المحاولات: ${fmtInt(draw.attempts)}'),
                    const Text('البصمة الرقمية (SHA-256):',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    SelectableText(draw.fingerprint,
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 12)),
                    const SizedBox(height: 12),
                    if (!draw.approved)
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            final ok = await confirmDialog(
                                context,
                                'اعتماد القرعة',
                                'سيتم اعتماد النسخة رقم ${draw.number} رسمياً وقفلها. النسخ الأخرى تبقى محفوظة للمقارنة. هل أنت متأكد؟');
                            if (ok) {
                              await state.approveDraw(draw.id);
                              if (context.mounted) {
                                showMsg(context, 'تم اعتماد القرعة رقم ${draw.number}.');
                                Navigator.pop(context);
                              }
                            }
                          },
                          icon: const Icon(Icons.verified),
                          label: const Text('اعتماد هذه النسخة رسمياً'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SectionTitle('تخصيص الوحدات'),
            ...draw.allocations.map((alloc) {
              final unit = state.unitById(alloc.unitId);
              if (unit == null) return const SizedBox.shrink();
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                                'وحدة ${unit.number} — ${unit.typeLabel}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 15)),
                          ),
                          Text('${fmtShares(alloc.totalShares)} / ${fmtShares(unit.shares)} سهم',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ...alloc.items.map((item) {
                        final c = state.contributorById(item.contributorId);
                        final pct = unit.shares > 0
                            ? item.shares * 100 / unit.shares
                            : 0;
                        final val = unit.valuePerShare * item.shares;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Expanded(
                                  child: Text(c?.name ?? 'مساهم غير معروف')),
                              Text(
                                  '${fmtShares(item.shares)} سهم (${pct.toStringAsFixed(1)}%) — ${fmtMoney(val)}'),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              );
            }),
            const SectionTitle('تخصيص كل مساهم'),
            ...state.contributors.map((c) {
              var shares = 0;
              final lines = <String>[];
              for (final alloc in draw.allocations) {
                for (final item in alloc.items) {
                  if (item.contributorId == c.id) {
                    shares += item.shares;
                    final u = state.unitById(alloc.unitId);
                    if (u != null) lines.add('وحدة ${u.number}: ${fmtShares(item.shares)} سهم');
                  }
                }
              }
              return Card(
                child: ListTile(
                  title: Text(c.name),
                  subtitle: Text(lines.join(' • ')),
                  trailing: Text('${fmtShares(shares)} / ${fmtShares(c.shares)} سهم',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

// ---------------- Compare ----------------
class CompareScreen extends StatelessWidget {
  final AppState state;
  final DrawVersion first;
  final DrawVersion second;
  const CompareScreen(
      {super.key, required this.state, required this.first, required this.second});

  @override
  Widget build(BuildContext context) {
    final allUnitIds = <String>{
      ...first.allocations.map((a) => a.unitId),
      ...second.allocations.map((a) => a.unitId),
    };
    var diffCount = 0;
    final rows = <Widget>[];
    for (final unitId in allUnitIds) {
      final unit = state.unitById(unitId);
      if (unit == null) continue;
      String describe(DrawVersion d) {
        final alloc = d.allocations
            .where((a) => a.unitId == unitId)
            .toList();
        if (alloc.isEmpty) return '—';
        return alloc.first.items
            .map((i) =>
                '${state.contributorById(i.contributorId)?.name ?? '?'} (${fmtShares(i.shares)})')
            .join(' + ');
      }

      final a = describe(first);
      final b = describe(second);
      final differs = a != b;
      if (differs) diffCount++;
      rows.add(Card(
        color: differs ? Colors.orange[50] : null,
        child: ListTile(
          title: Text('وحدة ${unit.number} — ${unit.typeLabel}'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('النسخة ${first.number}: $a'),
              Text('النسخة ${second.number}: $b'),
              if (differs)
                const Text('مختلفة',
                    style: TextStyle(
                        color: kOrange, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ));
    }
    return Scaffold(
      appBar: AppBar(
          title: Text('مقارنة النسختين ${first.number} و ${second.number}')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'الوحدات المختلفة: $diffCount من ${allUnitIds.length} — النسختان ${first.fingerprint == second.fingerprint ? 'متطابقتان' : 'مختلفتان'}.',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            ...rows,
          ],
        ),
      ),
    );
  }
}
