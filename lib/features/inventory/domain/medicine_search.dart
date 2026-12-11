import 'package:autopharma/core/database/app_database.dart';

/// Fuzzy ("elastic") medicine search (used by POS, purchase entry and the
/// master list): tokenised scoring over name / brand / generic / strength /
/// SKU / barcode / category. Exact and prefix hits rank highest, then
/// substring and per-token prefix matches, then edit-distance-1 token
/// matches so small typos still find the medicine.
class MedicineSearch {
  MedicineSearch._();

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

    for (final token in tokens) {
      var best = 0;
      for (final field in fields) {
        if (field == token) {
          best = best < 100 ? 100 : best;
        } else if (field.startsWith(token)) {
          best = best < 60 ? 60 : best;
        } else if (field.contains(token)) {
          best = best < 40 ? 40 : best;
        } else if (_tokenFuzzy(token, field)) {
          best = best < 15 ? 15 : best;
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

  /// True when [token] fuzzily matches a field token: edit distance ≤ 1
  /// for tokens of length ≥ 4 (one typo), or token is a subsequence.
  static bool _tokenFuzzy(String token, String fieldToken) {
    if (token.length < 3) return false;
    if (fieldToken.length >= 4 && _editDistance(token, fieldToken) <= 1) {
      return true;
    }
    // Subsequence: letters of token appear in order inside the field token.
    var i = 0;
    for (var j = 0; j < fieldToken.length && i < token.length; j++) {
      if (fieldToken[j] == token[i]) i++;
    }
    return i == token.length && token.length >= 4;
  }

  static int _editDistance(String a, String b) {
    if (a == b) return 0;
    final m = a.length, n = b.length;
    if ((m - n).abs() > 1) return 2;
    var prev = List<int>.generate(n + 1, (i) => i);
    for (var i = 1; i <= m; i++) {
      final cur = List<int>.filled(n + 1, 0)..[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var v = prev[j] + 1;
        if (cur[j - 1] + 1 < v) v = cur[j - 1] + 1;
        if (prev[j - 1] + cost < v) v = prev[j - 1] + cost;
        cur[j] = v;
      }
      prev = cur;
    }
    return prev[n];
  }
}
