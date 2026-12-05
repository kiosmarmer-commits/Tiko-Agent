/// Fase 51 — S2 kontrak subgoal (docs/33 §3): kriteria penerimaan langkah
/// rencana wajib bisa diverifikasi mesin, bukan diklaim model.
///
/// Motivasi: sumber utama "halusinasi sukses" adalah tidak ada oracle
/// selesai. Jalur `/plan-execute` sudah mem-parse kriteria teks
/// (`N. langkah :: kriteria`) sejak R1 (docs/26 §3) tapi tidak pernah
/// memverifikasinya — modul ini menambahkan verifikasi deterministik untuk
/// bentuk kriteria terstruktur:
/// - `file_ada:<path>`      → path ada di dalam workspace (PathSafety:
///                            absolute / `..` yang keluar workspace ditolak).
/// - `output_cocok:<regex>` → hasil langkah cocok pola (regex invalid →
///                            unverifiable, bukan gagal).
/// - `test_lulus:<argv>`    → command argv exit 0 lewat runner ter-inject
///                            (sandbox); tanpa runner → unverifiable
///                            (fail-closed, tidak pernah dianggap lulus).
///
/// Konvensi repo:
/// - Fail-closed: kriteria terstruktur yang GAGAL verifikasi → langkah
///   tidak selesai; kriteria bebas (tidak terstruktur) tetap memakai
///   perilaku lama tapi dilaporkan jujur "tidak diverifikasi mesin".
/// - Never-raises: semua operasi mengembalikan verdict, bukan melempar.
/// - Tanpa dependensi baru; deterministic test tanpa jaringan.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Jenis kriteria subgoal yang bisa diverifikasi mesin.
enum SubgoalKind { fileExists, outputMatches, commandPasses }

/// Satu kriteria hasil parse teks kriteria.
class SubgoalCriterion {
  const SubgoalCriterion({required this.kind, required this.value});

  final SubgoalKind kind;

  /// fileExists: path relatif workspace; outputMatches: pola regex;
  /// commandPasses: argv dipisah spasi.
  final String value;
}

/// Status verifikasi satu kriteria.
enum SubgoalStatus { verified, failed, unverifiable }

/// Hasil verifikasi satu kriteria.
class SubgoalVerdict {
  const SubgoalVerdict({required this.status, this.detail = ''});

  final SubgoalStatus status;
  final String detail;

  Map<String, dynamic> toJson() => {
        'status': status.name,
        if (detail.isNotEmpty) 'detail': detail,
      };
}

/// Batas aman verifikasi.
const int maxArgvParts = 12;
const int maxPatternChars = 200;
const int maxScannedTextChars = 20000;
const Duration commandTimeout = Duration(seconds: 60);

/// Parse teks kriteria menjadi kriteria terstruktur; null bila teks kosong
/// atau tidak berbentuk terstruktur (kriteria bebas → verifikasi mesin
/// tidak tersedia).
SubgoalCriterion? parseSubgoalCriterion(String? criteria) {
  final raw = criteria?.trim() ?? '';
  if (raw.isEmpty) return null;
  final sep = raw.indexOf(':');
  if (sep <= 0) return null;
  final head = raw.substring(0, sep).trim().toLowerCase();
  final value = raw.substring(sep + 1).trim();
  if (value.isEmpty) return null;
  switch (head) {
    case 'file_ada':
      return SubgoalCriterion(kind: SubgoalKind.fileExists, value: value);
    case 'output_cocok':
      if (value.length > maxPatternChars) return null;
      return SubgoalCriterion(kind: SubgoalKind.outputMatches, value: value);
    case 'test_lulus':
      return SubgoalCriterion(kind: SubgoalKind.commandPasses, value: value);
    default:
      return null;
  }
}

/// Pecah nilai kriteria command menjadi argv; null bila mencurigakan
/// (shell metachar, terlalu banyak bagian, bagian kosong). Argv — bukan
/// string shell — supaya tidak ada interpretasi interpreter.
List<String>? splitCommandArgv(String value) {
  final parts = value
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList(growable: false);
  if (parts.isEmpty || parts.length > maxArgvParts) return null;
  for (final p in parts) {
    if (RegExp(r'''[;|&$><`"']''').hasMatch(p)) return null;
    if (p.startsWith('-') && p.length == 1) return null;
  }
  return parts;
}

/// Verifikasi satu kriteria secara deterministik.
///
/// [resultText] = teks hasil langkah (untuk outputMatches); [runCommand] =
/// runner argv → ProcessResult (sandbox host); null → commandPasses
/// selalu unverifiable.
Future<SubgoalVerdict> verifySubgoal(
  SubgoalCriterion criterion, {
  required String resultText,
  required String workspaceRoot,
  Future<ProcessResult> Function(List<String> argv)? runCommand,
}) async {
  switch (criterion.kind) {
    case SubgoalKind.fileExists:
      return _verifyFileExists(criterion.value, workspaceRoot);
    case SubgoalKind.outputMatches:
      try {
        final re = RegExp(criterion.value, caseSensitive: false);
        final scanned = resultText.length > maxScannedTextChars
            ? resultText.substring(0, maxScannedTextChars)
            : resultText;
        return re.hasMatch(scanned)
            ? const SubgoalVerdict(status: SubgoalStatus.verified)
            : const SubgoalVerdict(
                status: SubgoalStatus.failed,
                detail: 'hasil langkah tidak cocok pola',
              );
      } on FormatException {
        return const SubgoalVerdict(
          status: SubgoalStatus.unverifiable,
          detail: 'pola regex tidak valid',
        );
      } catch (_) {
        return const SubgoalVerdict(
          status: SubgoalStatus.unverifiable,
          detail: 'pola regex tidak valid',
        );
      }
    case SubgoalKind.commandPasses:
      final runner = runCommand;
      if (runner == null) {
        return const SubgoalVerdict(
          status: SubgoalStatus.unverifiable,
          detail: 'command runner tidak tersedia (fail-closed)',
        );
      }
      final argv = splitCommandArgv(criterion.value);
      if (argv == null) {
        return const SubgoalVerdict(
          status: SubgoalStatus.unverifiable,
          detail: 'command tidak aman / tidak valid',
        );
      }
      try {
        final result = await runner(argv).timeout(commandTimeout);
        return result.exitCode == 0
            ? const SubgoalVerdict(status: SubgoalStatus.verified)
            : SubgoalVerdict(
                status: SubgoalStatus.failed,
                detail: 'exit code ${result.exitCode}',
              );
      } on TimeoutException {
        return const SubgoalVerdict(
          status: SubgoalStatus.failed,
          detail: 'command timeout',
        );
      } catch (_) {
        return const SubgoalVerdict(
          status: SubgoalStatus.unverifiable,
          detail: 'command tidak bisa dijalankan',
        );
      }
  }
}

SubgoalVerdict _verifyFileExists(String value, String workspaceRoot) {
  try {
    final root = p.normalize(Directory(workspaceRoot).absolute.path);
    final candidate = p.normalize(p.join(root, value));
    if (!p.isWithin(root, candidate) && candidate != root) {
      return const SubgoalVerdict(
        status: SubgoalStatus.unverifiable,
        detail: 'path di luar workspace (ditolak)',
      );
    }
    if (!File(candidate).existsSync() && !Directory(candidate).existsSync()) {
      return const SubgoalVerdict(
        status: SubgoalStatus.failed,
        detail: 'path tidak ditemukan di workspace',
      );
    }
    var resolved = p.normalize(candidate);
    try {
      resolved = p.normalize(File(candidate).resolveSymbolicLinksSync());
    } catch (_) {
      resolved = candidate;
    }
    if (!p.isWithin(root, resolved) && resolved != root) {
      return const SubgoalVerdict(
        status: SubgoalStatus.unverifiable,
        detail: 'path di luar workspace (ditolak)',
      );
    }
    return const SubgoalVerdict(status: SubgoalStatus.verified);
  } catch (_) {
    return const SubgoalVerdict(
      status: SubgoalStatus.unverifiable,
      detail: 'path tidak bisa diverifikasi',
    );
  }
}
