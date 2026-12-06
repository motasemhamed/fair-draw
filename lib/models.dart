// Pure-Dart data models for القرعة العادلة (no Flutter imports, so the
// solver and models can be unit-tested with plain `dart test`).
// All money values are in EGP (double).
//
// Shares are stored as SCALED INTEGERS (milli-shares): 1 share = 1000.
// The real shareholders table has decimal shares (0.125, 0.875, 1.5, 1.66,
// 3.372, …) and the solver must stay EXACT — so every share count in the
// models/solver is an int in milli-shares and the solver only ever does
// integer arithmetic. Totals and remainders are therefore exact, and no
// `==` on doubles is ever used for shares. Display always goes through
// [fmtShares]/[unscaleShares]; input always goes through [scaleShares].
const int kShareScale = 1000;

/// Scales a display share value (e.g. 3.372) to exact milli-shares (3372).
/// Values with more than 3 decimals are rounded to the nearest milli-share.
int scaleShares(double v) => (v * kShareScale).round();

/// Back to a display value (e.g. 3372 -> 3.372).
double unscaleShares(int scaled) => scaled / kShareScale;

/// Formats scaled shares for display: up to 3 decimals, trailing zeros
/// trimmed ("170.492", "100", "0.125").
String fmtShares(int scaled) {
  final neg = scaled < 0;
  final abs = scaled.abs();
  final whole = abs ~/ kShareScale;
  final frac = abs % kShareScale;
  var s = whole.toString();
  if (frac != 0) {
    var f = frac.toString().padLeft(3, '0');
    f = f.replaceAll(RegExp(r'0+$'), '');
    s = '$s.$f';
  }
  return neg ? '-$s' : s;
}

/// Parses a user-typed share value ("3.372", "100", "0.125").
/// Returns null when the text is not a number.
double? tryParseShares(String s) {
  final t = s.replaceAll(',', '').trim();
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// Process-wide counter appended to generated ids. [DateTime.now()] has
/// coarse granularity on some machines — back-to-back calls routinely return
/// the same microsecond — so a bare timestamp is NOT a unique id: two
/// objects built in the same microsecond used to get the SAME id, which
/// collapsed the solver's id-keyed maps (a contributor's shares vanished
/// from `remaining`) and made a solvable draw report noSolution. That is the
/// flaky CI failure of Build #5 (the solver itself is deterministic and
/// solves the demo tower on attempt 1 with unique ids). The strictly
/// increasing counter makes every generated id unique within the process,
/// whatever the clock does.
int _uidCounter = 0;

String _uid() =>
    '${DateTime.now().microsecondsSinceEpoch}_${++_uidCounter}';

/// A real-estate unit (shop or apartment) with an approved share value.
class RealEstateUnit {
  String id;
  String number; // رقم الوحدة (unique). In the real units file this is the
  // COMPOSITE code «type - floor - number» (e.g. «محلات - الدور الأرضي - 1»)
  // because plain numbers repeat across floors.
  String type; // 'shop' | 'apartment'
  int floor;
  String floorLabel; // الدور كما ورد في الملف («الدور الأرضي» …) — the
  // real file's floor is text, not a number; kept for display.
  double area; // m² — «مساحة الوحدة (م²)»
  String facade; // الواجهة والموقع
  String location;
  String description;
  String status; // 'available' | 'excluded'
  double value; // «قيمة العين الكلية (ج)» (EGP)
  double? pricePerM2;
  double meterValue; // «سعر المتر (ج)» (EGP/m²) — same value as
  // pricePerM2; kept as a plain double (default 0) for the new import.
  double paidArea; // «المساحة المدفوعة (م²)»
  double remainingArea; // «المساحة المتبقية (م²)»
  double remainingValue; // «القيمة المتبقية (ج)» (EGP)
  String owner; // «الاسم» — display only
  String flag; // «م/غ» — display only
  int shares; // عدد الأسهم المعادل لقيمة الوحدة — scaled (milli-shares, ×1000)
  String factors; // عوامل التقييم الإضافية
  String notes;
  DateTime updatedAt;
  String updatedBy;

  RealEstateUnit({
    String? id,
    required this.number,
    required this.type,
    this.floor = 0,
    this.floorLabel = '',
    this.area = 0,
    this.facade = '',
    this.location = '',
    this.description = '',
    this.status = 'available',
    this.value = 0,
    this.pricePerM2,
    this.meterValue = 0,
    this.paidArea = 0,
    this.remainingArea = 0,
    this.remainingValue = 0,
    this.owner = '',
    this.flag = '',
    required this.shares,
    this.factors = '',
    this.notes = '',
    DateTime? updatedAt,
    this.updatedBy = 'admin',
  })  : id = id ?? _uid(),
        updatedAt = updatedAt ?? DateTime.now();

  bool get isExcluded => status == 'excluded';
  String get typeLabel => type == 'shop' ? 'محل تجاري' : 'شقة سكنية';
  double get valuePerShare => shares > 0 ? value / shares : 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'type': type,
        'floor': floor,
        'floorLabel': floorLabel,
        'area': area,
        'facade': facade,
        'location': location,
        'description': description,
        'status': status,
        'value': value,
        'pricePerM2': pricePerM2,
        'meterValue': meterValue,
        'paidArea': paidArea,
        'remainingArea': remainingArea,
        'remainingValue': remainingValue,
        'owner': owner,
        'flag': flag,
        'shares': shares,
        'factors': factors,
        'notes': notes,
        'updatedAt': updatedAt.toIso8601String(),
        'updatedBy': updatedBy,
      };

  factory RealEstateUnit.fromJson(Map<String, dynamic> j) => RealEstateUnit(
        id: j['id'] as String?,
        number: (j['number'] ?? '').toString(),
        type: (j['type'] ?? 'apartment').toString(),
        floor: (j['floor'] as num? ?? 0).toInt(),
        floorLabel: (j['floorLabel'] ?? '').toString(),
        area: (j['area'] as num? ?? 0).toDouble(),
        facade: (j['facade'] ?? '').toString(),
        location: (j['location'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        status: (j['status'] ?? 'available').toString(),
        value: (j['value'] as num? ?? 0).toDouble(),
        pricePerM2: (j['pricePerM2'] as num?)?.toDouble(),
        // Older stored units only have pricePerM2; use it as the meter
        // value when meterValue is absent.
        meterValue: (j['meterValue'] as num? ??
                j['pricePerM2'] as num? ??
                0)
            .toDouble(),
        paidArea: (j['paidArea'] as num? ?? 0).toDouble(),
        remainingArea: (j['remainingArea'] as num? ?? 0).toDouble(),
        remainingValue: (j['remainingValue'] as num? ?? 0).toDouble(),
        owner: (j['owner'] ?? '').toString(),
        flag: (j['flag'] ?? '').toString(),
        shares: (j['shares'] as num? ?? 0).toInt(),
        factors: (j['factors'] ?? '').toString(),
        notes: (j['notes'] ?? '').toString(),
        updatedAt: j['updatedAt'] != null
            ? DateTime.tryParse(j['updatedAt'].toString()) ?? DateTime.now()
            : DateTime.now(),
        updatedBy: (j['updatedBy'] ?? 'admin').toString(),
      );
}

/// A contributor (shareholder) — fields mirror the real table
/// «كشف المساهمين»: مسلسل، الاسم، عدد الأسهم، نسبة المساهمة، قيمة السهم،
/// إجمالي المبلغ، رقم التليفون، العنوان، ملاحظات.
/// [shares] is the EFFECTIVE share count, scaled (milli-shares, ×1000);
/// [contrib] keeps the raw نسبة المساهمة value for reference.
class Contributor {
  String id;
  String serial; // مسلسل (distinguishes duplicate names, e.g. «ورثة»)
  String name;
  String phone; // رقم التليفون
  int shares; // الأسهم الفعالة — scaled (milli-shares, ×1000)
  double contrib; // نسبة المساهمة كما وردت في الكشف (معلومة مرجعية)
  double shareValue; // قيمة السهم (ج.م.)
  double totalAmount; // إجمالي المبلغ (ج.م.)
  String address; // العنوان
  String contact;
  String notes;
  String status; // 'active' | 'inactive'

  Contributor({
    String? id,
    this.serial = '',
    required this.name,
    this.phone = '',
    required this.shares,
    this.contrib = 0,
    this.shareValue = 0,
    this.totalAmount = 0,
    this.address = '',
    this.contact = '',
    this.notes = '',
    this.status = 'active',
  }) : id = id ?? _uid();

  Map<String, dynamic> toJson() => {
        'id': id,
        'serial': serial,
        'name': name,
        'phone': phone,
        'shares': shares,
        'contrib': contrib,
        'shareValue': shareValue,
        'totalAmount': totalAmount,
        'address': address,
        'contact': contact,
        'notes': notes,
        'status': status,
      };

  factory Contributor.fromJson(Map<String, dynamic> j) => Contributor(
        id: j['id'] as String?,
        serial: (j['serial'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        shares: (j['shares'] as num? ?? 0).toInt(),
        contrib: (j['contrib'] as num? ?? 0).toDouble(),
        shareValue: (j['shareValue'] as num? ?? 0).toDouble(),
        totalAmount: (j['totalAmount'] as num? ?? 0).toDouble(),
        address: (j['address'] ?? '').toString(),
        contact: (j['contact'] ?? '').toString(),
        notes: (j['notes'] ?? '').toString(),
        status: (j['status'] ?? 'active').toString(),
      );
}

/// One piece of an allocation: [shares] of [contributorId] in a unit.
class AllocationItem {
  final String contributorId;
  final int shares;
  const AllocationItem({required this.contributorId, required this.shares});

  Map<String, dynamic> toJson() =>
      {'contributorId': contributorId, 'shares': shares};

  factory AllocationItem.fromJson(Map<String, dynamic> j) => AllocationItem(
        contributorId: (j['contributorId'] ?? '').toString(),
        shares: (j['shares'] as num? ?? 0).toInt(),
      );
}

/// Full allocation of one unit: the items must sum exactly to the unit shares.
class DrawAllocation {
  final String unitId;
  final List<AllocationItem> items;
  const DrawAllocation({required this.unitId, required this.items});

  int get totalShares => items.fold(0, (s, i) => s + i.shares);

  Map<String, dynamic> toJson() => {
        'unitId': unitId,
        'items': items.map((i) => i.toJson()).toList(),
      };

  factory DrawAllocation.fromJson(Map<String, dynamic> j) => DrawAllocation(
        unitId: (j['unitId'] ?? '').toString(),
        items: ((j['items'] as List?) ?? [])
            .map((e) => AllocationItem.fromJson(
                (e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// Allocation rules (spec §6). Defaults are TEMPORARY (spec §20) and are
/// labelled as such in Settings; the admin can change them before a draw.
class DrawSettings {
  bool splitAllowed; // توزيع أسهم المساهم على أكثر من وحدة
  bool coOwnershipAllowed; // اشتراك أكثر من مساهم في وحدة واحدة
  int maxCoOwners; // الحد الأقصى للمشتركين في الوحدة
  List<String> excludedUnitIds; // وحدات مستثناة من القرعة
  int timeLimitSeconds; // حد زمني للبحث
  int versionsRequested; // عدد نسخ القرعة المطلوبة
  bool isDefault; // true = إعدادات افتراضية مؤقتة لم تُعتمد نهائياً

  DrawSettings({
    this.splitAllowed = true,
    this.coOwnershipAllowed = true,
    this.maxCoOwners = 10,
    List<String>? excludedUnitIds,
    this.timeLimitSeconds = 60,
    this.versionsRequested = 3,
    this.isDefault = true,
  }) : excludedUnitIds = excludedUnitIds ?? [];

  Map<String, dynamic> toJson() => {
        'splitAllowed': splitAllowed,
        'coOwnershipAllowed': coOwnershipAllowed,
        'maxCoOwners': maxCoOwners,
        'excludedUnitIds': excludedUnitIds,
        'timeLimitSeconds': timeLimitSeconds,
        'versionsRequested': versionsRequested,
        'isDefault': isDefault,
      };

  factory DrawSettings.fromJson(Map<String, dynamic> j) => DrawSettings(
        splitAllowed: j['splitAllowed'] as bool? ?? true,
        coOwnershipAllowed: j['coOwnershipAllowed'] as bool? ?? true,
        maxCoOwners: (j['maxCoOwners'] as num? ?? 10).toInt(),
        excludedUnitIds: ((j['excludedUnitIds'] as List?) ?? [])
            .map((e) => e.toString())
            .toList(),
        timeLimitSeconds: (j['timeLimitSeconds'] as num? ?? 60).toInt(),
        versionsRequested: (j['versionsRequested'] as num? ?? 3).toInt(),
        isDefault: j['isDefault'] as bool? ?? true,
      );
}

enum DrawStatus { complete, noSolution, timeout, dataError }

extension DrawStatusLabel on DrawStatus {
  String get label {
    switch (this) {
      case DrawStatus.complete:
        return 'حل كامل وصحيح';
      case DrawStatus.noSolution:
        return 'ثبت عدم وجود حل';
      case DrawStatus.timeout:
        return 'انتهت المهلة دون نتيجة محسومة';
      case DrawStatus.dataError:
        return 'أخطاء في البيانات';
    }
  }
}

/// One version of a draw (spec §7): a complete, verified allocation.
class DrawVersion {
  String id;
  int number;
  int seed;
  String algorithmVersion;
  DateTime startedAt;
  DateTime finishedAt;
  DrawStatus status;
  List<DrawAllocation> allocations;
  int attempts;
  String fingerprint; // SHA-256 of the canonical allocation JSON
  String? message;
  Map<String, dynamic> settingsSnapshot;
  bool approved;

  DrawVersion({
    String? id,
    required this.number,
    required this.seed,
    this.algorithmVersion = 'solver-v1',
    DateTime? startedAt,
    DateTime? finishedAt,
    this.status = DrawStatus.dataError,
    List<DrawAllocation>? allocations,
    this.attempts = 0,
    this.fingerprint = '',
    this.message,
    Map<String, dynamic>? settingsSnapshot,
    this.approved = false,
  })  : id = id ?? _uid(),
        startedAt = startedAt ?? DateTime.now(),
        finishedAt = finishedAt ?? DateTime.now(),
        allocations = allocations ?? [],
        settingsSnapshot = settingsSnapshot ?? {};

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'seed': seed,
        'algorithmVersion': algorithmVersion,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': finishedAt.toIso8601String(),
        'status': status.name,
        'allocations': allocations.map((a) => a.toJson()).toList(),
        'attempts': attempts,
        'fingerprint': fingerprint,
        'message': message,
        'settingsSnapshot': settingsSnapshot,
        'approved': approved,
      };

  factory DrawVersion.fromJson(Map<String, dynamic> j) => DrawVersion(
        id: j['id'] as String?,
        number: (j['number'] as num? ?? 0).toInt(),
        seed: (j['seed'] as num? ?? 0).toInt(),
        algorithmVersion: (j['algorithmVersion'] ?? 'solver-v1').toString(),
        startedAt: j['startedAt'] != null
            ? DateTime.tryParse(j['startedAt'].toString()) ?? DateTime.now()
            : DateTime.now(),
        finishedAt: j['finishedAt'] != null
            ? DateTime.tryParse(j['finishedAt'].toString()) ?? DateTime.now()
            : DateTime.now(),
        status: DrawStatus.values.firstWhere(
            (e) => e.name == (j['status'] ?? 'dataError'),
            orElse: () => DrawStatus.dataError),
        allocations: ((j['allocations'] as List?) ?? [])
            .map((e) =>
                DrawAllocation.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        attempts: (j['attempts'] as num? ?? 0).toInt(),
        fingerprint: (j['fingerprint'] ?? '').toString(),
        message: j['message']?.toString(),
        settingsSnapshot: ((j['settingsSnapshot'] as Map?) ?? {})
            .cast<String, dynamic>(),
        approved: j['approved'] as bool? ?? false,
      );
}

/// A swap request between two contributors (spec §9). The original draw is
/// never modified; a swap is an independent transaction linked to it.
class SwapRequest {
  String id;
  String drawVersionId;
  String fromContributorId;
  String toContributorId;
  String fromUnitId;
  String toUnitId;
  int shares;
  double fromValue; // قيمة حصة الطرف الأول (وفق التقييم المعتمد)
  double toValue; // قيمة حصة الطرف الثاني
  double difference; // الفرق المالي
  String compensatedPartyId; // الطرف المستحق للتعويض ('' إذا لا فرق)
  String status; // 'pending' | 'approved' | 'rejected' | 'completed'
  bool fromApproved;
  bool toApproved;
  String compensationStatus; // 'none' | 'pending' | 'paid'
  DateTime createdAt;
  String? note;

  SwapRequest({
    String? id,
    required this.drawVersionId,
    required this.fromContributorId,
    required this.toContributorId,
    required this.fromUnitId,
    required this.toUnitId,
    required this.shares,
    required this.fromValue,
    required this.toValue,
    required this.difference,
    this.compensatedPartyId = '',
    this.status = 'pending',
    this.fromApproved = false,
    this.toApproved = false,
    this.compensationStatus = 'none',
    DateTime? createdAt,
    this.note,
  })  : id = id ?? _uid(),
        createdAt = createdAt ?? DateTime.now();

  bool get bothApproved => fromApproved && toApproved;

  Map<String, dynamic> toJson() => {
        'id': id,
        'drawVersionId': drawVersionId,
        'fromContributorId': fromContributorId,
        'toContributorId': toContributorId,
        'fromUnitId': fromUnitId,
        'toUnitId': toUnitId,
        'shares': shares,
        'fromValue': fromValue,
        'toValue': toValue,
        'difference': difference,
        'compensatedPartyId': compensatedPartyId,
        'status': status,
        'fromApproved': fromApproved,
        'toApproved': toApproved,
        'compensationStatus': compensationStatus,
        'createdAt': createdAt.toIso8601String(),
        'note': note,
      };

  factory SwapRequest.fromJson(Map<String, dynamic> j) => SwapRequest(
        id: j['id'] as String?,
        drawVersionId: (j['drawVersionId'] ?? '').toString(),
        fromContributorId: (j['fromContributorId'] ?? '').toString(),
        toContributorId: (j['toContributorId'] ?? '').toString(),
        fromUnitId: (j['fromUnitId'] ?? '').toString(),
        toUnitId: (j['toUnitId'] ?? '').toString(),
        shares: (j['shares'] as num? ?? 0).toInt(),
        fromValue: (j['fromValue'] as num? ?? 0).toDouble(),
        toValue: (j['toValue'] as num? ?? 0).toDouble(),
        difference: (j['difference'] as num? ?? 0).toDouble(),
        compensatedPartyId: (j['compensatedPartyId'] ?? '').toString(),
        status: (j['status'] ?? 'pending').toString(),
        fromApproved: j['fromApproved'] as bool? ?? false,
        toApproved: j['toApproved'] as bool? ?? false,
        compensationStatus: (j['compensationStatus'] ?? 'none').toString(),
        createdAt: j['createdAt'] != null
            ? DateTime.tryParse(j['createdAt'].toString()) ?? DateTime.now()
            : DateTime.now(),
        note: j['note']?.toString(),
      );
}

/// One append-only audit log entry (spec §13). Entries are never edited or
/// deleted through the UI.
class AuditEntry {
  final String id;
  final DateTime at;
  final String actor;
  final String action;
  final String details;
  final String? oldValue;
  final String? newValue;

  AuditEntry({
    String? id,
    DateTime? at,
    this.actor = 'admin',
    required this.action,
    required this.details,
    this.oldValue,
    this.newValue,
  })  : id = id ?? _uid(),
        at = at ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'at': at.toIso8601String(),
        'actor': actor,
        'action': action,
        'details': details,
        'oldValue': oldValue,
        'newValue': newValue,
      };

  factory AuditEntry.fromJson(Map<String, dynamic> j) => AuditEntry(
        id: j['id'] as String?,
        at: j['at'] != null
            ? DateTime.tryParse(j['at'].toString()) ?? DateTime.now()
            : DateTime.now(),
        actor: (j['actor'] ?? 'admin').toString(),
        action: (j['action'] ?? '').toString(),
        details: (j['details'] ?? '').toString(),
        oldValue: j['oldValue']?.toString(),
        newValue: j['newValue']?.toString(),
      );
}
