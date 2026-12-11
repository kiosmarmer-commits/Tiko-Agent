part of 'tiko_runtime.dart';

/// docs/56 — installer dependency skill (opt-in via
/// `skills.auto_install_deps`, default off). Perintah `deps:` di
/// frontmatter SKILL.md dijalankan SEKALI per (slug, sha256) di OS
/// sandbox yang sama dengan script tools. Kontrak:
/// - Tanpa sandbox = semua dilewati (fail-closed, tidak pernah di-host).
/// - Satu dep gagal = sisa dep skill itu dilewati; skill tetap dimuat
///   (event `skill.deps_failed` jujur — dependency mungkin belum ada).
/// - Marker `data/skill_deps/<slug>-<hash>.done` mencegah eksekusi ulang
///   per versi skill (ubah isi skill = hash berubah = dep dievaluasi lagi).
class SkillDepsInstaller {
  SkillDepsInstaller(this._rt);

  final TikoRuntime _rt;

  /// Stamp eksekusi per proses (menghindari cek disk berulang).
  final Set<String> _attempted = {};

  Future<void> ensureAll() async {
    if (!_rt.config.skillsAutoInstallDeps) return;
    final sb = _rt._sandbox;
    for (final skill in _rt.skills.all) {
      if (skill.deps.isEmpty) continue;
      final hash = (skill.sha256 == null || skill.sha256!.isEmpty)
          ? 'nover'
          : skill.sha256!.substring(
              0, skill.sha256!.length.clamp(0, 12).toInt());
      final key = '${skill.slug}-$hash';
      if (!_attempted.add(key)) continue;
      final marker = File(p.join(_rt.dataDir, 'skill_deps', '$key.done'));
      if (marker.existsSync()) continue;
      if (sb == null) {
        _rt.events.emit('skill.deps_skipped', {
          'skill': skill.slug,
          'reason': 'sandbox tidak tersedia (fail-closed)',
          'deps': skill.deps.length,
        });
        continue;
      }
      var ok = true;
      for (var i = 0; i < skill.deps.length && ok; i++) {
        final dep = skill.deps[i].trim();
        if (dep.isEmpty || dep.length > 500) {
          ok = false;
          _rt.events.emit('skill.deps_failed', {
            'skill': skill.slug,
            'dep_index': i,
            'error': 'perintah deps kosong atau terlalu panjang',
          });
          break;
        }
        final argv =
            dep.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
        if (argv.length > 16) {
          ok = false;
          _rt.events.emit('skill.deps_failed', {
            'skill': skill.slug,
            'dep_index': i,
            'error': 'perintah deps lebih dari 16 kata (ditolak)',
          });
          break;
        }
        try {
          final result = await sb.run(argv, timeout: const Duration(minutes: 5));
          if (result == null) {
            ok = false;
            _rt.events.emit('skill.deps_failed', {
              'skill': skill.slug,
              'dep_index': i,
              'error': 'sandbox tidak dapat mengeksekusi (fail-closed)',
            });
            break;
          }
          if (result.exitCode != 0) {
            ok = false;
            _rt.events.emit('skill.deps_failed', {
              'skill': skill.slug,
              'dep_index': i,
              'exit': result.exitCode,
              'error': (result.stderr ?? result.stdout ?? '')
                  .toString()
                  .trim()
                  .substring(
                    0,
                    ((result.stderr ?? result.stdout ?? '')
                                .toString()
                                .trim()
                                .length)
                            .clamp(0, 300)
                        .toInt(),
                  ),
            });
            break;
          }
        } catch (e) {
          ok = false;
          _rt.events.emit('skill.deps_failed', {
            'skill': skill.slug,
            'dep_index': i,
            'error': '$e',
          });
          break;
        }
      }
      if (!ok) continue;
      try {
        marker.parent.createSync(recursive: true);
        marker.writeAsStringSync(
          '${DateTime.now().toUtc().toIso8601String()}\n',
          flush: true,
        );
      } catch (_) {
        // best-effort: marker gagal = dep akan dicoba ulang boot berikutnya.
      }
      _rt.events.emit('skill.deps_installed', {
        'skill': skill.slug,
        'deps': skill.deps.length,
      });
    }
  }
}
