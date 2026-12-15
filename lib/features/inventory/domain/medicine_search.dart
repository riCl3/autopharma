import 'package:fuzzywuzzy/fuzzywuzzy.dart' as fw;

import 'package:autopharma/core/database/app_database.dart';

/// Fuzzy ("elastic") medicine search (used by POS, purchase entry and the
/// master list): tokenised scoring over name / brand / generic / strength /
/// SKU / barcode / category, with typo tolerance from the `fuzzywuzzy`
/// library (weighted Levenshtein ratios), so misspellings like
/// "paracetmol" or "amoxycilin" still find the medicine. Exact and prefix
/// hits rank highest, then substring matches, then fuzzy token matches.
class MedicineSearch {
  MedicineSearch._();

  /// Minimum fuzzywuzzy weighted ratio (0–100) for a token to count as a
  /// fuzzy match against a field token.
  static const int fuzzyThreshold = 80;

  /// Returns medicines matching [query], best matches first.
  /// Empty query returns [medicines] unchanged (active-filtered by caller).
  static List<Medicine> search(String query, List<Medicine> medicines) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return medicines;
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

    final scored = <(Medicine, int)>[];
    for (final medicine in medicines) {
      final score = scoreMedicine(medicine, tokens, q);
      if (score > 0) scored.add((medicine, score));
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : a.$1.name.compareTo(b.$1.name);
    });
    return [for (final (medicine, _) in scored) medicine];
  }

  /// Score for one medicine (0 = no match). Exposed for tests.
  static int scoreMedicine(
    Medicine medicine,
    List<String> tokens,
    String rawQuery,
  ) {
    final fields = _fields(medicine);
    final name = medicine.name.toLowerCase();
    final barcode = (medicine.barcode ?? '').toLowerCase();
    final sku = (medicine.sku ?? '').toLowerCase();

    var score = 0;
    // Whole-query bonuses.
    if (rawQuery == barcode && barcode.isNotEmpty) score += 1000;
    if (rawQuery == sku && sku.isNotEmpty) score += 900;
    if (name == rawQuery) score += 800;
    if (name.startsWith(rawQuery)) score += 300;
    if (name.contains(rawQuery)) score += 200;

    // Whole-query fuzzy match against the medicine name (typo tolerance
    // for single-name searches, e.g. "paracetmol").
    if (tokens.length == 1) {
      final nameRatio = fw.weightedRatio(rawQuery, name);
      if (nameRatio >= fuzzyThreshold) score += nameRatio;
      final brandRatio = (medicine.brandName ?? '').isEmpty
          ? 0
          : fw.weightedRatio(rawQuery, medicine.brandName!.toLowerCase());
      if (brandRatio >= fuzzyThreshold) score += brandRatio;
    }

    for (final token in tokens) {
      var best = 0;
      for (final field in fields) {
        if (field == token) {
          best = best < 100 ? 100 : best;
        } else if (field.startsWith(token)) {
          best = best < 60 ? 60 : best;
        } else if (field.contains(token)) {
          best = best < 40 ? 40 : best;
        } else if (token.length >= 3) {
          // Library fuzzy match: tolerates misspellings.
          final ratio = fw.weightedRatio(token, field);
          if (ratio >= fuzzyThreshold && ratio > best) best = ratio;
        }
      }
      if (best == 0) return 0; // every token must match somewhere
      score += best;
    }
    return score;
  }

  static List<String> _fields(Medicine medicine) {
    final raw = [
      medicine.name,
      medicine.brandName ?? '',
      medicine.genericName ?? '',
      medicine.strength ?? '',
      medicine.sku ?? '',
      medicine.barcode ?? '',
      medicine.category ?? '',
      '${medicine.brandName ?? ''} ${medicine.name}',
    ];
    final tokens = <String>[];
    for (final value in raw) {
      for (final part in value.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
        if (part.isNotEmpty) tokens.add(part);
      }
    }
    return tokens;
  }
}
