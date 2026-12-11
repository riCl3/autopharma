/// GST money utilities (plan A1/A8, step F2).
///
/// Selling prices/MRP are GST-inclusive; purchase rates are GST-exclusive.
/// All amounts are integer minor units (paise). Splits use integer
/// round-half-up per line so line splits always sum exactly to the totals.
class GstUtils {
  GstUtils._();

  /// GST rates allowed for medicines/documents in this app.
  static const List<int> allowedRates = [0, 5, 12, 18];

  static bool isAllowedRate(int rate) => allowedRates.contains(rate);

  static void assertAllowedRate(int rate) {
    if (!isAllowedRate(rate)) {
      throw ArgumentError.value(
        rate,
        'gstRate',
        'GST rate must be one of $allowedRates',
      );
    }
  }

  /// Round-half-up integer division for non-negative [numerator].
  static int _divRoundHalfUp(int numerator, int denominator) {
    if (numerator < 0 || denominator <= 0) {
      throw ArgumentError('numerator must be >= 0 and denominator > 0');
    }
    return (2 * numerator + denominator) ~/ (2 * denominator);
  }

  /// Split a GST-inclusive gross amount into taxable value + tax.
  ///
  /// taxable = roundHalfUp(gross * 100 / (100 + rate)); tax = gross − taxable,
  /// so taxable + tax always equals [grossCents] exactly.
  static GstSplit splitInclusive(int grossCents, int gstRate) {
    assertAllowedRate(gstRate);
    if (grossCents < 0) {
      throw ArgumentError.value(grossCents, 'grossCents', 'must be >= 0');
    }
    final taxable = _divRoundHalfUp(grossCents * 100, 100 + gstRate);
    return GstSplit(
      taxableCents: taxable,
      taxCents: grossCents - taxable,
      grossCents: grossCents,
    );
  }

  /// Split a GST-exclusive net amount into taxable value + tax + gross.
  ///
  /// tax = roundHalfUp(net * rate / 100); gross = net + tax.
  static GstSplit splitExclusive(int netCents, int gstRate) {
    assertAllowedRate(gstRate);
    if (netCents < 0) {
      throw ArgumentError.value(netCents, 'netCents', 'must be >= 0');
    }
    final tax = _divRoundHalfUp(netCents * gstRate, 100);
    return GstSplit(
      taxableCents: netCents,
      taxCents: tax,
      grossCents: netCents + tax,
    );
  }

  /// Per-line computation.
  ///
  /// [amountCents] is the line total (qty × unit price) *before* discount.
  /// [discountCents] is subtracted first; the remainder is split by GST.
  /// When [inclusive] is true (sales) [amountCents] is GST-inclusive,
  /// otherwise (purchases) it is GST-exclusive.
  static GstLineResult computeLine(GstLineInput line) {
    assertAllowedRate(line.gstRate);
    if (line.amountCents < 0 || line.discountCents < 0) {
      throw ArgumentError('amount and discount must be >= 0');
    }
    if (line.discountCents > line.amountCents) {
      throw ArgumentError('discount cannot exceed line amount');
    }
    final afterDiscount = line.amountCents - line.discountCents;
    final split = line.inclusive
        ? splitInclusive(afterDiscount, line.gstRate)
        : splitExclusive(afterDiscount, line.gstRate);
    return GstLineResult(line: line, split: split);
  }

  /// Build document totals from [lines]. Line splits are summed exactly;
  /// [GstTotals.grossCents] is the payable amount before round-off.
  static GstTotals buildTotals(Iterable<GstLineInput> lines) {
    var taxable = 0;
    var tax = 0;
    var gross = 0;
    var discount = 0;
    final rateWise = <int, GstSplit>{};
    for (final line in lines) {
      final result = computeLine(line);
      final s = result.split;
      taxable += s.taxableCents;
      tax += s.taxCents;
      gross += s.grossCents;
      discount += line.discountCents;
      final prev = rateWise[line.gstRate];
      rateWise[line.gstRate] = prev == null
          ? s
          : GstSplit(
              taxableCents: prev.taxableCents + s.taxableCents,
              taxCents: prev.taxCents + s.taxCents,
              grossCents: prev.grossCents + s.grossCents,
            );
    }
    return GstTotals(
      taxableCents: taxable,
      taxCents: tax,
      grossCents: gross,
      discountCents: discount,
      rateWise: rateWise,
    );
  }
}

/// Input for one bill/purchase line (amounts in paise).
class GstLineInput {
  /// Line total before discount: qty × unit price.
  final int amountCents;
  final int gstRate;
  final int discountCents;

  /// True when [amountCents] already includes GST (sales/MRP),
  /// false when GST must be added on top (purchases).
  final bool inclusive;

  const GstLineInput({
    required this.amountCents,
    required this.gstRate,
    this.discountCents = 0,
    this.inclusive = true,
  });
}

/// Taxable/tax/gross split of one amount, in paise.
class GstSplit {
  final int taxableCents;
  final int taxCents;
  final int grossCents;

  const GstSplit({
    required this.taxableCents,
    required this.taxCents,
    required this.grossCents,
  });

  @override
  bool operator ==(Object other) =>
      other is GstSplit &&
      other.taxableCents == taxableCents &&
      other.taxCents == taxCents &&
      other.grossCents == grossCents;

  @override
  int get hashCode => Object.hash(taxableCents, taxCents, grossCents);

  @override
  String toString() =>
      'GstSplit(taxable: $taxableCents, tax: $taxCents, gross: $grossCents)';
}

/// Result of computing one line.
class GstLineResult {
  final GstLineInput line;
  final GstSplit split;

  const GstLineResult({required this.line, required this.split});

  int get discountCents => line.discountCents;
}

/// Document-level GST totals.
class GstTotals {
  final int taxableCents;
  final int taxCents;

  /// Payable amount (taxable + tax) before document round-off.
  final int grossCents;
  final int discountCents;

  /// Rate-wise breakup keyed by GST rate percent.
  final Map<int, GstSplit> rateWise;

  const GstTotals({
    required this.taxableCents,
    required this.taxCents,
    required this.grossCents,
    required this.discountCents,
    required this.rateWise,
  });
}
