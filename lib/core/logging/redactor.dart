/// Removes personal data from diagnostics payloads before they are queued.
///
/// This is a pharmacy app, so customer and supplier details must never leave
/// the machine. Keys that look like names, phone numbers, addresses, e-mails,
/// notes, payment references or secrets are replaced with `'***'`.
library;

const String redactedValue = '***';

const List<String> _sensitiveKeyParts = <String>[
  'password',
  'passwd',
  'secret',
  'token',
  'authorization',
  'cookie',
  'apikey',
  'api_key',
  'mongo',
  'uri',
  'email',
  'phone',
  'mobile',
  'address',
  'notes',
  'reference',
];

const List<String> _sensitiveKeySuffixes = <String>['name', 'names'];

/// Keys that are safe even though they contain a sensitive-looking part.
const Set<String> _allowedKeys = <String>{
  'hostname',
  'event',
  'screen',
  'category',
  'route',
  'os_version',
  'platform',
};

bool _isSensitiveKey(String key) {
  final k = key.toLowerCase();
  if (_allowedKeys.contains(k)) return false;
  for (final part in _sensitiveKeyParts) {
    if (k.contains(part)) return true;
  }
  for (final suffix in _sensitiveKeySuffixes) {
    if (k.endsWith(suffix)) return true;
  }
  return false;
}

/// Truncates [value] to [maxLength] characters.
String truncate(String value, [int maxLength = 4000]) {
  if (value.length <= maxLength) return value;
  return '${value.substring(0, maxLength)}…[truncated ${value.length - maxLength} chars]';
}

/// Returns a copy of [input] with sensitive values removed.
Map<String, Object?> redactMap(Map<String, Object?> input) {
  final out = <String, Object?>{};
  for (final entry in input.entries) {
    if (_isSensitiveKey(entry.key)) {
      out[entry.key] = redactedValue;
    } else {
      out[entry.key] = _redactValue(entry.value, 0);
    }
  }
  return out;
}

Object? _redactValue(Object? value, int depth) {
  if (value == null || value is num || value is bool) return value;
  if (depth > 5) return '…';
  if (value is String) return truncate(value);
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is Map) {
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key.toString();
      out[key] = _isSensitiveKey(key)
          ? redactedValue
          : _redactValue(entry.value, depth + 1);
    }
    return out;
  }
  if (value is Iterable) {
    return value.take(100).map((e) => _redactValue(e, depth + 1)).toList();
  }
  return truncate(value.toString(), 1000);
}
