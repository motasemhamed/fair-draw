// Excel/CSV import, export and templates (spec §5, §11).
// XLSX via the `excel` package; CSV via a small quote-aware parser.
//
// Import rules — matched to the REAL shareholders table
// («كشف المساهمين»: title row, then a 9-column header row):
//   * The header row is AUTO-DETECTED: the first of the first 5 rows that
//     contains «الاسم» (contributors) / «رقم الوحدة» (units). Title rows
//     above it are skipped.
//   * All 9 columns are mapped: مسلسل، الاسم، عدد الأسهم، نسبة المساهمة،
//     قيمة السهم، إجمالي المبلغ، رقم التليفون، العنوان، ملاحظات
//     (English aliases are accepted too).
//   * Shares are DECIMALS — never truncated to int. They are stored scaled
//     (milli-shares, ×1000, see kShareScale in models.dart) so the solver
//     stays exact.
//   * Effective shares = عدد الأسهم if present, else نسبة المساهمة if
//     present. A literal 0 counts as "not entered" in this table (it is the
//     default in otherwise empty cells), so only values > 0 count as
//     present. When both are present, non-zero and different, عدد الأسهم
//     wins and a warning records both values.
//   * Skipped automatically (reported, never blocking): fully-empty rows,
//     the printed totals row (label starts with «الإجمالي» — in the real
//     table the label sits in the مسلسل column), rows with no name and no
//     shares, and named rows with no shares in either column (reported as
//     «بلا أسهم — لم تُستورد»).
//   * Duplicate names are a WARNING only — the real table has several
//     holders with the same name (e.g. «ورثة»); they are distinct people,
//     distinguished by مسلسل.
//   * Negative or non-numeric shares are BLOCKING errors.
import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'models.dart';

class ImportRowError {
  final int row;
  final String message;
  const ImportRowError(this.row, this.message);
}

/// One row that was skipped during import. Skips never block the import;
/// they are listed in the preview so the admin can review them.
class SkippedRow {
  final int row;
  final String reason;
  const SkippedRow(this.row, this.reason);
}

class ImportReport {
  final List<RealEstateUnit> units;
  final List<Contributor> contributors;
  final List<ImportRowError> errors;
  final List<String> warnings;
  final List<SkippedRow> skipped;
  final int totalUnitShares;
  final int totalContributorShares;

  const ImportReport({
    this.units = const [],
    this.contributors = const [],
    this.errors = const [],
    this.warnings = const [],
    this.skipped = const [],
    this.totalUnitShares = 0,
    this.totalContributorShares = 0,
  });

  bool get hasErrors => errors.isNotEmpty;
  int get imported => units.length + contributors.length;
  int get skippedCount => skipped.length;
  int get difference => totalUnitShares - totalContributorShares;
}

/// Parses a CSV string (handles quoted fields and CRLF).
/// Empty rows are KEPT (as empty lists) so reported row numbers stay true.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buf.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      row.add(buf.toString().trim());
      buf.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(buf.toString().trim());
      buf.clear();
      rows.add(row);
      row = <String>[];
    } else {
      buf.write(ch);
    }
  }
  if (buf.isNotEmpty || row.isNotEmpty) {
    row.add(buf.toString().trim());
    rows.add(row);
  }
  return rows;
}

/// Reads the first sheet of an XLSX file into rows of strings.
/// All rows are kept (including empty ones) so reported row numbers stay
/// true to the file.
List<List<String>> parseXlsx(Uint8List bytes) {
  final excel = Excel.decodeBytes(bytes);
  final sheetName = excel.tables.keys.first;
  final sheet = excel.tables[sheetName]!;
  return sheet.rows
      .map((r) => r.map((c) => (c?.value ?? '').toString().trim()).toList())
      .toList();
}

int _findCol(List<String> header, List<String> names) {
  for (var i = 0; i < header.length; i++) {
    final h = header[i].trim();
    if (names.any((n) => n == h)) return i;
  }
  return -1;
}

/// Finds the header row: the first of the first 5 rows containing [marker]
/// as an exact cell value. Returns -1 when no such row exists.
int _findHeaderRow(List<List<String>> rows, String marker) {
  final limit = rows.length < 5 ? rows.length : 5;
  for (var i = 0; i < limit; i++) {
    if (rows[i].any((c) => c.trim() == marker)) return i;
  }
  return -1;
}

String _cell(List<String> row, int idx) =>
    (idx >= 0 && idx < row.length) ? row[idx] : '';

int _parseInt(String s, int rowNo, List<ImportRowError> errors, String field) {
  final v = int.tryParse(s.replaceAll(',', '').trim());
  if (v == null) {
    errors.add(ImportRowError(rowNo, 'قيمة غير صحيحة في حقل $field: "$s".'));
    return 0;
  }
  return v;
}

double _parseDouble(String s) =>
    double.tryParse(s.replaceAll(',', '').trim()) ?? 0;

/// Parses a numeric cell. Returns null for empty cells AND for non-numeric
/// text (the caller decides whether that is an error).
double? _parseDoubleOrNull(String s) {
  final t = s.replaceAll(',', '').trim();
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

bool _isEmptyRow(List<String> row) =>
    row.every((c) => c.trim().isEmpty);

/// Validates + converts unit rows. The header row is auto-detected
/// (first of the first 5 rows containing «رقم الوحدة»).
ImportReport parseUnitsRows(List<List<String>> rows) {
  final errors = <ImportRowError>[];
  final warnings = <String>[];
  final skipped = <SkippedRow>[];
  final units = <RealEstateUnit>[];
  if (rows.isEmpty) {
    return const ImportReport(
        errors: [ImportRowError(0, 'الملف فارغ.')]);
  }
  final headerIdx = _findHeaderRow(rows, 'رقم الوحدة');
  if (headerIdx < 0) {
    errors.add(const ImportRowError(1,
        'لم يتم العثور على صف العناوين (يجب أن يحتوي على "رقم الوحدة"). تأكد أن أحد الصفوف الخمسة الأولى هو صف العناوين.'));
    return ImportReport(errors: errors);
  }
  final header = rows[headerIdx];
  final cNum = _findCol(header, ['رقم الوحدة', 'number', 'unit', 'رقم']);
  final cType = _findCol(header, ['النوع', 'type']);
  final cFloor = _findCol(header, ['الدور', 'floor']);
  final cArea = _findCol(header, ['المساحة', 'area']);
  final cFacade = _findCol(header, ['الواجهة', 'facade']);
  final cLocation = _findCol(header, ['الموقع', 'location']);
  final cValue = _findCol(header, ['القيمة', 'value']);
  final cPpm = _findCol(header, ['سعر المتر', 'price_per_m2', 'pricePerM2']);
  final cShares = _findCol(header, ['الأسهم', 'shares', 'عدد الأسهم']);
  final cDesc = _findCol(header, ['الوصف', 'description']);
  final cNotes = _findCol(header, ['ملاحظات', 'notes']);
  if (cNum < 0 || cShares < 0) {
    errors.add(const ImportRowError(
        1, 'لم يتم العثور على عمودي "رقم الوحدة" و"الأسهم" في صف العناوين.'));
    return ImportReport(errors: errors);
  }
  final seen = <String>{};
  for (var r = headerIdx + 1; r < rows.length; r++) {
    final row = rows[r];
    final rowNo = r + 1;
    if (_isEmptyRow(row)) {
      skipped.add(SkippedRow(rowNo, 'صف فارغ.'));
      continue;
    }
    final number = _cell(row, cNum);
    if (number.isEmpty) {
      errors.add(ImportRowError(rowNo, 'رقم الوحدة فارغ.'));
      continue;
    }
    if (!seen.add(number)) {
      errors.add(ImportRowError(rowNo, 'رقم وحدة مكرر: $number.'));
      continue;
    }
    final sharesRaw = _cell(row, cShares);
    final sharesD = _parseDoubleOrNull(sharesRaw);
    if (sharesD == null) {
      errors.add(ImportRowError(rowNo,
          'الوحدة $number: عدد الأسهم غير صحيح: "$sharesRaw".'));
      continue;
    }
    if (sharesD <= 0) {
      errors.add(ImportRowError(
          rowNo, 'الوحدة $number: عدد الأسهم يجب أن يكون أكبر من صفر.'));
      continue;
    }
    final typeRaw = _cell(row, cType);
    final type = (typeRaw.contains('محل') ||
            typeRaw.toLowerCase().contains('shop'))
        ? 'shop'
        : 'apartment';
    units.add(RealEstateUnit(
      number: number,
      type: type,
      floor: _parseInt(_cell(row, cFloor), rowNo, errors, 'الدور'),
      area: _parseDouble(_cell(row, cArea)),
      facade: _cell(row, cFacade),
      location: _cell(row, cLocation),
      value: _parseDouble(_cell(row, cValue)),
      pricePerM2: cPpm >= 0 ? _parseDouble(_cell(row, cPpm)) : null,
      shares: scaleShares(sharesD),
      description: _cell(row, cDesc),
      notes: _cell(row, cNotes),
    ));
  }
  final total = units.fold(0, (s, u) => s + u.shares);
  return ImportReport(
      units: units,
      errors: errors,
      warnings: warnings,
      skipped: skipped,
      totalUnitShares: total);
}

/// Validates + converts contributor rows — matched to the real table
/// «كشف المساهمين» (title row, then the 9-column header row).
/// Effective shares = عدد الأسهم if present (> 0), else نسبة المساهمة if
/// present (> 0). A literal 0 counts as "not entered". Both present,
/// non-zero and different → عدد الأسهم wins + a warning with both values.
/// Named rows with no shares in either column are SKIPPED with a report
/// («بلا أسهم — لم تُستورد») and never block the import. Duplicate names
/// are a warning only (distinguished by مسلسل).
ImportReport parseContributorsRows(List<List<String>> rows) {
  final errors = <ImportRowError>[];
  final warnings = <String>[];
  final skipped = <SkippedRow>[];
  final contributors = <Contributor>[];
  if (rows.isEmpty) {
    return const ImportReport(
        errors: [ImportRowError(0, 'الملف فارغ.')]);
  }
  final headerIdx = _findHeaderRow(rows, 'الاسم');
  if (headerIdx < 0) {
    errors.add(const ImportRowError(1,
        'لم يتم العثور على صف العناوين (يجب أن يحتوي على "الاسم"). تأكد أن أحد الصفوف الخمسة الأولى هو صف العناوين.'));
    return ImportReport(errors: errors);
  }
  final header = rows[headerIdx];
  final cSerial = _findCol(header, ['مسلسل', 'serial', 'م']);
  final cName = _findCol(header, ['الاسم', 'name', 'المساهم']);
  final cShares = _findCol(header, ['عدد الأسهم', 'الأسهم', 'shares']);
  final cContrib = _findCol(
      header, ['نسبة المساهمة', 'النسبة', 'نسبة', 'contrib', 'contribution']);
  final cShareValue =
      _findCol(header, ['قيمة السهم', 'share_value', 'shareValue']);
  final cTotalAmount = _findCol(header,
      ['إجمالي المبلغ', 'المبلغ', 'total_amount', 'totalAmount']);
  final cPhone = _findCol(
      header, ['رقم التليفون', 'الهاتف', 'التليفون', 'phone']);
  final cAddress = _findCol(header, ['العنوان', 'address']);
  final cNotes = _findCol(header, ['ملاحظات', 'notes']);
  if (cName < 0) {
    errors.add(const ImportRowError(
        1, 'لم يتم العثور على عمود "الاسم" في صف العناوين.'));
    return ImportReport(errors: errors);
  }
  if (cShares < 0 && cContrib < 0) {
    errors.add(const ImportRowError(1,
        'لم يتم العثور على عمود "عدد الأسهم" أو "نسبة المساهمة" في صف العناوين.'));
    return ImportReport(errors: errors);
  }
  final seenNames = <String>{};
  for (var r = headerIdx + 1; r < rows.length; r++) {
    final row = rows[r];
    final rowNo = r + 1;
    if (_isEmptyRow(row)) {
      skipped.add(SkippedRow(rowNo, 'صف فارغ.'));
      continue;
    }
    final serial = _cell(row, cSerial);
    final name = _cell(row, cName);
    // Printed totals row: in the real table the label sits in the مسلسل
    // column («الإجمالي المطبوع في آخر الكشف») — it is not a holder.
    if (serial.startsWith('الإجمالي') || name.startsWith('الإجمالي')) {
      skipped.add(SkippedRow(
          rowNo, 'صف الإجمالي المطبوع في آخر الكشف — ليس مساهماً.'));
      continue;
    }
    final sharesRaw = _cell(row, cShares);
    final contribRaw = _cell(row, cContrib);
    final sharesD = _parseDoubleOrNull(sharesRaw);
    final contribD = _parseDoubleOrNull(contribRaw);
    if (sharesD == null && sharesRaw.isNotEmpty) {
      errors.add(ImportRowError(rowNo,
          'المساهم $name: عدد الأسهم غير صحيح: "$sharesRaw".'));
      continue;
    }
    if (contribD == null && contribRaw.isNotEmpty) {
      errors.add(ImportRowError(rowNo,
          'المساهم $name: نسبة المساهمة غير صحيحة: "$contribRaw".'));
      continue;
    }
    if ((sharesD ?? 0) < 0 || (contribD ?? 0) < 0) {
      errors.add(ImportRowError(
          rowNo, 'المساهم $name: عدد الأسهم لا يمكن أن يكون سالباً.'));
      continue;
    }
    // A literal 0 means "not entered" in this table, so only values > 0
    // count as present.
    final hasShares = sharesD != null && sharesD > 0;
    final hasContrib = contribD != null && contribD > 0;
    if (!hasShares && !hasContrib) {
      if (name.isEmpty) {
        skipped.add(SkippedRow(rowNo, 'صف بلا اسم وبلا أسهم.'));
      } else {
        skipped.add(
            SkippedRow(rowNo, '«$name» — بلا أسهم — لم تُستورد.'));
      }
      continue;
    }
    if (name.isEmpty) {
      final eff = hasShares ? sharesD! : contribD!;
      skipped.add(SkippedRow(rowNo,
          'صف بلا اسم رغم وجود أسهم (${fmtShares(scaleShares(eff))}) — لم يُستورد.'));
      continue;
    }
    final effective = hasShares ? sharesD! : contribD!;
    if (hasShares && hasContrib && sharesD != contribD) {
      warnings.add('الصف $rowNo: «$name» — عدد الأسهم (${fmtShares(scaleShares(sharesD!))}) يختلف عن نسبة المساهمة (${fmtShares(scaleShares(contribD!))}) — اعتُمد عدد الأسهم.');
    }
    if (!seenNames.add(name.trim())) {
      warnings.add('الصف $rowNo: اسم مكرر «$name» (مسلسل: ${serial.isEmpty ? '—' : serial}) — تم استيراده كمساهم منفصل، راجع قبل الاعتماد.');
    }
    contributors.add(Contributor(
      serial: serial,
      name: name,
      phone: _cell(row, cPhone),
      shares: scaleShares(effective),
      contrib: contribD ?? 0,
      shareValue: _parseDouble(_cell(row, cShareValue)),
      totalAmount: _parseDouble(_cell(row, cTotalAmount)),
      address: _cell(row, cAddress),
      notes: _cell(row, cNotes),
    ));
  }
  final total = contributors.fold(0, (s, c) => s + c.shares);
  return ImportReport(
      contributors: contributors,
      errors: errors,
      warnings: warnings,
      skipped: skipped,
      totalContributorShares: total);
}

// ---- templates ----
Uint8List buildUnitsTemplate() {
  final excel = Excel.createExcel();
  excel.delete('Sheet1');
  final sheet = excel['الوحدات'];
  sheet.appendRow(
      [TextCellValue('كشف الوحدات العقارية — القرعة العادلة')]);
  sheet.appendRow([
    TextCellValue('رقم الوحدة'), TextCellValue('النوع'), TextCellValue('الدور'),
    TextCellValue('المساحة'), TextCellValue('الواجهة'), TextCellValue('الموقع'),
    TextCellValue('القيمة'), TextCellValue('سعر المتر'), TextCellValue('الأسهم'),
    TextCellValue('الوصف'), TextCellValue('ملاحظات'),
  ]);
  sheet.appendRow([
    TextCellValue('M-01'), TextCellValue('محل تجاري'), IntCellValue(0),
    DoubleCellValue(120), TextCellValue('واجهة رئيسية'),
    TextCellValue('الدور الأرضي'), DoubleCellValue(2400000),
    DoubleCellValue(20000), DoubleCellValue(100),
    TextCellValue('محل بالمدخل'), TextCellValue(''),
  ]);
  return Uint8List.fromList(excel.encode()!);
}

/// Contributors template — same 9-column format as the real table
/// «كشف المساهمين»: title row + header row + sample rows (one with a
/// fractional share count, to show decimals are allowed).
Uint8List buildContributorsTemplate() {
  final excel = Excel.createExcel();
  excel.delete('Sheet1');
  final sheet = excel['المساهمون'];
  sheet.appendRow(
      [TextCellValue('كشف السادة المساهمين — القرعة العادلة')]);
  sheet.appendRow([
    TextCellValue('مسلسل'), TextCellValue('الاسم'),
    TextCellValue('عدد الأسهم'), TextCellValue('نسبة المساهمة'),
    TextCellValue('قيمة السهم'), TextCellValue('إجمالي المبلغ'),
    TextCellValue('رقم التليفون'), TextCellValue('العنوان'),
    TextCellValue('ملاحظات'),
  ]);
  sheet.appendRow([
    TextCellValue('1'), TextCellValue('أحمد محمود'),
    DoubleCellValue(60), DoubleCellValue(60), DoubleCellValue(100000),
    DoubleCellValue(6000000), TextCellValue('01000000001'),
    TextCellValue('شارع مثال — أسيوط'), TextCellValue(''),
  ]);
  sheet.appendRow([
    TextCellValue('2'), TextCellValue('سلمى طه'),
    DoubleCellValue(40.5), DoubleCellValue(40.5), DoubleCellValue(100000),
    DoubleCellValue(4050000), TextCellValue('01000000002'),
    TextCellValue(''), TextCellValue(''),
  ]);
  return Uint8List.fromList(excel.encode()!);
}

// ---- export ----
Uint8List buildFullExport({
  required List<RealEstateUnit> units,
  required List<Contributor> contributors,
  required List<DrawVersion> draws,
  required List<SwapRequest> swaps,
  required String Function(String) unitNumber,
  required String Function(String) contributorName,
}) {
  final excel = Excel.createExcel();
  excel.delete('Sheet1');
  final uSheet = excel['الوحدات'];
  uSheet.appendRow([
    TextCellValue('رقم الوحدة'), TextCellValue('النوع'), TextCellValue('الدور'),
    TextCellValue('المساحة'), TextCellValue('الواجهة'), TextCellValue('الموقع'),
    TextCellValue('القيمة'), TextCellValue('سعر المتر'), TextCellValue('الأسهم'),
    TextCellValue('الحالة'),
  ]);
  for (final u in units) {
    uSheet.appendRow([
      TextCellValue(u.number), TextCellValue(u.typeLabel),
      IntCellValue(u.floor), DoubleCellValue(u.area),
      TextCellValue(u.facade), TextCellValue(u.location),
      DoubleCellValue(u.value),
      DoubleCellValue(u.pricePerM2 ?? 0), DoubleCellValue(unscaleShares(u.shares)),
      TextCellValue(u.isExcluded ? 'مستثناة' : 'متاحة'),
    ]);
  }
  final cSheet = excel['المساهمون'];
  cSheet.appendRow([
    TextCellValue('مسلسل'), TextCellValue('الاسم'),
    TextCellValue('عدد الأسهم'), TextCellValue('نسبة المساهمة'),
    TextCellValue('قيمة السهم'), TextCellValue('إجمالي المبلغ'),
    TextCellValue('رقم التليفون'), TextCellValue('العنوان'),
    TextCellValue('ملاحظات'),
  ]);
  for (final c in contributors) {
    cSheet.appendRow([
      TextCellValue(c.serial), TextCellValue(c.name),
      DoubleCellValue(unscaleShares(c.shares)), DoubleCellValue(c.contrib),
      DoubleCellValue(c.shareValue), DoubleCellValue(c.totalAmount),
      TextCellValue(c.phone), TextCellValue(c.address),
      TextCellValue(c.notes),
    ]);
  }
  final dSheet = excel['نتائج القرعة'];
  dSheet.appendRow([
    TextCellValue('نسخة القرعة'), TextCellValue('الحالة'),
    TextCellValue('البذرة'), TextCellValue('البصمة'),
    TextCellValue('رقم الوحدة'), TextCellValue('المساهم'),
    TextCellValue('الأسهم'), TextCellValue('النسبة %'),
  ]);
  for (final d in draws) {
    if (d.status != DrawStatus.complete) {
      dSheet.appendRow([
        IntCellValue(d.number), TextCellValue(d.status.label),
        IntCellValue(d.seed), TextCellValue(d.fingerprint),
        TextCellValue(''), TextCellValue(''), TextCellValue(''),
        TextCellValue(''),
      ]);
      continue;
    }
    for (final alloc in d.allocations) {
      final unitShares = units
          .firstWhere((u) => u.id == alloc.unitId,
              orElse: () => RealEstateUnit(
                  number: '?', type: 'apartment', shares: kShareScale))
          .shares;
      for (final item in alloc.items) {
        dSheet.appendRow([
          IntCellValue(d.number), TextCellValue(d.status.label),
          IntCellValue(d.seed), TextCellValue(d.fingerprint),
          TextCellValue(unitNumber(alloc.unitId)),
          TextCellValue(contributorName(item.contributorId)),
          DoubleCellValue(unscaleShares(item.shares)),
          DoubleCellValue(unitShares > 0
              ? item.shares * 100 / unitShares
              : 0),
        ]);
      }
    }
  }
  final sSheet = excel['المبادلات'];
  sSheet.appendRow([
    TextCellValue('الطرف الأول'), TextCellValue('الطرف الثاني'),
    TextCellValue('وحدة الطرف الأول'), TextCellValue('وحدة الطرف الثاني'),
    TextCellValue('الأسهم'), TextCellValue('قيمة حصة الأول'),
    TextCellValue('قيمة حصة الثاني'), TextCellValue('الفرق المالي'),
    TextCellValue('المستحق'), TextCellValue('الحالة'), TextCellValue('السداد'),
  ]);
  for (final s in swaps) {
    sSheet.appendRow([
      TextCellValue(contributorName(s.fromContributorId)),
      TextCellValue(contributorName(s.toContributorId)),
      TextCellValue(unitNumber(s.fromUnitId)),
      TextCellValue(unitNumber(s.toUnitId)),
      DoubleCellValue(unscaleShares(s.shares)),
      DoubleCellValue(s.fromValue), DoubleCellValue(s.toValue),
      DoubleCellValue(s.difference),
      TextCellValue(s.compensatedPartyId.isEmpty
          ? 'لا يوجد'
          : contributorName(s.compensatedPartyId)),
      TextCellValue(s.status),
      TextCellValue(s.compensationStatus),
    ]);
  }
  return Uint8List.fromList(excel.encode()!);
}

String buildUnitsCsv(List<RealEstateUnit> units) {
  final buf = StringBuffer('رقم الوحدة,النوع,الدور,المساحة,الواجهة,الموقع,القيمة,سعر المتر,الأسهم,الوصف,ملاحظات\n');
  String esc(String s) =>
      s.contains(',') || s.contains('"') ? '"${s.replaceAll('"', '""')}"' : s;
  for (final u in units) {
    buf.writeln(
        '${esc(u.number)},${esc(u.typeLabel)},${u.floor},${u.area},${esc(u.facade)},${esc(u.location)},${u.value},${u.pricePerM2 ?? ''},${fmtShares(u.shares)},${esc(u.description)},${esc(u.notes)}');
  }
  return buf.toString();
}

String buildContributorsCsv(List<Contributor> contributors) {
  final buf = StringBuffer(
      'مسلسل,الاسم,عدد الأسهم,نسبة المساهمة,قيمة السهم,إجمالي المبلغ,رقم التليفون,العنوان,ملاحظات\n');
  String esc(String s) =>
      s.contains(',') || s.contains('"') ? '"${s.replaceAll('"', '""')}"' : s;
  for (final c in contributors) {
    buf.writeln(
        '${esc(c.serial)},${esc(c.name)},${fmtShares(c.shares)},${c.contrib},${c.shareValue},${c.totalAmount},${esc(c.phone)},${esc(c.address)},${esc(c.notes)}');
  }
  return buf.toString();
}
