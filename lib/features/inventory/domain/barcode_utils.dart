/// Barcode helpers shared by the medicine master and (later) POS scanning.
class BarcodeUtils {
  BarcodeUtils._();

  /// Accepted once trimmed: 4–32 characters, letters/digits with optional
  /// `-`, `_` or `.` separators. Covers EAN, UPC, Code128 and internal codes.
  static final RegExp _allowed = RegExp(r'^[A-Za-z0-9._-]{4,32}$');

  /// Trims the input and returns `null` when nothing is left.
  static String? normalize(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  static bool isValidFormat(String barcode) => _allowed.hasMatch(barcode);
}
