import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Fase 1 — kualitas retrieval: provider ddg_lite, dedup near-duplicate
/// SimHash, ekstraksi konten utama (trafilatura-style), dan peringatan
/// bukti bila semua fetch halaman gagal.
/// SsrfGuard yang selalu lolos agar tes tidak melakukan DNS lookup.
class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

void main() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  ToolContext ctx() => ToolContext(session: session, workspacePath: '.');

  http.Response _html(String body) => http.Response.bytes(
    utf8.encode(body),
    200,
    headers: {'content-type': 'text/html; charset=utf-8'},
  );

  group('DDG Lite', () {
    const liteBody = '''
<html><body><table>
<tr><td>1.</td><td><a class="result-link" href="https://contoh.dev/artikel">Artikel Contoh</a></td></tr>
<tr><td class="result-snippet" colspan="2">Cuplikan artikel contoh</td></tr>
<tr><td>2.</td><td><a class="result-link" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fcontoh.dev%2Fdua&amp;rut=x">Hasil Dua</a></td></tr>
<tr><td class="result-snippet" colspan="2">Cuplikan dua</td></tr>
<tr><td>3.</td><td><a class="result-link" href="">tanpa URL — di-skip</a></td></tr>
</table></body></html>
''';

    test('L1: ddg_html 503 → fallback ke ddg_lite, hasil terurai', () async {
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'html.duckduckgo.com') {
          return http.Response('busy', 503);
        }
        if (request.url.host == 'lite.duckduckgo.com') {
          expect(request.url.path, '/lite/');
          expect(request.body, contains('q=tes'));
          return _html(liteBody);
        }
        if (request.url.host == 'api.duckduckgo.com') {
          return http.Response('{"RelatedTopics": []}', 200);
        }
        return http.Response('not found', 404);
      });
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await tool.run({'query': 'tes', 'fetch_pages': false}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('https://contoh.dev/artikel'));
      expect(res.content, contains('Artikel Contoh'));
      expect(res.content, contains('Cuplikan artikel contoh'));
      // URL uddg dibongkar ke URL aslinya.
      expect(res.content, contains('https://contoh.dev/dua'));
      // Entri tanpa URL di-skip.
      expect(res.content, isNot(contains('tanpa URL')));
    });

    test(
      'L2: ddg_lite 403 (bot-block) → fallback eligible, chain lanjut',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == '127.0.0.1') {
            throw Exception('connection refused');
          }
          if (request.url.host == 'lite.duckduckgo.com') {
            return http.Response('forbidden', 403);
          }
          if (request.url.host == 'api.duckduckgo.com') {
            return http.Response('{"RelatedTopics": []}', 200);
          }
          if (request.url.host == 'html.duckduckgo.com') {
            return _html('<div class="results-empty">kosong</div>');
          }
          return http.Response('not found', 404);
        });
        final tool = WebSearchTool(
          searxngBaseUrl: 'http://127.0.0.1:1',
          client: client,
          ssrf: _NoopSsrf(),
        );
        final res = await tool.run({
          'query': 'tes',
          'fetch_pages': false,
        }, ctx());
        // 403 dari endpoint keyless bukan salah konfigurasi: chain lanjut
        // lalu berakhir dengan error gabungan jujur.
        expect(res.isError, isTrue);
        expect(res.content, contains('ddg_lite'));
        expect(res.content, contains('Semua provider gagal'));
      },
    );
  });

  group('Dedup near-duplicate (SimHash)', () {
    test(
      'D1: dua hasil cuplikan identik beda URL → hanya satu tampil',
      () async {
        const body = '''
<div class="result">
  <h2><a class="result__a" href="https://a.example/one">Duplikat</a></h2>
  <a class="result__snippet">Teks cuplikan yang persis sama panjang sekali untuk pengujian dedup</a>
</div>
<div class="result">
  <h2><a class="result__a" href="https://b.example/two">Duplikat</a></h2>
  <a class="result__snippet">Teks cuplikan yang persis sama panjang sekali untuk pengujian dedup</a>
</div>
''';
        final client = MockClient((request) async {
          if (request.url.host == '127.0.0.1') {
            throw Exception('connection refused');
          }
          if (request.url.host == 'html.duckduckgo.com') return _html(body);
          return http.Response('[]', 200);
        });
        final tool = WebSearchTool(
          searxngBaseUrl: 'http://127.0.0.1:1',
          ddgsEnabled: false,
          client: client,
          ssrf: _NoopSsrf(),
        );
        final res = await tool.run({
          'query': 'tes',
          'fetch_pages': false,
        }, ctx());
        expect(res.isError, isFalse, reason: res.content);
        expect(res.content, contains('https://a.example/one'));
        expect(res.content, isNot(contains('https://b.example/two')));
      },
    );

    test('D2: hasil beda konten tidak terbuang oleh dedup', () async {
      const body = '''
<div class="result">
  <h2><a class="result__a" href="https://a.example/x">Satu</a></h2>
  <a class="result__snippet">Pembahasan tentang kompresi data lossless dan entropi Shannon</a>
</div>
<div class="result">
  <h2><a class="result__a" href="https://b.example/y">Dua</a></h2>
  <a class="result__snippet">Resep masakan rendang padang asli dengan santan kelapa</a>
</div>
''';
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'html.duckduckgo.com') return _html(body);
        return http.Response('[]', 200);
      });
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await tool.run({'query': 'tes', 'fetch_pages': false}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('https://a.example/x'));
      expect(res.content, contains('https://b.example/y'));
    });
  });

  group('Ekstraksi konten utama (trafilatura-style)', () {
    test('E1: nav/script dibuang, isi article dipertahankan', () async {
      const pageHtml = '''
<html><body>
<nav>Menu Beranda Tentang Kontak Login Daftar</nav>
<script>var tracker = 'x';</script>
<article><h1>Judul Isi</h1><p>Paragraf inti artikel yang panjang dan bermakna.</p></article>
<footer>Hak cipta 2026 Semua Hak Dilindungi Kebijakan Privasi</footer>
</body></html>
''';
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'html.duckduckgo.com') {
          return _html(
            '<div class="result"><h2><a class="result__a" '
            'href="https://artikel.example/satu">Artikel</a></h2>'
            '<a class="result__snippet">cuplikan</a></div>',
          );
        }
        return _html(pageHtml);
      });
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        fetchTop: 1,
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await tool.run({'query': 'tes'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('Paragraf inti artikel'));
      expect(res.content, isNot(contains('Menu Beranda Tentang Kontak')));
      expect(res.content, isNot(contains("var tracker")));
      expect(res.content, isNot(contains('Hak cipta 2026')));
    });
  });

  group('Peringatan bukti (refusal hint)', () {
    test('R1: semua fetch halaman gagal → peringatan bukti muncul', () async {
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'html.duckduckgo.com') {
          return _html(
            '<div class="result"><h2><a class="result__a" '
            'href="https://down.example/satu">Situs Mati</a></h2>'
            '<a class="result__snippet">cuplikan</a></div>',
          );
        }
        return http.Response('server down', 500);
      });
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        fetchTop: 1,
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await tool.run({'query': 'tes'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('Peringatan bukti'));
      expect(res.content, contains('bukti hanya cuplikan SERP'));
    });

    test('R2: fetch sukses → tidak ada peringatan bukti', () async {
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'html.duckduckgo.com') {
          return _html(
            '<div class="result"><h2><a class="result__a" '
            'href="https://ok.example/satu">Situs OK</a></h2>'
            '<a class="result__snippet">cuplikan</a></div>',
          );
        }
        return _html('<p>Isi halaman normal yang cukup panjang.</p>');
      });
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        fetchTop: 1,
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await tool.run({'query': 'tes'}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('Isi halaman normal'));
      expect(res.content, isNot(contains('Peringatan bukti')));
    });
  });
}
