/// C1 (docs/40) — validator JSON Schema lite (subset) ala
/// `codex exec --output-schema`: kontrak output terstruktur untuk
/// `tiko run --output-schema <file>` tanpa dependensi eksternal.
///
/// Kata kunci yang didukung: `type` (string|number|integer|boolean|object|
/// array|null), `required`, `properties`, `items`, `enum`, `minItems`,
/// `maxItems`, `minLength`, `maxLength`. Kata kunci lain diabaikan
/// (fail-open per kunci) — dicatat di docs/40.
library;

/// Validasi [value] terhadap [schema] (map JSON Schema). Mengembalikan null
/// bila valid, atau pesan error (path + alasan) bila tidak.
String? validateAgainstSchema(Object? value, Object? schema, {String path = r'$'}) {
  if (schema is! Map) return null; // schema bukan object → diabaikan
  final type = schema['type'];
  if (type != null && !_checkType(value, type)) {
    return '$path: tipe harus $type (dapat ${_typeName(value)})';
  }
  final enumValues = schema['enum'];
  if (enumValues is List && !enumValues.any((e) => _jsonEquals(e, value))) {
    return '$path: nilai harus salah satu dari ${enumValues.toList()}';
  }
  if (value is String) {
    final min = schema['minLength'];
    if (min is int && value.length < min) {
      return '$path: panjang minimal $min karakter';
    }
    final max = schema['maxLength'];
    if (max is int && value.length > max) {
      return '$path: panjang maksimal $max karakter';
    }
  }
  if (value is List) {
    final min = schema['minItems'];
    if (min is int && value.length < min) {
      return '$path: minimal $min item';
    }
    final max = schema['maxItems'];
    if (max is int && value.length > max) {
      return '$path: maksimal $max item';
    }
    final items = schema['items'];
    if (items is Map) {
      for (var i = 0; i < value.length; i++) {
        final error = validateAgainstSchema(value[i], items, path: '$path[$i]');
        if (error != null) return error;
      }
    }
  }
  if (value is Map) {
    final required = schema['required'];
    if (required is List) {
      for (final key in required) {
        if (!value.containsKey('$key')) {
          return "$path: properti wajib '$key' tidak ada";
        }
      }
    }
    final properties = schema['properties'];
    if (properties is Map) {
      for (final entry in properties.entries) {
        final key = '${entry.key}';
        if (!value.containsKey(key)) continue;
        final error =
            validateAgainstSchema(value[key], entry.value, path: '$path.$key');
        if (error != null) return error;
      }
    }
  }
  return null;
}

bool _checkType(Object? value, Object? type) {
  switch ('$type') {
    case 'string':
      return value is String;
    case 'number':
      return value is num;
    case 'integer':
      return value is int;
    case 'boolean':
      return value is bool;
    case 'object':
      return value is Map;
    case 'array':
      return value is List;
    case 'null':
      return value == null;
    default:
      // Tipe tak dikenal — fail-open per kunci (didokumentasikan).
      return true;
  }
}

String _typeName(Object? value) {
  if (value == null) return 'null';
  if (value is String) return 'string';
  if (value is int) return 'integer';
  if (value is num) return 'number';
  if (value is bool) return 'boolean';
  if (value is Map) return 'object';
  if (value is List) return 'array';
  return value.runtimeType.toString();
}

bool _jsonEquals(Object? a, Object? b) => '$a' == '$b';
