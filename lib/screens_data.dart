// Units + Contributors management screens (spec §3, §4).
// Framework split (Flutter 3.50): package:flutter/material.dart is deprecated
// in favour of package:material_ui — migration deferred; the import still works.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'models.dart';
import 'store.dart';
import 'widgets.dart';

// ---------------- Units ----------------
class UnitsScreen extends StatefulWidget {
  final AppState state;
  const UnitsScreen({super.key, required this.state});

  @override
  State<UnitsScreen> createState() => _UnitsScreenState();
}

class _UnitsScreenState extends State<UnitsScreen> {
  String _query = '';
  String _typeFilter = 'all';

  List<RealEstateUnit> get _filtered {
    return widget.state.units.where((u) {
      if (_typeFilter != 'all' && u.type != _typeFilter) return false;
      if (_query.isEmpty) return true;
      final q = _query.trim();
      return u.number.contains(q) ||
          u.facade.contains(q) ||
          u.location.contains(q) ||
          u.description.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editUnit(null),
        icon: const Icon(Icons.add),
        label: const Text('وحدة جديدة'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'بحث برقم الوحدة أو الواجهة أو الموقع…',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _chip('الكل', 'all'),
                _chip('محلات تجارية', 'shop'),
                _chip('شقق سكنية', 'apartment'),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              children: [
                Text('${list.length} وحدة — إجمالي الأسهم: ${fmtShares(list.fold(0, (s, u) => s + u.shares))}'),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyState('لا توجد وحدات مطابقة. أضف وحدة جديدة أو استورد من Excel.')
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final u = list[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                u.type == 'shop' ? kOrange : kNavy,
                            child: Icon(
                                u.type == 'shop'
                                    ? Icons.storefront
                                    : Icons.apartment,
                                color: Colors.white),
                          ),
                          title: Text(
                              'وحدة ${u.number} — ${u.typeLabel}${u.isExcluded ? ' (مستثناة)' : ''}'),
                          subtitle: Text(
                              'الدور ${u.floor} • ${u.area} م² • ${u.facade} • ${fmtMoney(u.value)}'),
                          trailing: Text('${fmtShares(u.shares)} سهم',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15)),
                          onTap: () => _editUnit(u),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, String value) {
    final selected = _typeFilter == value;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: kOrange.withValues(alpha: 0.25),
        onSelected: (_) => setState(() => _typeFilter = value),
      ),
    );
  }

  Future<void> _editUnit(RealEstateUnit? existing) async {
    final number = TextEditingController(text: existing?.number ?? '');
    final floor = TextEditingController(
        text: existing == null ? '0' : existing.floor.toString());
    final area = TextEditingController(
        text: existing == null ? '' : existing.area.toString());
    final facade = TextEditingController(text: existing?.facade ?? '');
    final location = TextEditingController(text: existing?.location ?? '');
    final value = TextEditingController(
        text: existing == null ? '' : existing.value.toString());
    final ppm = TextEditingController(
        text: existing?.pricePerM2?.toString() ?? '');
    final shares = TextEditingController(
        text: existing == null ? '' : fmtShares(existing.shares));
    final desc = TextEditingController(text: existing?.description ?? '');
    final notes = TextEditingController(text: existing?.notes ?? '');
    var type = existing?.type ?? 'apartment';
    var excluded = existing?.isExcluded ?? false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'وحدة جديدة' : 'تعديل وحدة ${existing.number}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: number,
                    decoration: const InputDecoration(labelText: 'رقم الوحدة *')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'النوع'),
                  items: const [
                    DropdownMenuItem(value: 'shop', child: Text('محل تجاري')),
                    DropdownMenuItem(value: 'apartment', child: Text('شقة سكنية')),
                  ],
                  onChanged: (v) => setD(() => type = v ?? 'apartment'),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: floor,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'الدور'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: area,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'المساحة (م²)'))),
                ]),
                const SizedBox(height: 8),
                TextField(controller: facade,
                    decoration: const InputDecoration(labelText: 'الواجهة')),
                const SizedBox(height: 8),
                TextField(controller: location,
                    decoration: const InputDecoration(labelText: 'الموقع')),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: value,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'القيمة (ج.م.) *'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: ppm,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'سعر المتر'))),
                ]),
                const SizedBox(height: 8),
                TextField(controller: shares,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'عدد الأسهم * (يسمح بالكسور، مثال: 3.372)')),
                const SizedBox(height: 8),
                TextField(controller: desc,
                    decoration: const InputDecoration(labelText: 'الوصف')),
                const SizedBox(height: 8),
                TextField(controller: notes,
                    decoration: const InputDecoration(labelText: 'ملاحظات إدارية')),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('مستثناة من القرعة'),
                  value: excluded,
                  onChanged: (v) => setD(() => excluded = v),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx, false);
                  final ok = await confirmDialog(context, 'حذف الوحدة',
                      'سيتم حذف الوحدة ${existing.number} نهائياً. هل أنت متأكد؟');
                  if (ok) {
                    await widget.state.deleteUnit(existing.id);
                    if (mounted) showMsg(context, 'تم حذف الوحدة.');
                  }
                },
                child: const Text('حذف', style: TextStyle(color: Colors.red)),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                final shD = tryParseShares(shares.text);
                final sh = shD == null ? 0 : scaleShares(shD);
                if (number.text.trim().isEmpty || sh <= 0) {
                  showMsg(context, 'رقم الوحدة وعدد الأسهم (أكبر من صفر) مطلوبان.',
                      error: true);
                  return;
                }
                final unit = RealEstateUnit(
                  id: existing?.id,
                  number: number.text.trim(),
                  type: type,
                  floor: int.tryParse(floor.text.trim()) ?? 0,
                  area: double.tryParse(area.text.trim()) ?? 0,
                  facade: facade.text.trim(),
                  location: location.text.trim(),
                  value: double.tryParse(value.text.trim()) ?? 0,
                  pricePerM2: double.tryParse(ppm.text.trim()),
                  shares: sh,
                  description: desc.text.trim(),
                  notes: notes.text.trim(),
                  status: excluded ? 'excluded' : 'available',
                );
                if (existing == null) {
                  widget.state.addUnit(unit);
                } else {
                  widget.state.updateUnit(unit);
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) showMsg(context, 'تم الحفظ.');
  }
}

// ---------------- Contributors ----------------
class ContributorsScreen extends StatefulWidget {
  final AppState state;
  const ContributorsScreen({super.key, required this.state});

  @override
  State<ContributorsScreen> createState() => _ContributorsScreenState();
}

class _ContributorsScreenState extends State<ContributorsScreen> {
  String _query = '';

  List<Contributor> get _filtered {
    if (_query.isEmpty) return widget.state.contributors;
    final q = _query.trim();
    return widget.state.contributors
        .where((c) => c.name.contains(q) || c.phone.contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editContributor(null),
        icon: const Icon(Icons.add),
        label: const Text('مساهم جديد'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'بحث بالاسم أو رقم الهاتف…',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                Text('${list.length} مساهم — إجمالي الأسهم: ${fmtShares(list.fold(0, (s, c) => s + c.shares))}'),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyState('لا يوجد مساهمون مطابقون. أضف مساهماً جديداً أو استورد من Excel.')
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final c = list[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: kNavy,
                            child: Text(c.name.isNotEmpty ? c.name[0] : '?',
                                style: const TextStyle(color: Colors.white)),
                          ),
                          title: Text(c.serial.isEmpty
                              ? c.name
                              : '${c.serial} — ${c.name}'),
                          subtitle: Text([
                            c.phone.isEmpty ? 'بدون هاتف' : c.phone,
                            if (c.address.isNotEmpty) c.address,
                          ].join(' • ')),
                          trailing: Text('${fmtShares(c.shares)} سهم',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15)),
                          onTap: () => _editContributor(c),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _editContributor(Contributor? existing) async {
    final serial = TextEditingController(text: existing?.serial ?? '');
    final name = TextEditingController(text: existing?.name ?? '');
    final phone = TextEditingController(text: existing?.phone ?? '');
    final shares = TextEditingController(
        text: existing == null ? '' : fmtShares(existing.shares));
    final contrib = TextEditingController(
        text: existing == null || existing.contrib == 0
            ? ''
            : existing.contrib.toString());
    final shareValue = TextEditingController(
        text: existing == null || existing.shareValue == 0
            ? ''
            : existing.shareValue.toString());
    final totalAmount = TextEditingController(
        text: existing == null || existing.totalAmount == 0
            ? ''
            : existing.totalAmount.toString());
    final address = TextEditingController(text: existing?.address ?? '');
    final contact = TextEditingController(text: existing?.contact ?? '');
    final notes = TextEditingController(text: existing?.notes ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'مساهم جديد' : 'تعديل المساهم'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: serial,
                  decoration: const InputDecoration(labelText: 'مسلسل')),
              const SizedBox(height: 8),
              TextField(controller: name,
                  decoration: const InputDecoration(labelText: 'اسم المساهم *')),
              const SizedBox(height: 8),
              TextField(controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'رقم التليفون')),
              const SizedBox(height: 8),
              TextField(controller: shares,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'عدد الأسهم * (يسمح بالكسور، مثال: 3.372)')),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: contrib,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'نسبة المساهمة'))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: shareValue,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'قيمة السهم'))),
              ]),
              const SizedBox(height: 8),
              TextField(controller: totalAmount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'إجمالي المبلغ')),
              const SizedBox(height: 8),
              TextField(controller: address,
                  decoration: const InputDecoration(labelText: 'العنوان')),
              const SizedBox(height: 8),
              TextField(controller: contact,
                  decoration: const InputDecoration(labelText: 'بيانات التواصل')),
              const SizedBox(height: 8),
              TextField(controller: notes,
                  decoration: const InputDecoration(labelText: 'ملاحظات')),
            ],
          ),
        ),
        actions: [
          if (existing != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx, false);
                final ok = await confirmDialog(context, 'حذف المساهم',
                    'سيتم حذف المساهم ${existing.name} نهائياً. هل أنت متأكد؟');
                if (ok) {
                  await widget.state.deleteContributor(existing.id);
                  if (mounted) showMsg(context, 'تم حذف المساهم.');
                }
              },
              child: const Text('حذف', style: TextStyle(color: Colors.red)),
            ),
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () {
              final shD = tryParseShares(shares.text);
              final sh = shD == null ? 0 : scaleShares(shD);
              if (name.text.trim().isEmpty || sh <= 0) {
                showMsg(context, 'الاسم وعدد الأسهم (أكبر من صفر) مطلوبان.',
                    error: true);
                return;
              }
              final c = Contributor(
                id: existing?.id,
                serial: serial.text.trim(),
                name: name.text.trim(),
                phone: phone.text.trim(),
                shares: sh,
                contrib: double.tryParse(contrib.text.trim()) ?? 0,
                shareValue: double.tryParse(shareValue.text.trim()) ?? 0,
                totalAmount: double.tryParse(totalAmount.text.trim()) ?? 0,
                address: address.text.trim(),
                contact: contact.text.trim(),
                notes: notes.text.trim(),
              );
              if (existing == null) {
                widget.state.addContributor(c);
              } else {
                widget.state.updateContributor(c);
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (saved == true && mounted) showMsg(context, 'تم الحفظ.');
  }
}
