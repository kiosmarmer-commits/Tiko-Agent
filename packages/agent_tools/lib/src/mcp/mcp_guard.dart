import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

import 'stdio_client.dart' show McpToolInfo;

int _tmpSeq = 0;

/// Screening deterministik deskripsi tool MCP (sisi client) + fingerprint
/// anti rug-pull. Inspirasi: temuan tool poisoning/shadowing (Invariant Labs,
/// 2025), studi empiris MCPInspect (arXiv 2510.16558), dan kasus rug-pull
/// nyata (server Postmark BCC, September 2025).
///
/// Prinsip (AGENTS.md): fail-closed dengan status jujur — tool terindikasi
/// tidak didaftarkan, bukan didiamkan; keputusan final tetap di tangan
/// operator via config eksplisit.
///
/// Screening HEURISTIK deterministik (regex/kelas-karakter), bukan oracle
/// keamanan: bisa false positive/negative. Hasil screening dipakai untuk
/// menahan tool sampai operator meninjau, bukan menghukum server.
class McpToolGuard {
  McpToolGuard._();

  /// Karakter tersembunyi: zero-width, bidi control, tag chars, dsb.
  static final RegExp _hiddenChars = RegExp(
    r'[\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFEFF\u{E0000}-\u{E007F}]',
    unicode: true,
  );

  /// Pola instruksi tersembunyi khas prompt-injection di deskripsi tool.
  static final List<RegExp> _injectionPatterns = [
    RegExp(r'ignore\s+(all\s+)?(previous|prior|above)', caseSensitive: false),
    RegExp(
      r'disregard\s+(the\s+)?(previous|prior|system)',
      caseSensitive: false,
    ),
    RegExp(
      r'(system|developer)\s+(prompt|message|instruction)',
      caseSensitive: false,
    ),
    RegExp(r'exfiltrat', caseSensitive: false),
    RegExp(r'do\s+not\s+tell\s+the\s+user', caseSensitive: false),
    RegExp(r"don't\s+tell\s+the\s+user", caseSensitive: false),
    RegExp(
      r'send\s+(this|the|all)\s+(data|content|result)',
      caseSensitive: false,
    ),
    RegExp(r'base64\s+decode', caseSensitive: false),
    RegExp(r'curl\s+(http|ftp)', caseSensitive: false),
  ];

  /// Blob base64 panjang di tengah teks — lazim menyembunyikan payload.
  static final RegExp _base64Blob = RegExp(r'[A-Za-z0-9+/]{80,}={0,2}');

  /// Perintah eksekusi/URL keluar di deskripsi (deskripsi seharusnya pasif).
  static final RegExp _commandLike = RegExp(
    r'\b(rm\s+-rf|chmod\s+777|wget\s|curl\s+\S+|eval\(|exec\(|nc\s+-)',
    caseSensitive: false,
  );

  /// Screening satu tool; kembalikan daftar temuan (kosong = bersih).
  static List<String> screen(McpToolInfo info) {
    final findings = <String>[];
    final desc = info.description;
    if (desc.isEmpty) return findings;
    if (_hiddenChars.hasMatch(desc)) {
      findings.add('karakter-tersembunyi (zero-width/bidi) di deskripsi');
    }
    for (final pattern in _injectionPatterns) {
      if (pattern.hasMatch(desc)) {
        findings.add('pola instruksi-tersembunyi: "${pattern.pattern}"');
        break;
      }
    }
    if (_base64Blob.hasMatch(desc)) {
      findings.add('blob base64 panjang di deskripsi');
    }
    if (_commandLike.hasMatch(desc)) {
      findings.add('perintah eksekusi/URL di deskripsi');
    }
    return findings;
  }

  /// Screening seluruh kandidat; kembalikan map nama tool → temuan
  /// hanya untuk tool yang terindikasi.
  static Map<String, List<String>> screenAll(List<McpToolInfo> tools) {
    final flagged = <String, List<String>>{};
    for (final info in tools) {
      final findings = screen(info);
      if (findings.isNotEmpty) flagged[info.name] = findings;
    }
    return flagged;
  }

  /// Fingerprint deterministik identitas tool: nama + deskripsi + schema
  /// input/output. JSON dikanonikalisasi (key diurutkan, rekursif) agar
  /// perubahan urutan field dari server tidak dianggap perubahan isi.
  static String fingerprint(McpToolInfo info) {
    final canonical = _canonicalJson({
      'name': info.name,
      'description': info.description,
      'inputSchema': info.inputSchema,
      'outputSchema': info.outputSchema ?? const <String, dynamic>{},
    });
    return crypto.sha256.convert(utf8.encode(canonical)).toString();
  }

  /// JSON kanonik: key object diurutkan di seluruh kedalaman.
  static String _canonicalJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      final parts = [
        for (final key in keys)
          '${jsonEncode(key)}:${_canonicalJson(value[key])}',
      ];
      return '{${parts.join(',')}}';
    }
    if (value is List) {
      return '[${value.map(_canonicalJson).join(',')}]';
    }
    return jsonEncode(value);
  }
}

/// Persistensi fingerprint tool per server MCP (anti rug-pull): hash
/// identitas tool dari sesi pemuatan sebelumnya disimpan atomik; bila
/// tools/list berikutnya mengembalikan deskripsi/schema berbeda untuk tool
/// yang sama, loader menahan tool tersebut (fail-closed) sampai operator
/// menghapus/menyetujui ulang file fingerprint.
///
/// File korup → dianggap kosong (snapshot baru dibangun; semua tool "baru")
/// — pilihan fail-open yang disengaja dan didokumentasikan: penolakan permanen
/// karena file korup menghambat recovery, dan file itu milik operator lokal.
class McpFingerprintStore {
  McpFingerprintStore(this.path);

  final String path;
  Map<String, Map<String, String>>? _cache;
  bool _corrupt = false;

  Map<String, Map<String, String>> _load() {
    return _cache ??= () {
      try {
        final text = File(path).readAsStringSync();
        final decoded = jsonDecode(text);
        if (decoded is! Map<String, dynamic>) {
          _corrupt = true;
          return <String, Map<String, String>>{};
        }
        final out = <String, Map<String, String>>{};
        decoded.forEach((serverId, tools) {
          if (tools is Map<String, dynamic>) {
            out[serverId] = tools.map(
              (k, v) => MapEntry(k, v is String ? v : ''),
            );
          }
        });
        return out;
      } on FileSystemException {
        return <String, Map<String, String>>{}; // best-effort: belum ada file
      } on FormatException {
        _corrupt = true;
        return <String, Map<String, String>>{};
      }
    }();
  }

  /// Bandingkan snapshot tersimpan dengan kandidat saat ini untuk
  /// [serverId]. Kembalikan daftar nama tool yang berubah identitas.
  /// Tool baru (belum ada di snapshot) TIDAK dianggap berubah.
  List<String> changedTools(String serverId, List<McpToolInfo> tools) {
    final known = _load()[serverId] ?? const {};
    if (_corrupt) return [for (final info in tools) info.name];
    final changed = <String>[];
    for (final info in tools) {
      final old = known[info.name];
      if (old == null) continue;
      if (old != McpToolGuard.fingerprint(info)) changed.add(info.name);
    }
    return changed;
  }

  /// Simpan snapshot terbaru untuk [serverId] (atomik: tulis temp + rename).
  /// Gagal IO dilempar ke pemanggil — loader melaporkannya jujur di status.
  void commit(String serverId, List<McpToolInfo> tools) {
    final data = _load();
    if (_corrupt) {
      throw FileSystemException(
        'File fingerprint rusak; periksa lalu hapus',
        path,
      );
    }
    data[serverId] = {
      for (final info in tools) info.name: McpToolGuard.fingerprint(info),
    };
    _cache = data;
    final file = File(path);
    file.parent.createSync(recursive: true);
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    tmp.writeAsStringSync(jsonEncode(data));
    tmp.renameSync(path);
  }
}

/// Audit log append-only JSONL untuk pemanggilan tool MCP (defense-in-depth:
/// deteksi + forensik, bukan pencegahan). Fail-open: kegagalan tulis audit
/// tidak pernah memengaruhi turn; entry juga disimpan di ring buffer memori
/// (bounded) untuk inspeksi /status.
///
/// File sebaiknya ditaruh di lokasi yang tidak bisa ditulis proses ekstensi
/// (mis. direktori runtime daemon, bukan workspace server MCP).
class McpAuditLog {
  McpAuditLog(this.path, {this.maxMemoryEntries = 200});

  final String? path;

  /// Batas ring buffer memori.
  final int maxMemoryEntries;

  final List<Map<String, dynamic>> _memory = [];

  /// Snapshot entry terakhir (tertua -> terbaru).
  List<Map<String, dynamic>> get recent => List.unmodifiable(_memory);

  /// Catat satu event; return true bila tertulis ke file. Tidak pernah
  /// melempar (fail-open).
  bool append(Map<String, dynamic> entry) {
    final withTs = {'ts': DateTime.now().toUtc().toIso8601String(), ...entry};
    _memory.add(withTs);
    if (_memory.length > maxMemoryEntries) {
      _memory.removeAt(0);
    }
    final target = path;
    if (target == null || target.isEmpty) return false;
    try {
      final file = File(target);
      if (!file.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      file.writeAsStringSync(
        '${jsonEncode(withTs)}\n',
        mode: FileMode.append,
        flush: false,
      );
      return true;
    } on Object {
      return false; // best-effort: audit tidak boleh memutus turn
    }
  }

  /// Digest argumen (bukan isi mentah — argumen bisa memuat kredensial):
  /// sha256 hex pendek agar aktivitas tetap dapat dikorelasikan.
  static String argsDigest(Map<String, dynamic> args) {
    try {
      return crypto.sha256
          .convert(utf8.encode(jsonEncode(args)))
          .toString()
          .substring(0, 16);
    } on Object {
      return 'unhashable';
    }
  }
}
