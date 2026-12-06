import 'package:flutter_test/flutter_test.dart';
import 'package:quraa_adila/demo_data.dart';
import 'package:quraa_adila/models.dart';
import 'package:quraa_adila/solver.dart';

RealEstateUnit unit(String number, int shares) =>
    RealEstateUnit(number: number, type: 'apartment', shares: shares);
Contributor contributor(String name, int shares) =>
    Contributor(name: name, shares: shares);

void main() {
  group('SHA-256 (self-contained, no external package)', () {
    test('empty string vector', () {
      expect(sha256Hex(''),
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
    });
    test('abc vector', () {
      expect(sha256Hex('abc'),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    });
    test('long sentence vector', () {
      expect(sha256Hex('The quick brown fox jumps over the lazy dog'),
          'd7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592');
    });
  });

  group('LotterySolver — demo tower', () {
    // One shared instance per test: unit/contributor ids are generated per
    // construction, so solve + verify must use the SAME lists.
    late List<RealEstateUnit> units;
    late List<Contributor> contributors;
    setUp(() {
      units = demoUnits();
      contributors = demoContributors();
    });

    test('solves the demo tower completely', () {
      final r = LotterySolver.solve(
          units: units, contributors: contributors, settings: DrawSettings(), seed: 42);
      expect(r.status, DrawStatus.complete);
      expect(r.fingerprint.length, 64);
      expect(
          LotterySolver.verifyAllocation(
              units: units,
              contributors: contributors,
              allocations: r.allocations,
              settings: DrawSettings()),
          isEmpty);
      for (final u in units) {
        final a = r.allocations.firstWhere((x) => x.unitId == u.id);
        expect(a.totalShares, u.shares);
      }
      for (final c in contributors) {
        var used = 0;
        for (final a in r.allocations) {
          for (final i in a.items) {
            if (i.contributorId == c.id) used += i.shares;
          }
        }
        expect(used, c.shares);
      }
    });

    test('same seed reproduces the same fingerprint', () {
      final a = LotterySolver.solve(
          units: units, contributors: contributors, settings: DrawSettings(), seed: 7);
      final b = LotterySolver.solve(
          units: units, contributors: contributors, settings: DrawSettings(), seed: 7);
      expect(a.fingerprint, b.fingerprint);
    });

    test('different seeds give different fingerprints', () {
      final a = LotterySolver.solve(
          units: units, contributors: contributors, settings: DrawSettings(), seed: 1);
      final b = LotterySolver.solve(
          units: units, contributors: contributors, settings: DrawSettings(), seed: 2);
      expect(a.fingerprint, isNot(b.fingerprint));
    });

    test('demo also solves without splitting', () {
      final r = LotterySolver.solve(
          units: units,
          contributors: contributors,
          settings: DrawSettings(splitAllowed: false),
          seed: 3);
      expect(r.status, DrawStatus.complete);
      expect(
          LotterySolver.verifyAllocation(
              units: units,
              contributors: contributors,
              allocations: r.allocations,
              settings: DrawSettings(splitAllowed: false)),
          isEmpty);
    });

    test('multiple versions are distinct and complete', () {
      final versions = LotterySolver.solveVersions(
          units: units,
          contributors: contributors,
          settings: DrawSettings(versionsRequested: 3),
          seed: 100,
          count: 3);
      expect(versions.length, 3);
      expect(versions.map((r) => r.fingerprint).toSet().length, 3);
      expect(versions.every((r) => r.status == DrawStatus.complete), isTrue);
    });

    test('tampered allocation is detected by verifyAllocation', () {
      final r = LotterySolver.solve(
          units: units, contributors: contributors, settings: DrawSettings(), seed: 5);
      final tampered = r.allocations.map((x) => x).toList();
      final first = tampered.first;
      final items = [...first.items];
      items[0] = AllocationItem(
          contributorId: items[0].contributorId, shares: items[0].shares - 1);
      tampered[0] = DrawAllocation(unitId: first.unitId, items: items);
      expect(
          LotterySolver.verifyAllocation(
              units: units,
              contributors: contributors,
              allocations: tampered,
              settings: DrawSettings()),
          isNotEmpty);
    });
  });

  group('LotterySolver — edge cases', () {
    test('totals mismatch is a data error, never a partial result', () {
      final r = LotterySolver.solve(
          units: [unit('U1', 100)],
          contributors: [contributor('A', 90)],
          settings: DrawSettings(),
          seed: 1);
      expect(r.status, DrawStatus.dataError);
      expect(r.allocations, isEmpty);
    });

    test('equal totals but no valid distribution is proven noSolution', () {
      // No subset of {5,5,2} sums to 6 (5+2=7, 5+5=10, 2 alone).
      final r = LotterySolver.solve(
          units: [unit('U1', 6), unit('U2', 6)],
          contributors: [
            contributor('A', 5),
            contributor('B', 5),
            contributor('C', 2)
          ],
          settings: DrawSettings(splitAllowed: false),
          seed: 1);
      expect(r.status, DrawStatus.noSolution);
      expect(r.allocations, isEmpty);
    });

    test('exact one-to-one match solves; mismatch does not', () {
      final s = DrawSettings(splitAllowed: false, coOwnershipAllowed: false);
      final ok = LotterySolver.solve(
          units: [unit('U1', 50), unit('U2', 50)],
          contributors: [contributor('A', 50), contributor('B', 50)],
          settings: s,
          seed: 1);
      expect(ok.status, DrawStatus.complete);
      final no = LotterySolver.solve(
          units: [unit('U1', 50), unit('U2', 50)],
          contributors: [contributor('A', 30), contributor('B', 70)],
          settings: s,
          seed: 1);
      expect(no.status, DrawStatus.noSolution);
    });

    test('deadline aborts as timeout (undecided), not as a fake result', () {
      final hardUnits = List.generate(10, (i) => unit('U$i', 100));
      final hardContribs = [
        ...List.generate(30, (i) => contributor('C$i', 33)),
        contributor('C30', 10),
      ];
      final r = LotterySolver.solve(
          units: hardUnits,
          contributors: hardContribs,
          settings: DrawSettings(splitAllowed: false),
          seed: 1,
          timeLimitMs: 0);
      expect(r.status, DrawStatus.timeout);
      expect(r.allocations, isEmpty);
    });

    test('split allowed, one owner per unit solves on fitting data', () {
      // Every unit fits one contributor: U1=60 <- A(100, leaves 40),
      // U2=50 <- B(50), U3=40 <- A remaining 40.
      final u = [unit('U1', 60), unit('U2', 50), unit('U3', 40)];
      final c = [contributor('A', 100), contributor('B', 50)];
      final r = LotterySolver.solve(
          units: u,
          contributors: c,
          settings: DrawSettings(coOwnershipAllowed: false),
          seed: 9);
      expect(r.status, DrawStatus.complete);
      expect(
          LotterySolver.verifyAllocation(
              units: u,
              contributors: c,
              allocations: r.allocations,
              settings: DrawSettings(coOwnershipAllowed: false)),
          isEmpty);
    });
  });
}
