import 'dart:convert';

/// Konvensi propagasi konteks trace OpenTelemetry di `_meta` (MCP SEP-414,
/// revisi 2026-07-28): klien dapat membawa W3C Trace Context via kunci
/// `traceparent` (W3C Trace Context) dan `tracestate`/`baggage`
/// (W3C Baggage) di `params._meta`; server yang mendukung propagasi
/// meneruskan konteks tersebut ke metrik/log downstream dan meng-echo
/// `traceparent` pada `_meta` hasil.
///
/// Semua fungsi di sini **permissive-fail-soft**: nilai yang tidak valid
/// diabaikan (tidak pernah error) — konteks trace tidak boleh memengaruhi
/// keberhasilan request.

const String traceparentMetaKey = 'traceparent';
const String tracestateMetaKey = 'tracestate';
const String baggageMetaKey = 'baggage';

final RegExp _traceparentPattern =
    RegExp(r'^([0-9a-fA-F]{2})-([0-9a-fA-F]{32})-([0-9a-fA-F]{16})-([0-9a-fA-F]{2})$');

/// Validasi format W3C Trace Context `traceparent`:
/// `VERSION-TRACEID-SPANID-FLAGS` (hex, dipisah `-`).
/// - versi `ff` tidak valid per spec;
/// - trace-id all-zero tidak valid;
/// - span-id all-zero tidak valid.
bool isValidW3CTraceparent(String value) {
  final match = _traceparentPattern.firstMatch(value.trim());
  if (match == null) return false;
  if (match.group(1)!.toLowerCase() == 'ff') return false;
  final traceId = match.group(2)!.toLowerCase();
  if (traceId == '0' * 32) return false;
  final spanId = match.group(3)!.toLowerCase();
  if (spanId == '0' * 16) return false;
  return true;
}

/// Ekstrak konteks trace dari `params._meta` (SEP-414). Hanya kunci yang
/// valid yang diambil: `traceparent` wajib lolos [isValidW3CTraceparent];
/// `tracestate`/`baggage` hanya diambil bila berupa string non-kosong dan
/// `traceparent` valid (tanpa parent, state/baggage tidak punya konteks).
Map<String, String> mcpExtractTraceContext(Map<dynamic, dynamic>? meta) {
  if (meta == null) return const {};
  final parent = meta[traceparentMetaKey];
  if (parent is! String || !isValidW3CTraceparent(parent)) return const {};
  final ctx = <String, String>{
    traceparentMetaKey: parent.trim(),
  };
  final state = meta[tracestateMetaKey];
  if (state is String && state.trim().isNotEmpty) {
    ctx[tracestateMetaKey] = state.trim();
  }
  final baggage = meta[baggageMetaKey];
  if (baggage is String && baggage.trim().isNotEmpty) {
    ctx[baggageMetaKey] = baggage.trim();
  }
  return ctx;
}

/// Tempel konteks trace ke `_meta` pada `result` (tanpa menimpa kunci
/// `_meta` yang sudah ada). Aman dipanggil untuk result apa pun.
void attachTraceContext(Map<String, dynamic> result, Map<String, String> trace) {
  if (trace.isEmpty) return;
  final existing = result['_meta'];
  final meta = existing is Map
      ? Map<String, dynamic>.from(existing)
      : <String, dynamic>{};
  trace.forEach((key, value) {
    meta.putIfAbsent(key, () => value);
  });
  result['_meta'] = meta;
}

/// JSON kanonik deterministik (kunci map disort rekursif) — dipakai untuk
/// digest parameter requestState MRTR sehingga urutan kunci dari klien
/// tidak mengubah digest.
String canonicalJsonForDigest(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return '{'
        '${keys.map((k) => '${jsonEncode(k)}:${canonicalJsonForDigest(value[k])}').join(',')}'
        '}';
  }
  if (value is List) {
    return '[${value.map(canonicalJsonForDigest).join(',')}]';
  }
  return jsonEncode(value);
}
