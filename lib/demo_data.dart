// Sample tower demo data — a small, solvable exact allocation.
// Totals: units 450 shares = contributors 450 shares.
// A whole-share solution exists (no splitting needed) AND a split solution:
//   U1(100) = أحمد 60 + محمد 40 · U2(60) = سلمى 60 · U3(80) = علي 80
//   U4(50) = فاطمة 50 · U5(40) = خالد 40 · U6(30) = منى 30
//   U7(70) = حسن 70 · U8(20) = ليلى 20
// (9 contributors are needed: with splitting off, every unit needs at least
// one whole contributor, so contributors must be >= units.)
import 'models.dart';

List<RealEstateUnit> demoUnits() => [
      RealEstateUnit(
          number: 'M-01', type: 'shop', floor: 0, area: 120, facade: 'واجهة رئيسية',
          location: 'الدور الأرضي — مدخل البرج', value: 2400000, pricePerM2: 20000,
          shares: scaleShares(100), factors: 'واجهة رئيسية + مدخل مباشر'),
      RealEstateUnit(
          number: 'M-02', type: 'shop', floor: 0, area: 75, facade: 'واجهة جانبية',
          location: 'الدور الأرضي', value: 1440000, pricePerM2: 19200,
          shares: scaleShares(60), factors: 'واجهة جانبية'),
      RealEstateUnit(
          number: 'A-101', type: 'apartment', floor: 1, area: 110,
          facade: 'شرقية', location: 'الدور الأول', value: 1920000,
          pricePerM2: 17454, shares: scaleShares(80), factors: 'تشطيب كامل'),
      RealEstateUnit(
          number: 'A-102', type: 'apartment', floor: 1, area: 70,
          facade: 'غربية', location: 'الدور الأول', value: 1200000,
          pricePerM2: 17142, shares: scaleShares(50), factors: ''),
      RealEstateUnit(
          number: 'A-201', type: 'apartment', floor: 2, area: 55,
          facade: 'شرقية', location: 'الدور الثاني', value: 960000,
          pricePerM2: 17454, shares: scaleShares(40), factors: ''),
      RealEstateUnit(
          number: 'M-03', type: 'shop', floor: 0, area: 38, facade: 'داخلية',
          location: 'الدور الأرضي — ممر داخلي', value: 720000,
          pricePerM2: 18947, shares: scaleShares(30), factors: 'موقع داخلي'),
      RealEstateUnit(
          number: 'A-202', type: 'apartment', floor: 2, area: 95,
          facade: 'بحرية', location: 'الدور الثاني', value: 1680000,
          pricePerM2: 17684, shares: scaleShares(70), factors: 'إطلالة مميزة'),
      RealEstateUnit(
          number: 'A-301', type: 'apartment', floor: 3, area: 32,
          facade: 'شرقية', location: 'الدور الثالث', value: 480000,
          pricePerM2: 15000, shares: scaleShares(20), factors: 'استوديو'),
    ];

List<Contributor> demoContributors() => [
      Contributor(name: 'أحمد محمود', phone: '01000000001', shares: scaleShares(60)),
      Contributor(name: 'محمد علي', phone: '01000000002', shares: scaleShares(40)),
      Contributor(name: 'سلمى طه', phone: '01000000003', shares: scaleShares(60)),
      Contributor(name: 'علي حسن', phone: '01000000004', shares: scaleShares(80)),
      Contributor(name: 'فاطمة أحمد', phone: '01000000005', shares: scaleShares(50)),
      Contributor(name: 'خالد إبراهيم', phone: '01000000006', shares: scaleShares(40)),
      Contributor(name: 'منى سعيد', phone: '01000000007', shares: scaleShares(30)),
      Contributor(name: 'حسن عبد الله', phone: '01000000008', shares: scaleShares(70)),
      Contributor(name: 'ليلى عمر', phone: '01000000009', shares: scaleShares(20)),
    ];
