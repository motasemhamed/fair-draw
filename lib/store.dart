// App state: ChangeNotifier + local persistence (shared_preferences JSON).
// v1 is local-first: no server. The append-only audit log is kept in the
// same local store; entries can never be edited or deleted from the UI.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_data.dart';
import 'models.dart';
import 'solver.dart';

const String _kStateKey = 'quraa_state_v1';
const String _kPinKey = 'quraa_pin_sha256';
const String _kUnlockedKey = 'quraa_unlocked_session';

String _hashPin(String pin) => sha256Hex('quraa-adila-pin:$pin');

class AppState extends ChangeNotifier {
  List<RealEstateUnit> units = [];
  List<Contributor> contributors = [];
  List<DrawVersion> draws = [];
  List<SwapRequest> swaps = [];
  List<AuditEntry> audit = [];
  DrawSettings settings = DrawSettings();
  bool demoLoaded = false;
  bool _ready = false;

  bool get ready => _ready;
  String? get approvedDrawId {
    for (final d in draws) {
      if (d.approved) return d.id;
    }
    return null;
  }

  DrawVersion? get approvedDraw {
    final id = approvedDrawId;
    if (id == null) return null;
    for (final d in draws) {
      if (d.id == id) return d;
    }
    return null;
  }

  int get totalUnitShares => units
      .where((u) => !u.isExcluded && !settings.excludedUnitIds.contains(u.id))
      .fold(0, (s, u) => s + u.shares);
  int get totalContributorShares =>
      contributors.fold(0, (s, c) => s + c.shares);
  bool get totalsMatch =>
      units.isNotEmpty &&
      contributors.isNotEmpty &&
      totalUnitShares == totalContributorShares;

  RealEstateUnit? unitById(String id) {
    for (final u in units) {
      if (u.id == id) return u;
    }
    return null;
  }

  Contributor? contributorById(String id) {
    for (final c in contributors) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kStateKey);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        units = ((j['units'] as List?) ?? [])
            .map((e) => RealEstateUnit.fromJson(
                (e as Map).cast<String, dynamic>()))
            .toList();
        contributors = ((j['contributors'] as List?) ?? [])
            .map((e) =>
                Contributor.fromJson((e as Map).cast<String, dynamic>()))
            .toList();
        draws = ((j['draws'] as List?) ?? [])
            .map((e) =>
                DrawVersion.fromJson((e as Map).cast<String, dynamic>()))
            .toList();
        swaps = ((j['swaps'] as List?) ?? [])
            .map((e) =>
                SwapRequest.fromJson((e as Map).cast<String, dynamic>()))
            .toList();
        audit = ((j['audit'] as List?) ?? [])
            .map((e) =>
                AuditEntry.fromJson((e as Map).cast<String, dynamic>()))
            .toList();
        if (j['settings'] != null) {
          settings = DrawSettings.fromJson(
              (j['settings'] as Map).cast<String, dynamic>());
        }
        demoLoaded = j['demoLoaded'] as bool? ?? false;
        // v1 -> v2 migration: v1 stored whole-share ints; v2 stores
        // milli-shares (×1000). Rescale everything consistently so old
        // saved data keeps meaning the same share counts.
        final storedScale = (j['shareScale'] as num?)?.toInt() ?? 1;
        if (storedScale != kShareScale) {
          final factor = kShareScale / storedScale;
          for (final u in units) {
            u.shares = (u.shares * factor).round();
          }
          for (final c in contributors) {
            c.shares = (c.shares * factor).round();
          }
          for (final d in draws) {
            d.allocations = d.allocations
                .map((a) => DrawAllocation(
                    unitId: a.unitId,
                    items: a.items
                        .map((i) => AllocationItem(
                            contributorId: i.contributorId,
                            shares: (i.shares * factor).round()))
                        .toList()))
                .toList();
          }
          for (final s in swaps) {
            s.shares = (s.shares * factor).round();
          }
        }
      } catch (_) {
        // Corrupt state: start clean rather than crash.
        units = [];
        contributors = [];
        draws = [];
        swaps = [];
        audit = [];
      }
    }
    _ready = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final j = {
      'shareScale': kShareScale,
      'units': units.map((u) => u.toJson()).toList(),
      'contributors': contributors.map((c) => c.toJson()).toList(),
      'draws': draws.map((d) => d.toJson()).toList(),
      'swaps': swaps.map((s) => s.toJson()).toList(),
      'audit': audit.map((a) => a.toJson()).toList(),
      'settings': settings.toJson(),
      'demoLoaded': demoLoaded,
    };
    await prefs.setString(_kStateKey, jsonEncode(j));
  }

  void _log(String action, String details,
      {String? oldValue, String? newValue}) {
    audit.add(AuditEntry(
        action: action, details: details, oldValue: oldValue, newValue: newValue));
  }

  Future<void> _commit(String action, String details,
      {String? oldValue, String? newValue}) async {
    _log(action, details, oldValue: oldValue, newValue: newValue);
    await _save();
    notifyListeners();
  }

  // ---- PIN lock (local admin gate) ----
  Future<bool> hasPin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_kPinKey);
  }

  Future<void> setPin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPinKey, _hashPin(pin));
    _log('تغيير رمز الدخول', 'تم تغيير رمز الدخول (PIN).');
    await _save();
    notifyListeners();
  }

  Future<bool> checkPin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_kPinKey);
    if (stored == null) return pin == '1234'; // default PIN before first set
    return stored == _hashPin(pin);
  }

  Future<void> markUnlocked() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kUnlockedKey, true);
  }

  Future<bool> isUnlockedSession() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kUnlockedKey) ?? false;
  }

  // ---- demo data ----
  Future<void> loadDemoData() async {
    units = demoUnits();
    contributors = demoContributors();
    demoLoaded = true;
    await _commit('تحميل بيانات تجريبية',
        'تم تحميل برج تجريبي: ${units.length} وحدات، ${contributors.length} مساهمين، إجمالي الأسهم ${fmtShares(totalUnitShares)}.');
  }

  Future<void> clearAll() async {
    units = [];
    contributors = [];
    draws = [];
    swaps = [];
    settings = DrawSettings();
    demoLoaded = false;
    await _commit('مسح جميع البيانات', 'تم مسح الوحدات والمساهمين والقرعات والمبادلات.');
  }

  // ---- units ----
  Future<void> addUnit(RealEstateUnit u) async {
    units.add(u);
    await _commit('إضافة وحدة', 'وحدة ${u.number} (${u.typeLabel}) — ${fmtShares(u.shares)} سهم.');
  }

  Future<void> updateUnit(RealEstateUnit u) async {
    final i = units.indexWhere((e) => e.id == u.id);
    if (i < 0) return;
    final old = units[i];
    u.updatedAt = DateTime.now();
    units[i] = u;
    await _commit('تعديل وحدة', 'وحدة ${u.number}',
        oldValue: 'أسهم: ${fmtShares(old.shares)}، قيمة: ${old.value}',
        newValue: 'أسهم: ${fmtShares(u.shares)}، قيمة: ${u.value}');
  }

  Future<void> deleteUnit(String id) async {
    final u = unitById(id);
    if (u == null) return;
    units.removeWhere((e) => e.id == id);
    settings.excludedUnitIds.remove(id);
    await _commit('حذف وحدة', 'وحدة ${u.number} (${fmtShares(u.shares)} سهم).');
  }

  // ---- contributors ----
  Future<void> addContributor(Contributor c) async {
    contributors.add(c);
    await _commit(
        'إضافة مساهم', 'المساهم ${c.name} — ${fmtShares(c.shares)} سهم.');
  }

  Future<void> updateContributor(Contributor c) async {
    final i = contributors.indexWhere((e) => e.id == c.id);
    if (i < 0) return;
    final old = contributors[i];
    contributors[i] = c;
    await _commit('تعديل مساهم', 'المساهم ${c.name}',
        oldValue: 'أسهم: ${fmtShares(old.shares)}', newValue: 'أسهم: ${fmtShares(c.shares)}');
  }

  Future<void> deleteContributor(String id) async {
    final c = contributorById(id);
    if (c == null) return;
    contributors.removeWhere((e) => e.id == id);
    await _commit('حذف مساهم', 'المساهم ${c.name} (${fmtShares(c.shares)} سهم).');
  }

  Future<void> replaceAllData({
    required List<RealEstateUnit> newUnits,
    required List<Contributor> newContributors,
    required String details,
  }) async {
    units = newUnits;
    contributors = newContributors;
    await _commit('استيراد بيانات', details);
  }

  // ---- settings ----
  Future<void> updateSettings(DrawSettings s) async {
    settings = s;
    await _commit('تعديل إعدادات القرعة',
        'تجزئة: ${s.splitAllowed ? 'مسموح' : 'غير مسموح'}، ملكية مشتركة: ${s.coOwnershipAllowed ? 'مسموح' : 'غير مسموح'}، حد المشتركين: ${s.maxCoOwners}، مهلة: ${s.timeLimitSeconds} ث، نسخ: ${s.versionsRequested}.');
  }

  // ---- draws ----
  /// Runs the draw. Returns the versions produced (complete ones), or a
  /// single non-complete result describing why no version exists.
  Future<List<SolverResult>> runDraw({int? seed}) async {
    final useSeed = seed ?? Random().nextInt(1 << 30);
    final results = LotterySolver.solveVersions(
      units: units,
      contributors: contributors,
      settings: settings,
      seed: useSeed,
    );
    final nextNumber = draws.isEmpty
        ? 1
        : draws.map((d) => d.number).reduce((a, b) => a > b ? a : b) + 1;
    var n = nextNumber;
    for (final r in results) {
      draws.add(DrawVersion(
        number: n++,
        seed: r.seed,
        status: r.status,
        allocations: r.allocations,
        attempts: r.attempts,
        fingerprint: r.fingerprint,
        message: r.message,
        settingsSnapshot: settings.toJson(),
      ));
    }
    final complete = results.where((r) => r.status == DrawStatus.complete).length;
    final wanted = settings.versionsRequested;
    await _commit(
        'تشغيل القرعة',
        complete > 0
            ? 'تم إنشاء $complete نسخة صحيحة مختلفة من أصل $wanted مطلوبة (بذرة البداية: $useSeed).'
            : 'تشغيل القرعة: ${results.first.status.label} — ${results.first.message ?? ''}');
    return results;
  }

  Future<void> approveDraw(String drawId) async {
    for (final d in draws) {
      d.approved = d.id == drawId;
    }
    final d = draws.firstWhere((e) => e.id == drawId);
    await _commit('اعتماد قرعة',
        'تم اعتماد النسخة رقم ${d.number} رسمياً (بصمة: ${d.fingerprint.substring(0, 12)}…). النسخ الأخرى تبقى محفوظة للمقارنة.');
  }

  // ---- swaps ----
  /// Creates a swap request after validating equal shares. Values are
  /// computed from the official unit values (value per share).
  String? validateSwap({
    required String fromContributorId,
    required String toContributorId,
    required String fromUnitId,
    required String toUnitId,
    required int shares,
  }) {
    if (fromContributorId == toContributorId) {
      return 'المبادلة يجب أن تكون بين مساهمين مختلفين.';
    }
    final draw = approvedDraw;
    if (draw == null) return 'لا توجد قرعة معتمدة بعد.';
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

    if (holding(fromContributorId, fromUnitId) < shares) {
      return 'المساهم الأول لا يملك ${fmtShares(shares)} سهماً في الوحدة المحددة.';
    }
    if (holding(toContributorId, toUnitId) < shares) {
      return 'المساهم الثاني لا يملك ${fmtShares(shares)} سهماً في الوحدة المحددة.';
    }
    return null;
  }

  Future<SwapRequest?> createSwap({
    required String fromContributorId,
    required String toContributorId,
    required String fromUnitId,
    required String toUnitId,
    required int shares,
  }) async {
    final err = validateSwap(
      fromContributorId: fromContributorId,
      toContributorId: toContributorId,
      fromUnitId: fromUnitId,
      toUnitId: toUnitId,
      shares: shares,
    );
    if (err != null) return null;
    final fromUnit = unitById(fromUnitId)!;
    final toUnit = unitById(toUnitId)!;
    final fromValue = fromUnit.valuePerShare * shares;
    final toValue = toUnit.valuePerShare * shares;
    final diff = (fromValue - toValue).abs();
    final compensated = diff < 0.01
        ? ''
        : (fromValue > toValue ? toContributorId : fromContributorId);
    final swap = SwapRequest(
      drawVersionId: approvedDraw!.id,
      fromContributorId: fromContributorId,
      toContributorId: toContributorId,
      fromUnitId: fromUnitId,
      toUnitId: toUnitId,
      shares: shares,
      fromValue: fromValue,
      toValue: toValue,
      difference: diff,
      compensatedPartyId: compensated,
      compensationStatus: diff < 0.01 ? 'none' : 'pending',
    );
    swaps.add(swap);
    await _commit('طلب مبادلة',
        'مبادلة ${fmtShares(shares)} سهم بين ${contributorById(fromContributorId)?.name} و ${contributorById(toContributorId)?.name} — فرق مالي ${diff.toStringAsFixed(0)} ج.م.');
    return swap;
  }

  Future<void> setSwapApproval(String swapId, bool isFrom, bool approved) async {
    final s = swaps.firstWhere((e) => e.id == swapId);
    if (isFrom) {
      s.fromApproved = approved;
    } else {
      s.toApproved = approved;
    }
    if (s.bothApproved && s.status == 'pending') {
      s.status = 'approved';
    }
    await _commit('موافقة مبادلة',
        'مبادلة ${fmtShares(s.shares)} سهم: موافقة ${isFrom ? 'الطرف الأول' : 'الطرف الثاني'} = ${approved ? 'نعم' : 'لا'}.');
  }

  Future<void> setSwapStatus(String swapId, String status) async {
    final s = swaps.firstWhere((e) => e.id == swapId);
    s.status = status;
    await _commit('تحديث حالة مبادلة', 'المبادلة ${fmtShares(s.shares)} سهم أصبحت: $status.');
  }

  Future<void> setCompensationPaid(String swapId, bool paid) async {
    final s = swaps.firstWhere((e) => e.id == swapId);
    s.compensationStatus = paid ? 'paid' : 'pending';
    if (paid) s.status = 'completed';
    await _commit('تسجيل سداد تعويض',
        'تعويض ${s.difference.toStringAsFixed(0)} ج.م. — ${paid ? 'تم السداد' : 'معلّق'}.');
  }
}
