import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:tiko/release_update.dart';
import 'package:tiko/self_update.dart';
import 'package:test/test.dart';

const tikoScript =
    '#!/usr/bin/env bash\nif [[ "\${1:-}" == "version" ]]; then echo "9.9.9"; fi\necho ok\n';
const agentdScript = '#!/usr/bin/env bash\necho ok\n';

/// Fake GitHub release di loopback: endpoint latest + unduhan asset.
class FakeReleaseServer {
  FakeReleaseServer(this.files, {this.tag = 'v9.9.9', this.failApi = false});

  final Map<String, List<int>> files;
  final String tag;
  final bool failApi;
  final requested = <String>[];
  late HttpServer server;
  late String baseUrl;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      requested.add(req.uri.path);
      if (req.uri.path ==
          '/repos/kiosmarmer-commits/Tiko-Agent/releases/latest') {
        if (failApi) {
          req.response.statusCode = 500;
          await req.response.close();
          return;
        }
        final assets = [
          for (final name in files.keys)
            {
              'name': name,
              'browser_download_url': '$baseUrl/download/$name',
            },
        ];
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'tag_name': tag, 'assets': assets}));
        await req.response.close();
        return;
      }
      if (req.uri.path.startsWith('/download/')) {
        final name = req.uri.path.substring('/download/'.length);
        final content = files[name];
        if (content == null) {
          req.response.statusCode = 404;
          await req.response.close();
          return;
        }
        req.response.statusCode = 200;
        req.response.add(content);
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
  }

  Future<void> close() => server.close(force: true);
}

Map<String, List<int>> makeReleaseFiles({
  String? agentdDigestOverride,
  bool withWeb = true,
}) {
  final tiko = utf8.encode(tikoScript);
  final agentd = utf8.encode(agentdScript);
  final files = <String, List<int>>{
    'tiko-linux-x64': tiko,
    'agentd-linux-x64': agentd,
  };
  final sums = StringBuffer();
  for (final e in {'tiko-linux-x64': tiko, 'agentd-linux-x64': agentd}.entries) {
    final hash = e.key == 'agentd-linux-x64' && agentdDigestOverride != null
        ? agentdDigestOverride
        : sha256.convert(e.value).toString();
    sums.writeln('$hash  ${e.key}');
  }
  if (withWeb) {
    final content = utf8.encode('<html>tiko</html>');
    final archive = Archive()
      ..addFile(ArchiveFile(
        'apps/agent_flutter/build/web/index.html',
        content.length,
        content,
      ));
    final zipBytes = ZipEncoder().encode(archive)!;
    files['tiko-web-ui.zip'] = zipBytes;
    sums.writeln('${sha256.convert(zipBytes).toString()}  tiko-web-ui.zip');
  }
  files['SHA256SUMS'] = utf8.encode(sums.toString());
  return files;
}

void main() {
  group('unit', () {
    test('releaseArtifactsFor mapping & fail-closed', () {
      expect(releaseArtifactsFor('linux', 'x64')?.tiko, 'tiko-linux-x64');
      expect(releaseArtifactsFor('linux', 'x86_64')?.tiko, 'tiko-linux-x64');
      expect(
        releaseArtifactsFor('macos', 'arm64')?.agentd,
        'agentd-darwin-arm64',
      );
      expect(
        releaseArtifactsFor('macos', 'aarch64')?.tiko,
        'tiko-darwin-arm64',
      );
      expect(releaseArtifactsFor('windows', 'x64')?.binExt, '.exe');
      expect(releaseArtifactsFor('linux', 'arm64'), isNull);
      expect(releaseArtifactsFor('freebsd', 'x64'), isNull);
    });

    test('sha256EntryFor exact basename', () {
      final sums = 'aaaa  tiko-linux-x64.extra\n${'b' * 64}  tiko-linux-x64\n';
      expect(sha256EntryFor(sums, 'tiko-linux-x64'), 'b' * 64);
      expect(sha256EntryFor(sums, 'tiko'), isNull);
    });

    test('extractZipSecure menolak path traversal', () {
      final archive = Archive()
        ..addFile(ArchiveFile('../evil.txt', 4, utf8.encode('evil')));
      final tmp = Directory.systemTemp.createTempSync('zip-slip-test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final zip = File('${tmp.path}/evil.zip')
        ..writeAsBytesSync(ZipEncoder().encode(archive)!);
      expect(
        () => extractZipSecure(zip, '${tmp.path}/out'),
        throwsStateError,
      );
    });
  });

  group('runReleaseUpdate', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('tiko-release-test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<FakeReleaseServer> startServer(
      Map<String, List<int>> files, {
      String tag = 'v9.9.9',
      bool failApi = false,
    }) async {
      final s = FakeReleaseServer(files, tag: tag, failApi: failApi);
      await s.start();
      return s;
    }

    test('sukses: unduh, verifikasi, install atomik + web bundle', () async {
      final server = await startServer(makeReleaseFiles());
      addTearDown(server.close);
      final prefix = '${tmp.path}/bin';
      final r = await runReleaseUpdate(
        dataDir: '${tmp.path}/data',
        prefix: prefix,
        os: 'linux',
        arch: 'x64',
        apiBase: server.baseUrl,
        restart: false,
      );
      expect(r.ok, isTrue, reason: '${r.error} | ${r.log}');
      expect(r.tag, 'v9.9.9');
      expect(r.installed.length, 2);
      expect(File('$prefix/tiko').readAsStringSync(), tikoScript);
      expect(File('$prefix/agentd').readAsStringSync(), agentdScript);
      final webIndex = File(
        '${tmp.path}/share/tiko-web/apps/agent_flutter/build/web/index.html',
      );
      expect(webIndex.existsSync(), isTrue);
      expect(File('${tmp.path}/data/ESTOP').existsSync(), isFalse);
    });

    test('checksum mismatch → ditolak, biner lama utuh, ESTOP released',
        () async {
      final server = await startServer(
        makeReleaseFiles(agentdDigestOverride: '0' * 64),
      );
      addTearDown(server.close);
      final prefix = '${tmp.path}/bin';
      Directory(prefix).createSync();
      File('$prefix/tiko').writeAsStringSync('LAMA');
      final r = await runReleaseUpdate(
        dataDir: '${tmp.path}/data',
        prefix: prefix,
        os: 'linux',
        arch: 'x64',
        apiBase: server.baseUrl,
        restart: false,
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('SHA256'));
      expect(File('$prefix/tiko').readAsStringSync(), 'LAMA');
      expect(File('${tmp.path}/data/ESTOP').existsSync(), isFalse);
    });

    test('versi sama → up-to-date tanpa unduh biner', () async {
      final server = await startServer(makeReleaseFiles());
      addTearDown(server.close);
      final prefix = '${tmp.path}/bin';
      Directory(prefix).createSync();
      File('$prefix/tiko').writeAsStringSync(tikoScript);
      Process.runSync('chmod', ['+x', '$prefix/tiko']);
      final r = await runReleaseUpdate(
        dataDir: '${tmp.path}/data',
        prefix: prefix,
        os: 'linux',
        arch: 'x64',
        apiBase: server.baseUrl,
        restart: false,
      );
      expect(r.ok, isTrue);
      expect(r.upToDate, isTrue);
      expect(
        server.requested.where((p) => p.startsWith('/download/')),
        isEmpty,
      );
    });

    test('release API gagal → error jujur', () async {
      final server = await startServer(makeReleaseFiles(), failApi: true);
      addTearDown(server.close);
      final r = await runReleaseUpdate(
        dataDir: '${tmp.path}/data',
        prefix: '${tmp.path}/bin',
        os: 'linux',
        arch: 'x64',
        apiBase: server.baseUrl,
        restart: false,
      );
      expect(r.ok, isFalse);
      expect(r.error, isNotNull);
    });

    test('dry-run tanpa efek samping', () async {
      final server = await startServer(makeReleaseFiles());
      addTearDown(server.close);
      final r = await runReleaseUpdate(
        dataDir: '${tmp.path}/data',
        prefix: '${tmp.path}/bin',
        dryRun: true,
        os: 'linux',
        arch: 'x64',
        apiBase: server.baseUrl,
        restart: false,
      );
      expect(r.ok, isTrue);
      expect(r.dryRun, isTrue);
      expect(server.requested, isEmpty);
    });
  });
}
