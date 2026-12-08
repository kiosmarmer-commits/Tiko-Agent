// F3 (docs/36) — manifest environment (paritas Codex `config.toml` env
// validation): file OPSIONAL `tiko.env.yaml` di root workspace mendeklarasi
// syarat lingkungan yang dibutuhkan workspace ini — biner, variabel env,
// dan file. `tiko doctor` memvalidasi dan melaporkan yang belum terpenuhi;
// tanpa manifest, doctor melapor ok/noop (tidak pernah gagal hanya karena
// file absen).
//
// Skema:
// ```yaml
// binaries: [git, node, python3]   # dicari di PATH
// env: [GITHUB_TOKEN, OPENAI_API_KEY]  # wajib terisi non-kosong
// files: [.env, skills/]           # relatif workspace (file atau dir)
// ```

part of 'tiko_runtime.dart';

/// Satu syarat environment dan hasil pemeriksaannya.
class EnvManifestCheck {
  const EnvManifestCheck({
    required this.kind,
    required this.name,
    required this.ok,
    this.detail,
  });

  /// `binary` | `env` | `file`.
  final String kind;
  final String name;
  final bool ok;
  final String? detail;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'name': name,
        'ok': ok,
        if (detail != null) 'detail': detail,
      };
}

/// Manifest environment opsional (`tiko.env.yaml` di root workspace).
class EnvManifest {
  const EnvManifest({
    this.binaries = const [],
    this.envVars = const [],
    this.files = const [],
  });

  final List<String> binaries;
  final List<String> envVars;
  final List<String> files;

  /// True bila manifest tidak mendeklarasi syarat apa pun.
  bool get isEmpty => binaries.isEmpty && envVars.isEmpty && files.isEmpty;

  /// Muat manifest dari `<workspace>/tiko.env.yaml`. `manifest` null =
  /// file tidak ada; `error` non-null = file ada tapi gagal diparse
  /// (doctor melapor warn, runtime tetap jalan — fail-open).
  static EnvManifestLoad load(String workspace) {
    final file = File(p.join(workspace, 'tiko.env.yaml'));
    if (!file.existsSync()) return const EnvManifestLoad();
    try {
      final doc = loadYaml(file.readAsStringSync());
      if (doc is! YamlMap) {
        return const EnvManifestLoad(
            error: 'tiko.env.yaml harus berupa mapping');
      }
      List<String> strList(Object? raw) => [
            if (raw is YamlList)
              for (final item in raw)
                if (item is String && item.trim().isNotEmpty) item.trim(),
          ];
      final manifest = EnvManifest(
        binaries: strList(doc['binaries']),
        envVars: strList(doc['env']),
        files: strList(doc['files']),
      );
      return EnvManifestLoad(manifest: manifest);
    } catch (error) {
      return EnvManifestLoad(error: 'gagal parse tiko.env.yaml: $error');
    }
  }

  /// Periksa seluruh syarat. [environment] dapat disuntik untuk test.
  Future<List<EnvManifestCheck>> verify({
    Map<String, String>? environment,
  }) async {
    final env = environment ?? Platform.environment;
    final out = <EnvManifestCheck>[];
    for (final bin in binaries) {
      final ok = _onPath(bin, env);
      out.add(EnvManifestCheck(
        kind: 'binary',
        name: bin,
        ok: ok,
        detail: ok ? null : 'tidak ditemukan di PATH',
      ));
    }
    for (final name in envVars) {
      final value = env[name];
      final ok = value != null && value.trim().isNotEmpty;
      out.add(EnvManifestCheck(
        kind: 'env',
        name: name,
        ok: ok,
        detail: ok ? null : 'variabel env tidak diset',
      ));
    }
    return out;
  }

  /// Periksa syarat file (dipisah agar [verify] tetap sinkron-ramah test;
  /// path divalidasi tetap di dalam workspace).
  Future<List<EnvManifestCheck>> verifyFiles({required String workspace}) async {
    final workspaceAbs = p.normalize(p.absolute(workspace));
    final out = <EnvManifestCheck>[];
    for (final rel in files) {
      final abs = p.normalize(p.join(workspaceAbs, rel));
      final inside =
          abs == workspaceAbs || p.isWithin(workspaceAbs, abs);
      final ok = inside &&
          (File(abs).existsSync() || Directory(abs).existsSync());
      out.add(EnvManifestCheck(
        kind: 'file',
        name: rel,
        ok: ok,
        detail: !inside
            ? 'path di luar workspace (dilewati)'
            : (ok ? null : 'file/direktori tidak ditemukan'),
      ));
    }
    return out;
  }

  /// Cari [bin] di entri PATH (portable: pemisah `:` unix, `;` Windows).
  static bool _onPath(String bin, Map<String, String> environment) {
    final separator = Platform.isWindows ? ';' : ':';
    final rawPath = environment['PATH'] ?? '';
    for (final dir in rawPath.split(separator)) {
      final trimmed = dir.trim();
      if (trimmed.isEmpty) continue;
      if (File(p.join(trimmed, bin)).existsSync()) return true;
      if (Platform.isWindows) {
        // Windows me-resolve ekstensi .exe/.bat secara implisit.
        for (final ext in const ['.exe', '.cmd', '.bat']) {
          if (File(p.join(trimmed, '$bin$ext')).existsSync()) return true;
        }
      }
    }
    return false;
  }
}

/// Hasil pemuatan manifest: `manifest` null + `error` null = file tidak ada
/// (bukan masalah); `error` non-null = ada file tapi tidak bisa diparse.
class EnvManifestLoad {
  const EnvManifestLoad({this.manifest, this.error});

  final EnvManifest? manifest;
  final String? error;
}
