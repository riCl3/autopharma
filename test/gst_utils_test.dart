import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:autopharma/core/utils/gst_utils.dart';

void main() {
  group('GstUtils.splitInclusive', () {
    test('reproduces gross exactly for allowed rates', () {
      for (final rate in GstUtils.allowedRates) {
        for (final gross in [0, 1, 99, 100, 101, 12345, 999999]) {
          final split = GstUtils.splitInclusive(gross, rate);
          expect(split.taxableCents + split.taxCents, gross);
          expect(split.grossCents, gross);
        }
      }
    });

    test('known values: 112 incl 12% -> 100 + 12', () {
      final split = GstUtils.splitInclusive(112, 12);
      expect(split.taxableCents, 100);
      expect(split.taxCents, 12);
    });

    test('rejects disallowed rates and negatives', () {
      expect(() => GstUtils.splitInclusive(100, 7), throwsArgumentError);
      expect(() => GstUtils.splitInclusive(-1, 12), throwsArgumentError);
    });
  });

  group('GstUtils.splitExclusive', () {
    test('100 excl 12% -> tax 12, gross 112', () {
      final split = GstUtils.splitExclusive(100, 12);
      expect(split.taxableCents, 100);
      expect(split.taxCents, 12);
      expect(split.grossCents, 112);
    });

    test('round-half-up: 50 excl 5% -> tax 3 (2.5 rounds up)', () {
      expect(GstUtils.splitExclusive(50, 5).taxCents, 3);
    });
  });

  group('GstUtils.buildTotals', () {
    test('randomized lines sum exactly and rate-wise reconciles', () {
      final rng = Random(7);
      final lines = [
        for (var i = 0; i < 100; i++)
          GstLineInput(
            amountCents: rng.nextInt(100000),
            gstRate: GstUtils.allowedRates[rng.nextInt(4)],
            discountCents: 0,
            inclusive: rng.nextBool(),
          ),
      ];
      final totals = GstUtils.buildTotals(lines);

      var expectedTaxable = 0;
      var expectedTax = 0;
      var expectedGross = 0;
      for (final line in lines) {
        final s = GstUtils.computeLine(line).split;
        expectedTaxable += s.taxableCents;
        expectedTax += s.taxCents;
        expectedGross += s.grossCents;
      }
      expect(totals.taxableCents, expectedTaxable);
      expect(totals.taxCents, expectedTax);
      expect(totals.grossCents, expectedGross);
      expect(totals.taxableCents + totals.taxCents, totals.grossCents);

      final rateWiseTaxable = totals.rateWise.values.fold<int>(
        0,
        (sum, s) => sum + s.taxableCents,
      );
      final rateWiseTax = totals.rateWise.values.fold<int>(
        0,
        (sum, s) => sum + s.taxCents,
      );
      expect(rateWiseTaxable, totals.taxableCents);
      expect(rateWiseTax, totals.taxCents);
    });

    test('discount is removed before the GST split', () {
      final totals = GstUtils.buildTotals(const [
        GstLineInput(amountCents: 11200, gstRate: 12, discountCents: 1200),
      ]);
      // 10000 inclusive at 12% -> taxable 8929 (rounded), tax 1071.
      expect(totals.grossCents, 10000);
      expect(totals.discountCents, 1200);
      expect(totals.taxableCents + totals.taxCents, 10000);
    });

    test('discount larger than amount is rejected', () {
      expect(
        () => GstUtils.buildTotals(const [
          GstLineInput(amountCents: 100, gstRate: 12, discountCents: 101),
        ]),
        throwsArgumentError,
      );
    });
  });
}
