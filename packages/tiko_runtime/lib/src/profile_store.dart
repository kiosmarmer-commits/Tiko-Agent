import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

int _tmpSeq = 0;

class ProfileStoreException implements Exception {
  ProfileStoreException(this.message);

  final String message;

  @override
  String toString() => 'ProfileStoreException: $message';
}

/// Nama profil valid: `[a-z0-9]` lalu `[a-z0-9_-]`, panjang total 1..32.
/// Menolak path-traversal (`..`, `/`, `\`, spasi, huruf besar).
bool isValidProfileName(String name) =>
    RegExp(r'^[a-z0-9][a-z0-9_-]{0,31}$').hasMatch(name);

/// Home default agen: env `TIKO_HOME`, else `~/.tiko-agent`.
/// Konsisten dengan `DesktopDaemon.agentHome` di app desktop — registry
/// profil dan home default dibaca dari lokasi yang sama oleh CLI dan GUI.
String defaultAgentHome({Map<String, String>? env}) {
  final environment = env ?? Platform.environment;
  final explicit = environment['TIKO_HOME'];
  if (explicit != null && explicit.isNotEmpty) return explicit;
  final home = Platform.isWindows
      ? (environment['USERPROFILE'] ??
          environment['HOME'] ??
          Directory.current.path)
      : (environment['HOME'] ?? Directory.current.path);
  return p.join(home, '.tiko-agent');
}

/// Path registry profil: `<defaultHome>/profiles.json`.
String defaultProfileRegistryPath({Map<String, String>? env}) =>
    p.join(defaultAgentHome(env: env), 'profiles.json');

/// Satu profil = home terisolasi sendiri (config, data, secret, log).
class Profile {
  Profile({
    required this.name,
    required this.home,
    this.description = '',
    required this.createdAt,
  });

  final String name;

  /// Path absolut yang sudah dinormalisasi.
  final String home;
  final String description;
  final String createdAt;

  Map<String, dynamic> toJson() => {
        'name': name,
        'home': home,
        'description': description,
        'createdAt': createdAt,
      };

  static Profile fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final home = json['home'];
    if (name is! String || home is! String) {
      throw ProfileStoreException('Entri profil tidak valid (name/home)');
    }
    if (!isValidProfileName(name)) {
      throw ProfileStoreException('Nama profil tidak valid di registry: $name');
    }
    final description = json['description'];
    final createdAt = json['createdAt'];
    return Profile(
      name: name,
      home: p.normalize(home),
      description: description is String ? description : '',
      createdAt: createdAt is String ? createdAt : '',
    );
  }
}

/// Hasil resolusi profil aktif untuk sebuah run CLI.
class ResolvedProfile {
  ResolvedProfile({
    required this.profile,
    required this.envConflict,
  });

  final Profile profile;

  /// Path config efektif: `<home>/config/agent.yaml`.
  String get configPath => p.join(profile.home, 'config', 'agent.yaml');

  /// True bila `TIKO_CONFIG` ikut disetel — profil tetap menang (lebih
  /// spesifik), tapi pemanggil wajib memberi peringatan eksplisit.
  /// `TIKO_HOME` TIDAK dianggap konflik: itulah lokasi normal registry.
  final bool envConflict;
}

/// Registry profil: `<defaultHome>/profiles.json`, format:
/// `{"version": 1, "active": "kerja"|null, "profiles": [...]}`.
///
/// Fail-closed: file korup/shape salah → [ProfileStoreException], tidak
/// pernah ditimpa otomatis. Penulisan atomik (temp + rename).
class ProfileStore {
  ProfileStore({required this.registryPath, Map<String, String>? env})
      : env = env ?? Platform.environment;

  final String registryPath;

  /// Environment yang dipakai resolusi home default & `TIKO_PROFILE`
  /// (di-inject agar test deterministik).
  final Map<String, String> env;

  static const int version = 1;

  ProfileRegistry load() {
    final f = File(registryPath);
    if (!f.existsSync()) {
      return ProfileRegistry.empty();
    }
    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    } on FormatException catch (error) {
      throw ProfileStoreException(
          'Registry profil korup (bukan JSON valid): $registryPath — $error');
    }
    final versionValue = decoded['version'];
    if (versionValue is! int || versionValue > version) {
      throw ProfileStoreException(
          'Registry profil versi tidak didukung: $versionValue');
    }
    final rawProfiles = decoded['profiles'];
    if (rawProfiles is! List) {
      throw ProfileStoreException('Registry profil korup: profiles bukan list');
    }
    final profiles = rawProfiles
        .map((e) => Profile.fromJson(e as Map<String, dynamic>))
        .toList();
    final activeValue = decoded['active'];
    final active = activeValue is String && activeValue.isNotEmpty
        ? activeValue
        : null;
    if (active != null && !profiles.any((pr) => pr.name == active)) {
      throw ProfileStoreException(
          'Registry profil korup: profil aktif "$active" tidak ada di daftar');
    }
    return ProfileRegistry(active: active, profiles: profiles);
  }

  Future<void> save(ProfileRegistry registry) async {
    final ordered = (registry.profiles.toList()
          ..sort((a, b) => a.name.compareTo(b.name)));
    final payload = jsonEncode({
      'version': version,
      'active': registry.active,
      'profiles': ordered.map((e) => e.toJson()).toList(),
    });
    final tmp = File('$registryPath.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp');
    await tmp.writeAsString('$payload\n', flush: true);
    await tmp.rename(registryPath);
  }

  /// Validasi + tambah/perbarui profil. Fail-closed bila:
  /// - nama tidak valid,
  /// - home relatif / sama dengan home default,
  /// - home berada di dalam home profil lain (atau sebaliknya — nested),
  /// - home memuat home default (registry ikut tertelan).
  Future<void> upsert(Profile profile) async {
    if (!isValidProfileName(profile.name)) {
      throw ProfileStoreException(
          'Nama profil tidak valid: "${profile.name}" (pola: huruf kecil/'
          'angka, lalu a-z 0-9 _ -, maks 32 karakter)');
    }
    final home = p.normalize(p.absolute(profile.home));
    final defaultHome = p.normalize(p.absolute(defaultAgentHome(env: env)));
    if (!p.isAbsolute(home)) {
      throw ProfileStoreException('Home profil harus path absolut: $home');
    }
    if (home == defaultHome) {
      throw ProfileStoreException(
          'Home profil tidak boleh sama dengan home default ($defaultHome)');
    }
    if (p.isWithin(home, defaultHome)) {
      throw ProfileStoreException(
          'Home profil tidak boleh memuat home default ($home)');
    }
    final registry = load();
    for (final other in registry.profiles) {
      if (other.name == profile.name) continue;
      if (home == other.home ||
          p.isWithin(home, other.home) ||
          p.isWithin(other.home, home)) {
        throw ProfileStoreException(
            'Home profil bertabrakan/nested dengan profil "${other.name}": '
            '$home <-> ${other.home}');
      }
    }
    final next = registry.profiles
        .where((e) => e.name != profile.name)
        .toList()
      ..add(Profile(
        name: profile.name,
        home: home,
        description: profile.description,
        createdAt: profile.createdAt.isEmpty
            ? DateTime.now().toUtc().toIso8601String()
            : profile.createdAt,
      ));
    await save(ProfileRegistry(
      active: registry.active,
      profiles: next,
    ));
  }

  Future<void> remove(String name) async {
    final registry = load();
    if (!registry.profiles.any((e) => e.name == name)) {
      throw ProfileStoreException('Profil tidak dikenal: $name');
    }
    await save(ProfileRegistry(
      active: registry.active == name ? null : registry.active,
      profiles:
          registry.profiles.where((e) => e.name != name).toList(),
    ));
  }

  Future<void> setActive(String name) async {
    final registry = load();
    if (!registry.profiles.any((e) => e.name == name)) {
      throw ProfileStoreException(
          'Profil tidak dikenal: $name (tersedia: '
          '${registry.profiles.map((e) => e.name).join(", ")})');
    }
    await save(ProfileRegistry(active: name, profiles: registry.profiles));
  }

  /// Resolusi profil efektif (docs/30 §2.2):
  /// 1. [flag] (`--profile`),
  /// 2. env `TIKO_PROFILE`,
  /// 3. registry `active` (hasil `tiko profile use`),
  /// 4. null → pemanggil lanjut perilaku lama (env `TIKO_HOME`/`TIKO_CONFIG`/
  ///    `--config`, atau default home).
  ///
  /// Nama tidak dikenal → [ProfileStoreException] (fail-closed) dengan
  /// daftar profil yang tersedia.
  Future<ResolvedProfile?> resolve({
    String? flag,
    Map<String, String>? env,
  }) async {
    final environment = env ?? this.env;
    final flagName = (flag ?? '').trim();
    final envName = (environment['TIKO_PROFILE'] ?? '').trim();
    final registry = load();
    final name = flagName.isNotEmpty
        ? flagName
        : envName.isNotEmpty
            ? envName
            : (registry.active ?? '');
    if (name.isEmpty) return null;
    Profile? profile;
    for (final candidate in registry.profiles) {
      if (candidate.name == name) {
        profile = candidate;
        break;
      }
    }
    if (profile == null) {
      throw ProfileStoreException(
          'Profil "$name" tidak ada di registry. Tersedia: '
          '${registry.profiles.isEmpty ? "(kosong)" : registry.profiles.map((e) => e.name).join(", ")}');
    }
    final envConflict = flagName.isNotEmpty || envName.isNotEmpty
        ? (environment['TIKO_CONFIG'] ?? '').isNotEmpty
        : false;
    return ResolvedProfile(profile: profile, envConflict: envConflict);
  }
}

class ProfileRegistry {
  ProfileRegistry({this.active, required this.profiles});

  ProfileRegistry.empty()
      : active = null,
        profiles = const [];

  final String? active;
  final List<Profile> profiles;
}
