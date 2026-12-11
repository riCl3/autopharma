/// Pure CSV builder (plan F4): no I/O, safe to unit-test anywhere.
class CsvBuilder {
  CsvBuilder._();

  /// Builds a CSV document from [headers] and [rows] (CRLF line endings,
  /// RFC-4180 quoting: fields containing `,`, `"`, CR or LF are quoted and
  /// embedded quotes are doubled).
  static String buildCsv({
    required List<String> headers,
    required List<List<Object?>> rows,
  }) {
    final lines = <String>[
      headers.map(_escape).join(','),
      for (final row in rows) row.map(_escape).join(','),
    ];
    return '${lines.join('\r\n')}\r\n';
  }

  static String _escape(Object? value) {
    if (value == null) return '';
    final text = value.toString();
    if (text.contains(',') ||
        text.contains('"') ||
        text.contains('\n') ||
        text.contains('\r')) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }
}
