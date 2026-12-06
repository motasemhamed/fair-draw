// Tests for the real-table import (كشف المساهمين) and decimal shares.
// The rules under test mirror the real file
// (-_last_update_05_December_2026__09.39_pm.xlsx, sheet «كشف المساهمين»):
// title row, 9-column header row, decimal shares, عدد الأسهم authoritative
// with نسبة المساهمة as fallback, totals row, empty rows, no-share names,
// duplicate names. The real file itself is NOT in the repo; the counts
// below were verified against it with an independent Python cross-check
// (191 imported, 54 named no-share, 6 empty, 1 totals row, effective total
// 223.367, 7 mismatch warnings, 12 duplicate-name warnings).
import 'package:flutter_test/flutter_test.dart';
import 'package:quraa_adila/excel_io.dart';
import 'package:quraa_adila/models.dart';
import 'package:quraa_adila/solver.dart';

void main() {
  group('Share scaling (exact decimal shares)', () {
    test('scale/unscale round-trips the real table values', () {
      expect(scaleShares(0.125), 125);
      expect(scaleShares(0.875), 875);
      expect(scaleShares(1.5), 1500);
      expect(scaleShares(1.66), 1660);
      expect(scaleShares(3.372), 3372);
      expect(scaleShares(170.492), 170492);
      expect(unscaleShares(170492), 170.492);
      expect(unscaleShares(3372), 3.372);
    });

    test('fmtShares trims trailing zeros', () {
      expect(fmtShares(170492), '170.492');
      expect(fmtShares(100000), '100');
      expect(fmtShares(125), '0.125');
      expect(fmtShares(1500), '1.5');
      expect(fmtShares(-2500), '-2.5');
    });

    test('0.125 + 0.875 is exactly 1 in scaled ints (no double ==)', () {
      expect(scaleShares(0.125) + scaleShares(0.875), scaleShares(1));
    });
  });

  group('parseContributorsRows — real-table fixture', () {
    // Mirrors the real file: title row, header row, nisba-only fallback,
    // duplicate name, no-share name, empty row, totals row (label in the
    // مسلسل column), both-columns conflict, 0/0 row.
    final rows = [
      [
        'كشف السادة المساهمين - اتحاد ملاك برج سيدي جلال - أسيوط',
        '', '', '', '', '', '', '', '',
      ],
      [
        'مسلسل', 'الاسم', 'عدد الأسهم', 'نسبة المساهمة', 'قيمة السهم',
        'إجمالي المبلغ', 'رقم التليفون', 'العنوان', 'ملاحظات',
      ],
      [
        '1', 'أحمد محمود', '1.5', '1.5', '100000', '150000',
        '01000000001', 'شارع مثال', '',
      ],
      ['2', 'سلمى طه', '', '0.875', '', '', '01000000002', '', ''],
      ['3', 'ورثة', '2', '0', '', '', '', '', ''],
      ['4', 'ورثة', '1', '1', '', '', '', '', ''],
      ['5', 'بلا أسهم', '', '', '', '', '', '', ''],
      ['', '', '', '', '', '', '', '', ''],
      [
        'الإجمالي المطبوع في آخر الكشف', '', '170.492', '169.942', '',
        '12579400', '', '', '',
      ],
      ['6', 'متعارض', '1', '0.5', '', '', '', '', ''],
      ['7', 'صفر وصفر', '0', '0', '', '', '', '', ''],
    ];

    late ImportReport report;
    setUp(() => report = parseContributorsRows(rows));

    test('imports 5 holders with no blocking errors', () {
      expect(report.hasErrors, isFalse);
      expect(report.errors, isEmpty);
      expect(report.contributors.length, 5);
    });

    test('effective shares: عدد الأسهم wins, نسبة المساهمة is the fallback', () {
      final byName = {for (final c in report.contributors) c.name: c};
      expect(byName['أحمد محمود']!.shares, 1500);
      // سلمى has no عدد الأسهم — نسبة المساهمة (0.875) is used.
      expect(byName['سلمى طه']!.shares, 875);
      expect(byName['سلمى طه']!.phone, '01000000002');
      expect(byName['سلمى طه']!.contrib, 0.875);
      // ورثة with نسبة 0: the 0 counts as "not entered", shares win.
      expect(
          report.contributors
              .where((c) => c.name == 'ورثة')
              .map((c) => c.shares)
              .toList(),
          [2000, 1000]);
    });

    test('all 9 columns are mapped', () {
      final ahmed =
          report.contributors.firstWhere((c) => c.name == 'أحمد محمود');
      expect(ahmed.serial, '1');
      expect(ahmed.shareValue, 100000);
      expect(ahmed.totalAmount, 150000);
      expect(ahmed.phone, '01000000001');
      expect(ahmed.address, 'شارع مثال');
    });

    test('total is exact in scaled ints', () {
      // 1.5 + 0.875 + 2 + 1 + 1 = 6.375
      expect(report.totalContributorShares, 6375);
      expect(unscaleShares(report.totalContributorShares), 6.375);
    });

    test('skips are reported, not errors', () {
      expect(report.skippedCount, 4);
      final reasons = report.skipped.map((s) => s.reason).join('\n');
      expect(reasons, contains('بلا أسهم — لم تُستورد'));
      expect(reasons, contains('صف فارغ'));
      expect(reasons, contains('الإجمالي المطبوع'));
      expect(report.skipped.map((s) => s.row), contains(7));
      expect(report.skipped.map((s) => s.row), contains(8));
      expect(report.skipped.map((s) => s.row), contains(9));
      expect(report.skipped.map((s) => s.row), contains(11));
    });

    test('warnings: one duplicate name, one column conflict', () {
      expect(report.warnings.length, 2);
      expect(report.warnings.join('\n'), contains('اسم مكرر «ورثة»'));
      expect(report.warnings.join('\n'), contains('متعارض'));
    });
  });

  group('parseContributorsRows — errors', () {
    test('missing header row is a blocking error', () {
      final r = parseContributorsRows([
        ['a', 'b', 'c'],
        ['x', 'y', 'z'],
      ]);
      expect(r.hasErrors, isTrue);
      expect(r.contributors, isEmpty);
    });

    test('non-numeric shares are a blocking error', () {
      final r = parseContributorsRows([
        ['مسلسل', 'الاسم', 'عدد الأسهم', 'نسبة المساهمة'],
        ['1', 'أحمد', 'abc', ''],
      ]);
      expect(r.hasErrors, isTrue);
      expect(r.contributors, isEmpty);
    });

    test('negative shares are a blocking error', () {
      final r = parseContributorsRows([
        ['مسلسل', 'الاسم', 'عدد الأسهم', 'نسبة المساهمة'],
        ['1', 'أحمد', '-1', ''],
      ]);
      expect(r.hasErrors, isTrue);
      expect(r.contributors, isEmpty);
    });

    test('English header aliases are accepted', () {
      final r = parseContributorsRows([
        ['serial', 'name', 'shares', 'contrib', 'phone', 'address'],
        ['1', 'Ahmed', '2.5', '', '010', 'Cairo'],
      ]);
      expect(r.hasErrors, isFalse);
      expect(r.contributors.length, 1);
      expect(r.contributors.first.shares, 2500);
    });
  });

  group('parseUnitsRows — header detection and decimal shares', () {
    test('skips a title row and parses decimal shares', () {
      final r = parseUnitsRows([
        ['كشف الوحدات العقارية — القرعة العادلة'],
        [
          'رقم الوحدة', 'النوع', 'الدور', 'المساحة', 'الواجهة', 'الموقع',
          'القيمة', 'سعر المتر', 'الأسهم', 'الوصف', 'ملاحظات',
        ],
        [
          'M-01', 'محل تجاري', '0', '120', 'واجهة رئيسية', 'الدور الأرضي',
          '2400000', '20000', '10.5', 'محل بالمدخل', '',
        ],
        [
          'A-101', 'شقة سكنية', '1', '110', 'شرقية', 'الدور الأول',
          '1920000', '17454', '80', '', '',
        ],
      ]);
      expect(r.hasErrors, isFalse);
      expect(r.units.length, 2);
      expect(r.units.first.shares, 10500);
      expect(r.totalUnitShares, 90500);
    });
  });

  group('parseUnitsRows — real units file format (12 columns)', () {
    // Mirrors upload-363bd16e.xlsx: two headerless positional columns
    // (type, floor), then رقم الوحدة، م/غ، الاسم، مساحة الوحدة (م²)،
    // سعر المتر (ج)، قيمة العين الكلية (ج)، المساحة المدفوعة (م²)،
    // المساحة المتبقية (م²)، القيمة المتبقية (ج)، القيمة المتبقية
    // مقدرة بالسهم. The real file itself is NOT in the repo; the counts
    // below were verified against it with an independent Python
    // cross-check (Sheet1: 156 imported, 21 zero-share skipped,
    // 0 errors, remaining-values sum 973,783,656, 6-decimal shares
    // sum 170.491999; Sheet3: 156 imported, 2 skipped).
    final header = [
      '', '', 'رقم الوحدة', 'م/غ', 'الاسم', 'مساحة الوحدة (م²)',
      'سعر المتر (ج)', 'قيمة العين الكلية (ج)', 'المساحة المدفوعة (م²)',
      'المساحة المتبقية (م²)', 'القيمة المتبقية (ج)',
      'القيمة المتبقية مقدرة بالسهم',
    ];

    test('imports with composite codes and maps all 12 columns', () {
      final r = parseUnitsRows([
        header,
        [
          'محلات', 'الدور الأرضي', '1', '', '', '97', '275600',
          '26733200', '0', '97', '26733200', '4.680502395287686',
        ],
        [
          'محلات', 'الدور الأرضي', '2', '', '', '58', '240500',
          '13949000', '0', '58', '13949000', '2.442218960388877',
        ],
        // Fully settled unit — zero shares: skipped, listed, no error.
        [
          'محلات', 'الدور الأرضي', '13', '', '', '50', '195000',
          '9750000', '0', '0', '0', '0',
        ],
        // Same plain number «1» as the first row, but a different
        // floor/type — a different composite code, no duplicate error.
        [
          'شقق سكنية', 'الدور الأول علوي', '1', 'م', 'أحمد', '120',
          '36000', '4320000', '10', '110', '3960000', '0.693',
        ],
        ['', '', '', '', '', '', '', '', '', '', '', ''],
      ]);
      expect(r.hasErrors, isFalse);
      expect(r.errors, isEmpty);
      expect(r.units.length, 3);
      expect(r.skipped.length, 2);

      final shop = r.units.firstWhere(
          (u) => u.number == 'محلات - الدور الأرضي - 1');
      expect(shop.type, 'shop');
      expect(shop.floorLabel, 'الدور الأرضي');
      expect(shop.floor, 0);
      expect(shop.area, 97);
      expect(shop.meterValue, 275600);
      expect(shop.pricePerM2, 275600);
      expect(shop.value, 26733200);
      expect(shop.paidArea, 0);
      expect(shop.remainingArea, 97);
      expect(shop.remainingValue, 26733200);
      expect(shop.owner, '');
      expect(shop.flag, '');
      // 4.680502395287686 → rounded to 6 decimals (4.680502) → 4681
      // milli-shares (nearest milli above 4680.5).
      expect(shop.shares, 4681);

      final flat = r.units
          .firstWhere((u) => u.number == 'شقق سكنية - الدور الأول علوي - 1');
      expect(flat.type, 'apartment');
      expect(flat.owner, 'أحمد');
      expect(flat.flag, 'م');
      expect(flat.paidArea, 10);
      expect(flat.remainingArea, 110);
      expect(flat.remainingValue, 3960000);
      expect(flat.shares, 693);

      // 4681 + 2442 + 693
      expect(r.totalUnitShares, 7816);
      expect(
          r.units.fold(0.0, (s, u) => s + u.remainingValue), 44642200);

      final reasons = r.skipped.map((s) => s.reason).join('\n');
      expect(reasons, contains('أسهم صفرية (مسددة بالكامل)'));
      expect(reasons, contains('الدور الأرضي - 13'));
      expect(reasons, contains('صف فارغ'));
    });

    test('duplicate composite, non-numeric, negative and empty code are blocking errors', () {
      final r = parseUnitsRows([
        header,
        [
          'محلات', 'الدور الأرضي', '1', '', '', '97', '275600',
          '26733200', '0', '97', '26733200', '1.5',
        ],
        [
          'محلات', 'الدور الأرضي', '1', '', '', '97', '275600',
          '26733200', '0', '97', '26733200', '1.5',
        ],
        [
          'محلات', 'الدور الأرضي', '3', '', '', '31', '210600',
          '6528600', '0', '31', '6528600', 'abc',
        ],
        [
          'محلات', 'الدور الأرضي', '4', '', '', '62', '195000',
          '12090000', '0', '62', '12090000', '-1',
        ],
        [
          'محلات', 'الدور الأرضي', '', '', '', '62', '195000',
          '12090000', '0', '62', '12090000', '2.1',
        ],
      ]);
      expect(r.units.length, 1);
      expect(r.errors.length, 4);
      final msgs = r.errors.map((e) => e.message).join('\n');
      expect(msgs, contains('رقم وحدة مكرر'));
      expect(msgs, contains('غير صحيح'));
      expect(msgs, contains('سالباً'));
      expect(msgs, contains('رقم الوحدة فارغ'));
    });
  });

  group('Solver with decimal shares', () {
    test('accepts duplicate contributor names (distinguished by serial)', () {
      final units = [
        RealEstateUnit(
            number: 'U1', type: 'apartment', shares: scaleShares(3)),
      ];
      final contributors = [
        Contributor(name: 'ورثة', serial: '1', shares: scaleShares(2)),
        Contributor(name: 'ورثة', serial: '2', shares: scaleShares(1)),
      ];
      final r = LotterySolver.solve(
          units: units,
          contributors: contributors,
          settings: DrawSettings(),
          seed: 1);
      expect(r.status, DrawStatus.complete);
    });

    test('decimal shares solve exactly (0.125 + 0.875 = 1)', () {
      final units = [
        RealEstateUnit(
            number: 'U1', type: 'apartment', shares: scaleShares(1)),
      ];
      final contributors = [
        Contributor(name: 'A', shares: scaleShares(0.125)),
        Contributor(name: 'B', shares: scaleShares(0.875)),
      ];
      final r = LotterySolver.solve(
          units: units,
          contributors: contributors,
          settings: DrawSettings(),
          seed: 1);
      expect(r.status, DrawStatus.complete);
      expect(
          LotterySolver.verifyAllocation(
              units: units,
              contributors: contributors,
              allocations: r.allocations,
              settings: DrawSettings()),
          isEmpty);
    });
  });
}
