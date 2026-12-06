// Swap system (spec §9): equal-share swaps, compensation from official
// values, two-party approval, compensation ledger. The approved draw is
// never modified; a swap is an independent transaction linked to it.
// Framework split (Flutter 3.50): package:flutter/material.dart is deprecated
// in favour of package:material_ui — migration deferred; the import still works.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'models.dart';
import 'store.dart';
import 'widgets.dart';

class SwapsScreen extends StatefulWidget {
  final AppState state;
  const SwapsScreen({super.key, required this.state});

  @override
  State<SwapsScreen> createState() => _SwapsScreenState();
}

class _SwapsScreenState extends State<SwapsScreen> {
  @override
  Widget build(BuildContext context) {
    final swaps = [...widget.state.swaps]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final draw = widget.state.approvedDraw;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: draw == null
            ? () => showMsg(context,
                'لا توجد قرعة معتمدة بعد — اعتمد نسخة من صفحة القرعة أولاً.',
                error: true)
            : _createSwap,
        icon: const Icon(Icons.swap_horiz),
        label: const Text('طلب مبادلة جديد'),
      ),
      body: swaps.isEmpty
          ? const EmptyState(
              'لا توجد طلبات مبادلة بعد.\nالمبادلة تتم بين حصص متساوية في عدد الأسهم، ويُحسب الفرق المالي وفق التقييم الرسمي المعتمد.',
              icon: Icons.swap_horiz_outlined)
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: swaps.length,
              itemBuilder: (ctx, i) => _swapCard(swaps[i]),
            ),
    );
  }

  Widget _swapCard(SwapRequest s) {
    final from = widget.state.contributorById(s.fromContributorId);
    final to = widget.state.contributorById(s.toContributorId);
    final fromUnit = widget.state.unitById(s.fromUnitId);
    final toUnit = widget.state.unitById(s.toUnitId);
    final statusColor = switch (s.status) {
      'completed' => Colors.green,
      'approved' => Colors.blue,
      'rejected' => Colors.red,
      _ => Colors.orange,
    };
    final statusLabel = switch (s.status) {
      'completed' => 'مكتملة',
      'approved' => 'معتمدة — بانتظار السداد',
      'rejected' => 'مرفوضة',
      _ => 'بانتظار الموافقات',
    };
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
                    '${from?.name ?? '?'} ⇄ ${to?.name ?? '?'} — ${fmtShares(s.shares)} سهم',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                StatusChip(statusLabel, statusColor),
              ],
            ),
            const SizedBox(height: 6),
            Text('وحدة ${fromUnit?.number ?? '?'} ← ${toUnit?.number ?? '?'}'),
            Text('قيمة حصة الأول: ${fmtMoney(s.fromValue)}'),
            Text('قيمة حصة الثاني: ${fmtMoney(s.toValue)}'),
            Text(
              s.difference < 0.01
                  ? 'القيمتان متساويتان — مبادلة بدون تعويض.'
                  : 'الفرق المالي: ${fmtMoney(s.difference)} — المستحق: ${widget.state.contributorById(s.compensatedPartyId)?.name ?? ''}',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: s.difference < 0.01 ? Colors.green : kOrange),
            ),
            Text('السداد: ${switch (s.compensationStatus) {
              'paid' => 'تم السداد ✓',
              'pending' => 'معلّق',
              _ => 'لا يوجد تعويض',
            }}'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SwitchListTile(
                    title: Text('موافقة ${from?.name ?? 'الطرف الأول'}',
                        style: const TextStyle(fontSize: 13)),
                    value: s.fromApproved,
                    onChanged: s.status == 'pending'
                        ? (v) => widget.state
                            .setSwapApproval(s.id, true, v)
                        : null,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                Expanded(
                  child: SwitchListTile(
                    title: Text('موافقة ${to?.name ?? 'الطرف الثاني'}',
                        style: const TextStyle(fontSize: 13)),
                    value: s.toApproved,
                    onChanged: s.status == 'pending'
                        ? (v) => widget.state
                            .setSwapApproval(s.id, false, v)
                        : null,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                if (s.status == 'pending')
                  TextButton(
                    onPressed: () async {
                      final ok = await confirmDialog(context, 'رفض المبادلة',
                          'سيتم رفض طلب المبادلة. هل أنت متأكد؟');
                      if (ok) widget.state.setSwapStatus(s.id, 'rejected');
                    },
                    child: const Text('رفض',
                        style: TextStyle(color: Colors.red)),
                  ),
                if (s.status == 'approved' &&
                    s.compensationStatus == 'pending')
                  ElevatedButton(
                    onPressed: () async {
                      final ok = await confirmDialog(context, 'تسجيل السداد',
                          'تأكيد سداد التعويض ${fmtMoney(s.difference)} للمستحق؟ سيتم إغلاق المبادلة كمكتملة.');
                      if (ok) widget.state.setCompensationPaid(s.id, true);
                    },
                    child: const Text('تسجيل سداد التعويض'),
                  ),
                if (s.status == 'approved' && s.compensationStatus == 'none')
                  ElevatedButton(
                    onPressed: () =>
                        widget.state.setSwapStatus(s.id, 'completed'),
                    child: const Text('إتمام المبادلة'),
                  ),
              ],
            ),
            Text(fmtDateTime(s.createdAt),
                style: const TextStyle(color: kMidGrey, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Future<void> _createSwap() async {
    final draw = widget.state.approvedDraw!;
    // Contributor -> their units in the approved draw.
    Map<String, RealEstateUnit> unitsOf(String contributorId) {
      final map = <String, RealEstateUnit>{};
      for (final alloc in draw.allocations) {
        if (alloc.items.any((i) => i.contributorId == contributorId)) {
          final u = widget.state.unitById(alloc.unitId);
          if (u != null) map[u.id] = u;
        }
      }
      return map;
    }

    int holding(String contributorId, String unitId) {
      var sum = 0;
      for (final a in draw.allocations) {
        if (a.unitId != unitId) continue;
        for (final i in a.items) {
          if (i.contributorId == contributorId) sum += i.shares;
        }
      }
      return sum;
    }

    String? fromId;
    String? toId;
    String? fromUnitId;
    String? toUnitId;
    final sharesCtrl = TextEditingController();
    String? preview;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void recompute() {
            preview = null;
            if (fromId == null || toId == null || fromUnitId == null ||
                toUnitId == null) {
              return;
            }
            final shD = tryParseShares(sharesCtrl.text);
            final sh = shD == null ? 0 : scaleShares(shD);
            if (sh <= 0) return;
            final err = widget.state.validateSwap(
              fromContributorId: fromId!,
              toContributorId: toId!,
              fromUnitId: fromUnitId!,
              toUnitId: toUnitId!,
              shares: sh,
            );
            if (err != null) {
              preview = 'خطأ: $err';
              return;
            }
            final fu = widget.state.unitById(fromUnitId!)!;
            final tu = widget.state.unitById(toUnitId!)!;
            final fv = fu.valuePerShare * sh;
            final tv = tu.valuePerShare * sh;
            final diff = (fv - tv).abs();
            preview = diff < 0.01
                ? 'القيمتان متساويتان — مبادلة بدون تعويض مالي.'
                : 'قيمة حصة الأول: ${fmtMoney(fv)} • قيمة حصة الثاني: ${fmtMoney(tv)}\nالفرق: ${fmtMoney(diff)} — المستحق: ${fv > tv ? widget.state.contributorById(toId!)?.name : widget.state.contributorById(fromId!)?.name}';
          }

          DropdownButtonFormField<String> contributorDrop(
              String label, String? value, void Function(String?) onChanged) {
            return DropdownButtonFormField<String>(
              initialValue: value,
              decoration: InputDecoration(labelText: label),
              items: widget.state.contributors
                  .map((c) => DropdownMenuItem(
                      value: c.id, child: Text('${c.name} (${fmtShares(c.shares)} سهم)')))
                  .toList(),
              onChanged: (v) {
                onChanged(v);
                setD(recompute);
              },
            );
          }

          DropdownButtonFormField<String> unitDrop(
              String label, String? contributorId, String? value,
              void Function(String?) onChanged) {
            final units = contributorId == null
                ? <RealEstateUnit>[]
                : unitsOf(contributorId).values.toList();
            return DropdownButtonFormField<String>(
              initialValue: value,
              decoration: InputDecoration(labelText: label),
              items: units
                  .map((u) => DropdownMenuItem(
                      value: u.id,
                      child: Text(
                          'وحدة ${u.number} — يملك فيها ${fmtShares(holding(contributorId!, u.id))} سهم')))
                  .toList(),
              onChanged: (v) {
                onChanged(v);
                setD(recompute);
              },
            );
          }

          return AlertDialog(
            title: const Text('طلب مبادلة جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  contributorDrop('الطرف الأول', fromId, (v) {
                    fromId = v;
                    fromUnitId = null;
                  }),
                  const SizedBox(height: 8),
                  unitDrop('وحدة الطرف الأول', fromId, fromUnitId,
                      (v) => fromUnitId = v),
                  const SizedBox(height: 12),
                  contributorDrop('الطرف الثاني', toId, (v) {
                    toId = v;
                    toUnitId = null;
                  }),
                  const SizedBox(height: 8),
                  unitDrop('وحدة الطرف الثاني', toId, toUnitId,
                      (v) => toUnitId = v),
                  const SizedBox(height: 8),
                  TextField(
                    controller: sharesCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'عدد الأسهم محل المبادلة * (يسمح بالكسور)'),
                    onChanged: (_) => setD(recompute),
                  ),
                  if (preview != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: kLightGrey,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(preview!),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: () async {
                  if (fromId == null || toId == null || fromUnitId == null ||
                      toUnitId == null) {
                    showMsg(context, 'اختر الطرفين والوحدتين أولاً.',
                        error: true);
                    return;
                  }
                  final shD = tryParseShares(sharesCtrl.text);
                  final sh = shD == null ? 0 : scaleShares(shD);
                  if (sh <= 0) {
                    showMsg(context, 'أدخل عدد أسهم صحيحاً أكبر من صفر.',
                        error: true);
                    return;
                  }
                  final err = widget.state.validateSwap(
                    fromContributorId: fromId!,
                    toContributorId: toId!,
                    fromUnitId: fromUnitId!,
                    toUnitId: toUnitId!,
                    shares: sh,
                  );
                  if (err != null) {
                    showMsg(context, err, error: true);
                    return;
                  }
                  await widget.state.createSwap(
                    fromContributorId: fromId!,
                    toContributorId: toId!,
                    fromUnitId: fromUnitId!,
                    toUnitId: toUnitId!,
                    shares: sh,
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                },
                child: const Text('إنشاء الطلب'),
              ),
            ],
          );
        },
      ),
    );
    if (created == true && mounted) {
      showMsg(context, 'تم إنشاء طلب المبادلة — بانتظار موافقة الطرفين.');
    }
  }
}
