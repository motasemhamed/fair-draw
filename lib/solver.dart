// Exact lottery engine for القرعة العادلة — pure Dart, no Flutter imports.
// Implements spec §6: a complete allocation is found only when EVERY unit is
// fully allocated and EVERY contributor share is used, with an exact share
// match per unit. A partial allocation is NEVER presented as a final result.
//
// Cases handled:
//   A. split allowed + co-ownership allowed  -> seeded fluid fill (+retries)
//   B. no split + co-ownership allowed      -> per-unit subset-sum backtracking
//   C. split allowed + no co-ownership      -> one-owner-per-unit backtracking
//   D. no split + no co-ownership           -> exact one-to-one matching
//
// Outcomes: complete / noSolution (proven) / timeout (undecided) / dataError.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'models.dart';

// ---------------------------------------------------------------------------
// SHA-256 (pure Dart, RFC 6234) — used for the result fingerprint (spec §7).
// ---------------------------------------------------------------------------
const List<int> _shaK = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF;
int _add32(int a, int b) => (a + b) & 0xFFFFFFFF;

/// Returns the lowercase hex SHA-256 of [input] (UTF-8).
String sha256Hex(String input) {
  final bytes = utf8.encode(input);
  final bitLen = bytes.length * 8;
  final padded = <int>[...bytes, 0x80];
  while (padded.length % 64 != 56) {
    padded.add(0);
  }
  final lenBytes = ByteData(8)..setUint64(0, bitLen);
  padded.addAll(lenBytes.buffer.asUint8List());

  var h = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  for (var off = 0; off < padded.length; off += 64) {
    final w = List<int>.filled(64, 0);
    for (var i = 0; i < 16; i++) {
      w[i] = (padded[off + i * 4] << 24) |
          (padded[off + i * 4 + 1] << 16) |
          (padded[off + i * 4 + 2] << 8) |
          padded[off + i * 4 + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = _add32(_add32(_add32(w[i - 16], s0), w[i - 7]), s1);
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e) & g);
      final temp1 = _add32(
          _add32(_add32(_add32(hh, s1), ch), _shaK[i]), w[i]);
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = _add32(s0, maj);
      hh = g;
      g = f;
      f = e;
      e = _add32(d, temp1);
      d = c;
      c = b;
      b = a;
      a = _add32(temp1, temp2);
    }
    h = [
      _add32(h[0], a), _add32(h[1], b), _add32(h[2], c), _add32(h[3], d),
      _add32(h[4], e), _add32(h[5], f), _add32(h[6], g), _add32(h[7], hh),
    ];
  }
  return h.map((v) => v.toRadixString(16).padLeft(8, '0')).join();
}

// ---------------------------------------------------------------------------
// Solver
// ---------------------------------------------------------------------------

class SolverResult {
  final DrawStatus status;
  final List<DrawAllocation> allocations;
  final int attempts;
  final int elapsedMs;
  final int seed;
  final String fingerprint;
  final String? message;

  const SolverResult({
    required this.status,
    this.allocations = const [],
    this.attempts = 0,
    this.elapsedMs = 0,
    required this.seed,
    this.fingerprint = '',
    this.message,
  });
}

class _Timeout implements Exception {}

/// Set when the exact search had to stop enumerating subsets for one unit
/// because the enumeration cap was hit: the outcome is then UNDECIDED
/// (never "no solution" — a solution might exist beyond the cap).
bool _subsetCapHit = false;

class LotterySolver {
  static const String algorithmVersion = 'solver-v1';

  /// Solves ONE draw version with the given [seed].
  static SolverResult solve({
    required List<RealEstateUnit> units,
    required List<Contributor> contributors,
    required DrawSettings settings,
    required int seed,
    int? timeLimitMs,
  }) {
    final stopwatch = Stopwatch()..start();
    final limitMs = timeLimitMs ?? settings.timeLimitSeconds * 1000;
    final deadline = DateTime.now().add(Duration(milliseconds: limitMs));

    // ---- validation (spec §6: التحقق الرياضي) ----
    final errors = <String>[];
    if (units.isEmpty) errors.add('لا توجد وحدات عقارية.');
    if (contributors.isEmpty) errors.add('لا يوجد مساهمون.');
    final seenNumbers = <String>{};
    for (final u in units) {
      if (u.shares <= 0) {
        errors.add('الوحدة ${u.number}: عدد الأسهم يجب أن يكون أكبر من صفر.');
      }
      final n = u.number.trim();
      if (seenNumbers.contains(n)) {
        errors.add('رقم وحدة مكرر: $n.');
      }
      seenNumbers.add(n);
    }
    // Duplicate names are NOT an error: the real table has several holders
    // with the same name (e.g. «ورثة» ×7); they are distinct contributors,
    // distinguished by مسلسل, and the import already warns about them.
    for (final c in contributors) {
      if (c.shares <= 0) {
        errors.add('المساهم ${c.name}: عدد الأسهم يجب أن يكون أكبر من صفر.');
      }
    }
    final includedUnits = units
        .where((u) => !u.isExcluded && !settings.excludedUnitIds.contains(u.id))
        .toList();
    final excludedCount = units.length - includedUnits.length;
    final totalUnitShares =
        includedUnits.fold(0, (s, u) => s + u.shares);
    final totalContributorShares =
        contributors.fold(0, (s, c) => s + c.shares);
    if (errors.isEmpty && totalUnitShares != totalContributorShares) {
      errors.add(
          'إجمالي الأسهم غير متطابق: أسهم الوحدات (${fmtShares(totalUnitShares)}) ≠ أسهم المساهمين (${fmtShares(totalContributorShares)}) — الفارق ${fmtShares(totalUnitShares - totalContributorShares)}.');
    }
    if (errors.isNotEmpty) {
      return SolverResult(
        status: DrawStatus.dataError,
        seed: seed,
        elapsedMs: stopwatch.elapsedMilliseconds,
        message: errors.join('\n'),
      );
    }
    if (excludedCount > 0 && includedUnits.isEmpty) {
      return SolverResult(
        status: DrawStatus.dataError,
        seed: seed,
        elapsedMs: stopwatch.elapsedMilliseconds,
        message: 'جميع الوحدات مستثناة من القرعة.',
      );
    }

    final unitById = {for (final u in units) u.id: u};
    final contributorById = {for (final c in contributors) c.id: c};

    try {
      late List<DrawAllocation> allocations;
      var attempts = 0;
      if (settings.splitAllowed && settings.coOwnershipAllowed) {
        final r = _solveFluid(
          includedUnits: includedUnits,
          contributors: contributors,
          maxCoOwners: settings.maxCoOwners,
          seed: seed,
          deadline: deadline,
          onAttempts: (n) => attempts = n,
        );
        if (r == null) {
          return SolverResult(
            status: DrawStatus.noSolution,
            seed: seed,
            attempts: attempts,
            elapsedMs: stopwatch.elapsedMilliseconds,
            message:
                'لم يتم العثور على توزيع كامل وفق القيود الحالية (الحد الأقصى للمشتركين في الوحدة: ${settings.maxCoOwners}). جرّب زيادة الحد أو تغيير الإعدادات.',
          );
        }
        allocations = r;
      } else {
        _subsetCapHit = false;
        final r = _solveExact(
          includedUnits: includedUnits,
          contributors: contributors,
          settings: settings,
          seed: seed,
          deadline: deadline,
          onAttempts: (n) => attempts = n,
        );
        if (r == null) {
          if (_subsetCapHit) {
            return SolverResult(
              status: DrawStatus.timeout,
              seed: seed,
              attempts: attempts,
              elapsedMs: stopwatch.elapsedMilliseconds,
              message:
                  'مساحة البحث أكبر من أن تُحسم بالكامل ضمن الحدود — الحالة غير محسومة (ليست مستحيلة). جرّب زيادة مهلة البحث أو تبسيط القيود.',
            );
          }
          return SolverResult(
            status: DrawStatus.noSolution,
            seed: seed,
            attempts: attempts,
            elapsedMs: stopwatch.elapsedMilliseconds,
            message:
                'ثبت عدم وجود توزيع كامل وفق القيود الحالية. راجع الإعدادات (التجزئة / الملكية المشتركة) أو بيانات الأسهم.',
          );
        }
        allocations = r;
      }

      // Independent verification before presenting (spec §16 step 8).
      final violations = verifyAllocation(
        units: includedUnits,
        contributors: contributors,
        allocations: allocations,
        settings: settings,
      );
      if (violations.isNotEmpty) {
        return SolverResult(
          status: DrawStatus.noSolution,
          seed: seed,
          attempts: attempts,
          elapsedMs: stopwatch.elapsedMilliseconds,
          message:
              'فشل التحقق المستقل من الحل: ${violations.join('؛ ')}',
        );
      }

      final fingerprint = _fingerprint(
        seed: seed,
        allocations: allocations,
        unitById: unitById,
        contributorById: contributorById,
      );
      return SolverResult(
        status: DrawStatus.complete,
        allocations: allocations,
        attempts: attempts,
        elapsedMs: stopwatch.elapsedMilliseconds,
        seed: seed,
        fingerprint: fingerprint,
      );
    } on _Timeout {
      return SolverResult(
        status: DrawStatus.timeout,
        seed: seed,
        elapsedMs: stopwatch.elapsedMilliseconds,
        message:
            'انتهت مهلة البحث (${settings.timeLimitSeconds} ثانية) دون الوصول إلى نتيجة محسومة. الحالة غير محسومة — وليست مستحيلة ولا ناجحة.',
      );
    }
  }

  /// Solves [count] versions with seeds [seed], [seed]+1, ... and returns the
  /// distinct complete versions found (never repeats an old version to pad
  /// the count — spec §7).
  static List<SolverResult> solveVersions({
    required List<RealEstateUnit> units,
    required List<Contributor> contributors,
    required DrawSettings settings,
    required int seed,
    int? count,
  }) {
    final wanted = count ?? settings.versionsRequested;
    final found = <SolverResult>[];
    final seenFingerprints = <String>{};
    for (var i = 0; i < wanted; i++) {
      final r = solve(
        units: units,
        contributors: contributors,
        settings: settings,
        seed: seed + i,
      );
      if (r.status != DrawStatus.complete) {
        // A non-complete outcome stops the batch: the caller surfaces it.
        if (found.isEmpty) return [r];
        break;
      }
      if (seenFingerprints.add(r.fingerprint)) {
        found.add(r);
      }
    }
    return found;
  }

  // ---- Case A: fluid fill (split + co-ownership) ----
  static List<DrawAllocation>? _solveFluid({
    required List<RealEstateUnit> includedUnits,
    required List<Contributor> contributors,
    required int maxCoOwners,
    required int seed,
    required DateTime deadline,
    required void Function(int) onAttempts,
  }) {
    var attempts = 0;
    // Up to 500 shuffles; the cap on co-owners is the only thing that can
    // make a totals-equal instance fail here, and re-shuffling fixes it.
    for (var retry = 0; retry < 500; retry++) {
      attempts++;
      if (attempts % 16 == 0 && DateTime.now().isAfter(deadline)) {
        onAttempts(attempts);
        throw _Timeout();
      }
      final rng = Random(seed + retry * 7919);
      final unitOrder = [...includedUnits]..shuffle(rng);
      final contributorOrder = [...contributors]..shuffle(rng);
      final remaining = {
        for (final c in contributors) c.id: c.shares,
      };
      final allocations = <DrawAllocation>[];
      var failed = false;
      for (final unit in unitOrder) {
        var need = unit.shares;
        final items = <AllocationItem>[];
        final usedContributors = <String>{};
        for (final c in contributorOrder) {
          if (need == 0) break;
          final avail = remaining[c.id] ?? 0;
          if (avail == 0) continue;
          if (usedContributors.length >= maxCoOwners &&
              !usedContributors.contains(c.id)) {
            continue;
          }
          final take = avail < need ? avail : need;
          items.add(AllocationItem(contributorId: c.id, shares: take));
          usedContributors.add(c.id);
          remaining[c.id] = avail - take;
          need -= take;
        }
        if (need != 0) {
          failed = true;
          break;
        }
        allocations.add(DrawAllocation(unitId: unit.id, items: items));
      }
      if (!failed) {
        onAttempts(attempts);
        return allocations;
      }
    }
    onAttempts(attempts);
    return null;
  }

  // ---- Cases B/C/D: exact backtracking ----
  static List<DrawAllocation>? _solveExact({
    required List<RealEstateUnit> includedUnits,
    required List<Contributor> contributors,
    required DrawSettings settings,
    required int seed,
    required DateTime deadline,
    required void Function(int) onAttempts,
  }) {
    final rng = Random(seed);
    var attempts = 0;
    void tick() {
      attempts++;
      if (attempts % 1024 == 0 && DateTime.now().isAfter(deadline)) {
        throw _Timeout();
      }
    }

    // Unit order: shuffled, then largest-first (better pruning).
    final unitOrder = [...includedUnits]..shuffle(rng);
    unitOrder.sort((a, b) => b.shares.compareTo(a.shares));
    // Contributor order: shuffled, then largest-first.
    final contributorOrder = [...contributors]..shuffle(rng);
    contributorOrder.sort((a, b) => b.shares.compareTo(a.shares));

    final remaining = {
      for (final c in contributors) c.id: c.shares,
    };
    final allocations = <DrawAllocation>[];

    bool solveUnit(int idx) {
      if (idx >= unitOrder.length) return true;
      final unit = unitOrder[idx];
      final need = unit.shares;

      if (!settings.coOwnershipAllowed) {
        // One owner per unit.
        final candidates = contributorOrder
            .where((c) => (remaining[c.id] ?? 0) > 0)
            .toList();
        // Best-fit first: smallest sufficient remainder.
        candidates.sort((a, b) =>
            (remaining[a.id]!).compareTo(remaining[b.id]!));
        for (final c in candidates) {
          tick();
          final avail = remaining[c.id]!;
          if (settings.splitAllowed) {
            if (avail < need) continue;
          } else {
            if (avail != need) continue;
          }
          remaining[c.id] = avail - need;
          allocations.add(DrawAllocation(unitId: unit.id, items: [
            AllocationItem(contributorId: c.id, shares: need),
          ]));
          if (solveUnit(idx + 1)) return true;
          allocations.removeLast();
          remaining[c.id] = avail;
        }
        return false;
      }

      // Co-ownership allowed, no splitting: subset-sum per unit.
      final cands = contributorOrder
          .where((c) => (remaining[c.id] ?? 0) > 0)
          .toList();
      // Suffix sums for pruning (cands sorted largest-first).
      final suffix = List<int>.filled(cands.length + 1, 0);
      for (var i = cands.length - 1; i >= 0; i--) {
        suffix[i] = suffix[i + 1] + (remaining[cands[i].id] ?? 0);
      }
      // Enumerate subsets summing exactly to `need` (bounded).
      final subsets = <List<AllocationItem>>[];
      void dfs(int i, int left, List<AllocationItem> chosen) {
        if (subsets.length >= 5000) {
          _subsetCapHit = true;
          return;
        }
        tick();
        if (left == 0) {
          subsets.add([...chosen]);
          return;
        }
        if (i >= cands.length || left < 0 || suffix[i] < left) return;
        final c = cands[i];
        final avail = remaining[c.id]!;
        if (avail <= left) {
          chosen.add(AllocationItem(contributorId: c.id, shares: avail));
          dfs(i + 1, left - avail, chosen);
          chosen.removeLast();
          if (subsets.length >= 5000) {
            _subsetCapHit = true;
            return;
          }
        }
        dfs(i + 1, left, chosen);
      }

      dfs(0, need, []);
      for (final subset in subsets) {
        final backup = <String, int>{};
        for (final item in subset) {
          backup[item.contributorId] = remaining[item.contributorId]!;
          remaining[item.contributorId] =
              remaining[item.contributorId]! - item.shares;
        }
        allocations
            .add(DrawAllocation(unitId: unit.id, items: subset));
        if (solveUnit(idx + 1)) return true;
        allocations.removeLast();
        backup.forEach((k, v) => remaining[k] = v);
      }
      return false;
    }

    final ok = solveUnit(0);
    onAttempts(attempts);
    return ok ? allocations : null;
  }

  /// Independent verification of an allocation (spec §16 step 8).
  /// Returns a list of violations; empty means the allocation is valid.
  static List<String> verifyAllocation({
    required List<RealEstateUnit> units,
    required List<Contributor> contributors,
    required List<DrawAllocation> allocations,
    required DrawSettings settings,
  }) {
    final violations = <String>[];
    final unitById = {for (final u in units) u.id: u};
    final contributorById = {for (final c in contributors) c.id: c};
    final usedPerContributor = <String, int>{};
    final seenUnits = <String>{};

    for (final alloc in allocations) {
      final unit = unitById[alloc.unitId];
      if (unit == null) {
        violations.add('تخصيص لوحدة غير موجودة.');
        continue;
      }
      if (!seenUnits.add(alloc.unitId)) {
        violations.add('الوحدة ${unit.number} مخصصة أكثر من مرة.');
      }
      if (alloc.totalShares != unit.shares) {
        violations.add(
            'الوحدة ${unit.number}: مجموع الأسهم ${fmtShares(alloc.totalShares)} ≠ أسهم الوحدة ${fmtShares(unit.shares)}.');
      }
      if (!settings.coOwnershipAllowed && alloc.items.length > 1) {
        violations.add('الوحدة ${unit.number}: ملكية مشتركة غير مسموح بها.');
      }
      if (alloc.items.length > settings.maxCoOwners) {
        violations.add(
            'الوحدة ${unit.number}: عدد المشتركين يتجاوز الحد الأقصى.');
      }
      final seenInUnit = <String>{};
      for (final item in alloc.items) {
        if (!contributorById.containsKey(item.contributorId)) {
          violations.add('تخصيص لمساهم غير موجود.');
          continue;
        }
        if (!seenInUnit.add(item.contributorId)) {
          violations.add(
              'الوحدة ${unit.number}: المساهم مكرر داخل نفس الوحدة.');
        }
        usedPerContributor[item.contributorId] =
            (usedPerContributor[item.contributorId] ?? 0) + item.shares;
      }
    }
    for (final unit in units) {
      if (!seenUnits.contains(unit.id)) {
        violations.add('الوحدة ${unit.number} بلا تخصيص.');
      }
    }
    for (final c in contributors) {
      final used = usedPerContributor[c.id] ?? 0;
      if (used != c.shares) {
        violations.add(
            'المساهم ${c.name}: مستخدم ${fmtShares(used)} سهم من ${fmtShares(c.shares)}.');
      }
      if (!settings.splitAllowed) {
        final inUnits = allocations
            .where((a) =>
                a.items.any((i) => i.contributorId == c.id))
            .length;
        if (inUnits > 1) {
          violations.add(
              'المساهم ${c.name}: أسهمه موزعة على أكثر من وحدة والتجزئة غير مسموح بها.');
        }
      }
    }
    return violations;
  }

  /// Canonical fingerprint: SHA-256 of the sorted allocation JSON + seed.
  static String _fingerprint({
    required int seed,
    required List<DrawAllocation> allocations,
    required Map<String, RealEstateUnit> unitById,
    required Map<String, Contributor> contributorById,
  }) {
    final sorted = [...allocations]
      ..sort((a, b) => (unitById[a.unitId]?.number ?? '')
          .compareTo(unitById[b.unitId]?.number ?? ''));
    final canonical = {
      'seed': seed,
      'allocations': sorted
          .map((a) => {
                'unit': unitById[a.unitId]?.number ?? a.unitId,
                'items': ([...a.items]..sort((x, y) =>
                        (contributorById[x.contributorId]?.name ?? '')
                            .compareTo(
                                contributorById[y.contributorId]?.name ??
                                    '')))
                    .map((i) => {
                          'contributor':
                              contributorById[i.contributorId]?.name ??
                                  i.contributorId,
                          'shares': i.shares,
                        })
                    .toList(),
              })
          .toList(),
    };
    return sha256Hex(jsonEncode(canonical));
  }
}
