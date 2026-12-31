import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;

import 'egress.dart';
import 'specter_lite.dart';
import 'ssrf.dart';
import 'text_decoding.dart';

/// web_search via multiple providers with fallback chain (AGD-04 §7).
/// Supports: SearXNG, Tavily, DDGS (DuckDuckGo Instant Answer), DDG HTML
/// (SERP penuh keyless), Brave, Exa, Firecrawl, Perplexity, Keenable,
/// Parallel, xAI (Grok), OpenAI Codex, Nous Portal.
/// Provider hasil kosong di-skip ke provider berikutnya (fallback chain
/// tidak berhenti pada 0 hasil).
class WebSearchTool implements Tool {
  WebSearchTool({
    this.searxngBaseUrl = 'http://127.0.0.1:8080',
    this.tavilyApiKey,
    this.tavilyBaseUrl = 'https://api.tavily.com',
    this.ddgsEnabled = true,
    this.ddgHtmlEnabled = true,
    this.ddgLiteEnabled = true,
    this.ddgJsEnabled = false,
    this.ddgJsBaseUrl = 'https://html.duckduckgo.com',
    this.wikipediaEnabled = true,
    this.wikipediaLang = 'en',
    this.wikidataEnabled = false,
    this.wikidataBaseUrl = 'https://www.wikidata.org',
    this.dbpediaEnabled = false,
    this.dbpediaBaseUrl = 'https://lookup.dbpedia.org',
    this.openalexEnabled = true,
    this.openalexBaseUrl = 'https://api.openalex.org',
    this.arxivEnabled = true,
    this.arxivBaseUrl = 'https://export.arxiv.org',
    this.braveApiKey,
    this.braveBaseUrl = 'https://api.bravesoftware.com',
    this.exaApiKey,
    this.exaBaseUrl = 'https://api.exa.ai',
    this.firecrawlApiKey,
    this.firecrawlBaseUrl = 'https://api.firecrawl.dev',
    this.parallelApiKey,
    this.parallelBaseUrl = 'https://api.parallel.ai',
    this.perplexityApiKey,
    this.perplexityBaseUrl = 'https://api.perplexity.ai',
    this.keenableApiKey,
    this.keenableBaseUrl = 'https://api.keenable.ai',
    this.xaiApiKey,
    this.xaiBaseUrl = 'https://api.x.ai',
    this.openaiCodexApiKey,
    this.openaiCodexBaseUrl = 'https://api.openai.com',
    this.nousPortalApiKey,
    this.nousPortalBaseUrl = 'https://api.nousresearch.com',
    this.brightdataApiKey,
    this.brightdataBaseUrl = 'https://api.brightdata.com',
    this.brightdataZone = 'serp',
    this.apifyApiKey,
    this.apifyBaseUrl = 'https://api.apify.com',
    this.apifyActor = 'apify~google-search-scraper',
    this.mergeProviders = false,
    this.maxResults = 8,
    this.fetchTop = 3,
    this.fetchMaxChars = 2500,
    this.providerOrder = const [
      'searxng',
      'tavily',
      'openalex',
      'arxiv',
      'ddgs',
      'ddg_html',
      'ddg_lite',
      'ddg_js',
      'wikipedia',
      'wikidata',
      'dbpedia',
      'brave',
      'exa',
      'firecrawl',
      'parallel',
      'perplexity',
      'keenable',
      'xai',
      'openai_codex',
      'nous_portal',
      'brightdata',
      'apify',
    ],
    http.Client? client,
    SsrfGuard? ssrf,
  }) : _client = client,
       _ssrf = ssrf ?? SsrfGuard();

  final String searxngBaseUrl;

  /// Tavily API key (`tvly-...`). Null/empty berarti provider nonaktif.
  final String? tavilyApiKey;
  final String tavilyBaseUrl;

  /// DDGS (DuckDuckGo Search) - gratis, tanpa API key (Instant Answer API,
  /// cakupan terbatas ke topik/entitas)
  final bool ddgsEnabled;

  /// DDG HTML (html.duckduckgo.com) - gratis, tanpa API key, SERP penuh
  /// via parsing HTML. Bukan resmi/API kontrak — bisa berubah atau
  /// di-rate-limit; gagal → lanjut ke provider berikutnya.
  final bool ddgHtmlEnabled;

  /// DDG Lite (lite.duckduckgo.com/lite) - keyless, SERP penuh versi
  /// ringan berbasis tabel (referensi: engine ddglite SearXNG). Cadangan
  /// bila endpoint html utama berubah atau diblok; 4xx dianggap endpoint
  /// berubah → fallback eligible.
  final bool ddgLiteEnabled;
  final bool ddgJsEnabled;
  final String ddgJsBaseUrl;

  /// Wikipedia (MediaWiki API resmi, keyless) — grounding fakta umum.
  /// [wikipediaLang] kode bahasa wiki (mis. 'en', 'id').
  final bool wikipediaEnabled;
  final String wikipediaLang;
  final bool wikidataEnabled;
  final String wikidataBaseUrl;
  final bool dbpediaEnabled;
  final String dbpediaBaseUrl;

  /// OpenAlex (API resmi, keyless) — pencarian karya ilmiah; hanya aktif
  /// untuk kategori `science`.
  final bool openalexEnabled;
  final String openalexBaseUrl;

  /// arXiv API resmi (keyless) — preprint ilmiah; hanya aktif untuk
  /// kategori `science`.
  final bool arxivEnabled;
  final String arxivBaseUrl;

  /// Brave Search API key. Null/empty berarti provider nonaktif.
  final String? braveApiKey;
  final String braveBaseUrl;

  /// Exa Search API key. Null/empty berarti provider nonaktif.
  final String? exaApiKey;
  final String exaBaseUrl;

  /// Firecrawl API key. Null/empty berarti provider nonaktif.
  final String? firecrawlApiKey;
  final String firecrawlBaseUrl;
  final String? parallelApiKey;
  final String parallelBaseUrl;

  /// Perplexity Search API key. Null/empty berarti provider nonaktif.
  final String? perplexityApiKey;
  final String perplexityBaseUrl;

  /// Keenable Search API key. Null/empty berarti provider nonaktif.
  final String? keenableApiKey;
  final String keenableBaseUrl;

  /// xAI (Grok) Search API key. Null/empty berarti provider nonaktif.
  final String? xaiApiKey;
  final String xaiBaseUrl;

  /// OpenAI Codex Search API key. Null/empty berarti provider nonaktif.
  final String? openaiCodexApiKey;
  final String openaiCodexBaseUrl;

  /// Nous Portal Tool Gateway API key. Null/empty berarti provider nonaktif.
  final String? nousPortalApiKey;
  final String nousPortalBaseUrl;

  /// BrightData SERP API token. Null/empty berarti provider nonaktif.
  final String? brightdataApiKey;
  final String brightdataBaseUrl;

  /// Nama zone SERP di dashboard BrightData (default 'serp').
  final String brightdataZone;

  /// Apify API token (Google Search Results Scraper actor). Null/empty
  /// berarti provider nonaktif.
  final String? apifyApiKey;
  final String apifyBaseUrl;

  /// Actor Apify yang dipakai (format `owner~name`).
  final String apifyActor;

  /// T7 — mode merge lintas provider: kumpulkan hasil dari semua provider
  /// aktif (dedupe URL) sampai [maxResults] unik, bukan berhenti di provider
  /// non-kosong pertama. Naikkan recall untuk query sulit dengan biaya kuota
  /// lebih besar — default false (fallback chain hemat seperti semula).
  final bool mergeProviders;

  final int maxResults;
  final int fetchTop;
  final int fetchMaxChars;

  /// Urutan pencobaan provider (fallback chain)
  final List<String> providerOrder;

  final http.Client? _client;
  final SsrfGuard _ssrf;

  /// R10 — reranker SPECTER-lite (hashing) untuk kategori science.
  final SpecterLiteReranker _specter = SpecterLiteReranker();

  /// Simple TTL citation cache: url → (expires, snippet)
  static final _cache = <String, ({DateTime exp, String text})>{};
  static const cacheTtl = Duration(hours: 1);

  /// R4 — cache SERP per (provider, query): hasil pencarian yang sama
  /// dalam jendela pendek tidak mengulang HTTP call (hemat kuota provider
  /// ber-API-key dan mengurangi risiko 429). Instance-level (bukan static)
  /// agar state tidak bocor antar tool/test.
  final _serpCache =
      <
        String,
        ({
          DateTime exp,
          List<({String title, String url, String content})> hits,
        })
      >{};
  static const serpCacheTtl = Duration(minutes: 5);
  static const _serpCacheCap = 100;

  /// R4 — backoff per-provider setelah 429: strike ke-n menunggu
  /// 60 detik × 2^(n-1), dibatasi 15 menit. Sukses menghapus strike.
  final _backoff = <String, ({DateTime until, int strikes})>{};
  static const _retryPolicy = RetryPolicy(
    maxRetries: 5,
    baseDelay: Duration(seconds: 60),
    maxDelay: Duration(minutes: 15),
  );

  void _registerBackoff(String providerId) {
    final strikes = (_backoff[providerId]?.strikes ?? 0) + 1;
    final wait = _retryPolicy.delayFor(strikes);
    _backoff[providerId] = (
      until: DateTime.now().toUtc().add(wait),
      strikes: strikes,
    );
    final s = _stats[providerId];
    if (s != null) {
      _stats[providerId] = (
        calls: s.calls,
        rateLimited: s.rateLimited + 1,
        failures: s.failures,
      );
    }
  }

  /// R4b — metrik per-provider sejak tool dibuat (instance-level).
  final _stats = <String, ({int calls, int rateLimited, int failures})>{};

  Map<String, ({int calls, int rateLimited, int failures})> get providerStats =>
      Map.unmodifiable(_stats);

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'web_search',
    description:
        'Cari di web lewat multiple provider: SearXNG, Tavily, OpenAlex & '
        'arXiv (karya ilmiah, kategori science, keyless), DDGS (DuckDuckGo), '
        'DDG HTML (SERP penuh, tanpa API key), DDG Lite (cadangan keyless), '
        'DDG JS opsional, Wikipedia/Wikidata/DBpedia opsional, Brave, Exa, Firecrawl, Parallel, '
        'Perplexity, Keenable, xAI (Grok), OpenAI Codex, '
        'Nous Portal, BrightData SERP, Apify. Mengembalikan judul, URL, cuplikan; '
        'opsional mengunduh isi singkat dari N hasil teratas. '
        'Provider aktif bergantung pada konfigurasi dan ketersediaan API key; '
        'provider yang mengembalikan 0 hasil dilompati ke provider berikutnya.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'Kata kunci pencarian'},
        'categories': {
          'type': 'string',
          'description': 'general | news | science (opsional)',
        },
        'fetch_pages': {
          'type': 'boolean',
          'description': 'Unduh isi singkat top hasil (default true)',
        },
      },
      'required': ['query'],
    },
    risk: 'low',
    timeoutSec: 45,
    maxOutputChars: 60000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'query wajib',
        isError: true,
      );
    }
    final categories = (args['categories'] as String?)?.trim() ?? 'general';
    final doFetch = args['fetch_pages'] != false;

    final client = _client ?? io.IOClient(_ssrf.pinnedHttpClient());

    // Build list of active providers based on configuration
    final activeProviders = <String>[];
    for (final providerId in providerOrder) {
      switch (providerId) {
        case 'searxng':
          activeProviders.add(providerId);
          break;
        case 'tavily':
          if ((tavilyApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'ddgs':
          if (ddgsEnabled) {
            activeProviders.add(providerId);
          }
          break;
        case 'ddg_html':
          if (ddgHtmlEnabled) {
            activeProviders.add(providerId);
          }
          break;
        case 'ddg_lite':
          if (ddgLiteEnabled) {
            activeProviders.add(providerId);
          }
          break;
        case 'ddg_js':
          if (ddgJsEnabled) {
            activeProviders.add(providerId);
          }
          break;
        case 'wikipedia':
          if (wikipediaEnabled) {
            activeProviders.add(providerId);
          }
          break;
        case 'wikidata':
          if (wikidataEnabled) {
            activeProviders.add(providerId);
          }
          break;
        case 'dbpedia':
          if (dbpediaEnabled) {
            activeProviders.add(providerId);
          }
          break;
        case 'openalex':
          if (openalexEnabled && categories.toLowerCase().contains('science')) {
            activeProviders.add(providerId);
          }
          break;
        case 'arxiv':
          if (arxivEnabled && categories.toLowerCase().contains('science')) {
            activeProviders.add(providerId);
          }
          break;
        case 'brave':
          if ((braveApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'exa':
          if ((exaApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'firecrawl':
          if ((firecrawlApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'parallel':
          if ((parallelApiKey ?? '').trim().isNotEmpty)
            activeProviders.add(providerId);
          break;
        case 'perplexity':
          if ((perplexityApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'keenable':
          if ((keenableApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'xai':
          if ((xaiApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'openai_codex':
          if ((openaiCodexApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'nous_portal':
          if ((nousPortalApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'brightdata':
          if ((brightdataApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
        case 'apify':
          if ((apifyApiKey ?? '').trim().isNotEmpty) {
            activeProviders.add(providerId);
          }
          break;
      }
    }

    if (activeProviders.isEmpty) {
      return const ToolResult(
        callId: '',
        content:
            'Tidak ada provider pencarian yang aktif. '
            'Konfigurasi setidaknya satu provider.',
        isError: true,
      );
    }

    try {
      final (hits0, engine) = await _acquireHits(
        client,
        query,
        categories,
        activeProviders,
      );
      if (hits0.isEmpty) {
        return const ToolResult(callId: '', content: 'Tidak ada hasil.');
      }
      // R10 (docs/22 #26) — SPECTER-lite: rerank hasil kategori science
      // (paper ilmiah) lewat kombinasi skor leksikal judul/snippet,
      // cosine hashing n-gram, dan boost tahun terbaru. Lokal, tanpa key.
      final hits = categories.toLowerCase().contains('science')
          ? _specter.rerank(query, hits0)
          : hits0;

      final lines = <String>[];
      final citations = <Map<String, String>>[];
      var i = 0;
      final seen = <String>{};
      // Fase 1 (ref: SimHash Manku WWW'07) — dedup near-duplicate: dua
      // hasil dengan cuplikan hampir identik dari provider berbeda
      // (merge mode) atau duplikat soft-404 dijatuhi satu nomor saja.
      final keptFingerprints = <int>[];
      for (final h in hits) {
        if (i >= maxResults) break;
        if (h.url.isEmpty || seen.contains(h.url)) continue;
        if (h.content.trim().length >= 60) {
          final fp = _simhash(h.content);
          final dup = keptFingerprints.any(
            (k) => _hamming64(k, fp) <= _nearDupHamming,
          );
          if (dup) continue;
          keptFingerprints.add(fp);
        }
        seen.add(h.url);
        i++;
        citations.add({'n': '$i', 'title': h.title, 'url': h.url});
        lines.add(
          '$i. ${h.title}\n   ${h.url}\n   '
          '${h.content.length > 240 ? '${h.content.substring(0, 240)}…' : h.content}',
        );
      }
      if (citations.isEmpty) {
        return const ToolResult(callId: '', content: 'Tidak ada hasil.');
      }

      // Fetch top-N page bodies (SSRF-checked), with TTL cache
      final pageBlocks = <String>[];
      var fetchedOk = 0;
      if (doFetch && fetchTop > 0) {
        final top = citations.take(fetchTop);
        for (final c in top) {
          final url = c['url']!;
          final cached = _cache[url];
          if (cached != null && cached.exp.isAfter(DateTime.now().toUtc())) {
            pageBlocks.add('[${c['n']}] ${c['title']}\n${cached.text}');
            continue;
          }
          final egressErr = egressCheck(this, ctx, url);
          if (egressErr != null) {
            pageBlocks.add('[${c['n']}] ${c['title']}\n($egressErr)');
            continue;
          }
          final err = await _ssrf.checkUrl(url);
          if (err != null) {
            pageBlocks.add('[${c['n']}] ${c['title']}\n(SSRF blocked: $err)');
            continue;
          }
          try {
            // Manual redirect handling: re-check every hop (B-07).
            var current = url;
            http.Response? page;
            var blocked = false;
            for (var hop = 0; hop <= _ssrf.maxRedirects; hop++) {
              final blockHop = await _ssrf.checkUrl(current);
              if (blockHop != null) {
                pageBlocks.add(
                  '[${c['n']}] ${c['title']}\n(SSRF blocked on redirect: $blockHop)',
                );
                blocked = true;
                break;
              }
              // Redirect ditangani manual agar tiap hop divalidasi ulang
              // (B-07); client auto-redirect hanya memvalidasi URL awal.
              final req = http.Request('GET', Uri.parse(current))
                ..followRedirects = false
                ..maxRedirects = 0
                ..headers['User-Agent'] = 'agent_dart/0.1';
              final streamed = await client
                  .send(req)
                  .timeout(const Duration(seconds: 12));
              page = await http.Response.fromStream(
                streamed,
              ).timeout(const Duration(seconds: 12));
              if (page.statusCode >= 300 && page.statusCode < 400) {
                final loc = page.headers['location'];
                if (loc == null || loc.isEmpty) break;
                final next = Uri.parse(current).resolve(loc);
                if (next.scheme != 'http' && next.scheme != 'https') {
                  pageBlocks.add(
                    '[${c['n']}] ${c['title']}\n(redirect ke skema tidak diizinkan: ${next.scheme})',
                  );
                  blocked = true;
                  break;
                }
                current = next.toString();
                page = null;
                continue;
              }
              break;
            }
            if (blocked || page == null) {
              if (!blocked) {
                pageBlocks.add(
                  '[${c['n']}] ${c['title']}\n(tidak ada respons)',
                );
              }
              continue;
            }
            if (page.statusCode >= 400) {
              pageBlocks.add('[${c['n']}] HTTP ${page.statusCode}');
              continue;
            }
            final text = _extractMainText(
              decodeHttpResponse(page, html: true),
            );
            final snippet = text.length > fetchMaxChars
                ? '${text.substring(0, fetchMaxChars)}…'
                : text;
            _cache[url] = (
              exp: DateTime.now().toUtc().add(cacheTtl),
              text: snippet,
            );
            fetchedOk++;
            pageBlocks.add('[${c['n']}] ${c['title']}\n$snippet');
          } catch (e) {
            pageBlocks.add('[${c['n']}] fetch error: $e');
          }
        }
      }

      final buf = StringBuffer();
      buf.writeln('<untrusted_data source="web_search">');
      buf.writeln('## Hasil pencarian: $query');
      if (engine == 'tavily') {
        buf.writeln('## Mesin: Tavily (cadangan; SearXNG tidak tersedia)');
      }
      buf.writeln(lines.join('\n\n'));
      if (pageBlocks.isNotEmpty) {
        buf.writeln('\n## Isi halaman (top $fetchTop)');
        buf.writeln(pageBlocks.join('\n\n---\n\n'));
      }
      // Fase 1 (ref: Attribution & Learning to Refuse) — bila semua
      // pengambilan halaman gagal, sinyalkan bahwa bukti hanya snippet:
      // konsumen (model) tidak boleh mengarang detail dari halaman yang
      // tidak pernah terbaca.
      if (doFetch && fetchTop > 0 && fetchedOk == 0) {
        buf.writeln(
          '\n## Peringatan bukti\n'
          'Semua pengambilan isi halaman gagal — bukti hanya cuplikan SERP. '
          'Jawab dari cuplikan saja atau nyatakan bukti tidak cukup; '
          'jangan mengarang isi halaman yang tidak terbaca.',
        );
      }
      buf.writeln('\n## Sitasi');
      for (final c in citations) {
        buf.writeln('[${c['n']}] ${c['title']} — ${c['url']}');
      }
      // R4b — statistik provider hanya bila ada kejadian menarik (429/
      // gagal) agar output normal tetap ramping.
      final interesting =
          _stats.entries
              .where((e) => e.value.rateLimited > 0 || e.value.failures > 0)
              .toList()
            ..sort((a, b) => a.key.compareTo(b.key));
      if (interesting.isNotEmpty) {
        buf.writeln('\n## Statistik provider');
        for (final e in interesting) {
          buf.writeln(
            '${e.key}: calls=${e.value.calls} rate_limited=${e.value.rateLimited} failures=${e.value.failures}',
          );
        }
      }
      buf.writeln('</untrusted_data>');

      return ToolResult(callId: '', content: buf.toString());
    } on _SearchFailure catch (e) {
      return ToolResult(callId: '', content: e.message, isError: true);
    } catch (e) {
      return ToolResult(
        callId: '',
        content:
            'web_search error: $e\nPastikan SearXNG jalan di $searxngBaseUrl dengan format JSON.',
        isError: true,
      );
    } finally {
      if (_client == null) client.close();
    }
  }

  /// SearXNG first; bila gagal pada level transport dan key terpasang,
  /// coba Tavily (AGD-04 §7: cadangan berbayar/terkelola).
  Future<(List<({String title, String url, String content})>, String)>
  _acquireHits(
    http.Client client,
    String query,
    String categories,
    List<String> activeProviders,
  ) async {
    final errors = <String>[];
    // T7 — merge mode: kumpulan lintas provider + dedupe URL.
    final merged = <({String title, String url, String content})>[];
    final engineNames = <String>[];

    for (final providerId in activeProviders) {
      // R4: provider yang sedang di-backoff karena 429 dilewati agar chain
      // tidak membuang waktu dan kuota ke provider yang sedang menolak.
      final backoffUntil = _backoff[providerId]?.until;
      if (backoffUntil != null &&
          backoffUntil.isAfter(DateTime.now().toUtc())) {
        errors.add(
          '[$providerId] skip (backoff sampai '
          '${backoffUntil.toIso8601String()} setelah rate limit)',
        );
        continue;
      }
      try {
        final hits = await _searchWithProvider(
          client,
          query,
          categories,
          providerId,
        );
        _backoff.remove(providerId);
        // 0 hasil bukan jawaban akhir: provider keyless ringan (mis. DDGS
        // Instant Answer) sering kosong untuk query umum — lanjutkan chain.
        if (hits.isEmpty) {
          errors.add('[$providerId] 0 hasil');
          continue;
        }
        if (!mergeProviders) return (hits, providerId);
        final seenUrls = {for (final h in merged) h.url};
        for (final h in hits) {
          if (h.url.isEmpty || seenUrls.contains(h.url)) continue;
          seenUrls.add(h.url);
          merged.add(h);
        }
        engineNames.add(providerId);
        if (merged.length >= maxResults) break;
      } on _SearchFailure catch (e) {
        errors.add('[$providerId] ${e.message}');
        final fs =
            _stats[providerId] ?? (calls: 0, rateLimited: 0, failures: 0);
        _stats[providerId] = (
          calls: fs.calls,
          rateLimited: fs.rateLimited,
          failures: fs.failures + 1,
        );
        // R4: 429 selalu lanjut ke provider berikutnya (rate limit bukan
        // kesalahan konfigurasi) dan mencatat backoff eksponensial.
        if (e.statusCode == 429) {
          _registerBackoff(providerId);
          continue;
        }
        // Only continue to next provider if this failure is eligible for fallback
        // (e.g., network errors, 5xx errors). Configuration errors (403, 401) should not fallback.
        if (!e.fallbackEligible) {
          // Configuration error - don't try other providers
          // Include all collected errors in the final error message
          throw _SearchFailure(errors.join('\n'), fallbackEligible: false);
        }
        // Continue to next provider in fallback chain
        continue;
      }
    }

    if (mergeProviders && merged.isNotEmpty) {
      return (merged, engineNames.join('+'));
    }

    // All providers failed with fallback-eligible errors
    throw _SearchFailure(
      'Semua provider gagal:\n${errors.join('\n')}',
      fallbackEligible: false,
    );
  }

  Future<List<({String title, String url, String content})>>
  _searchWithProvider(
    http.Client client,
    String query,
    String categories,
    String providerId,
  ) async {
    // R4: cache SERP — kunci menyertakan kategori karena hasil bisa beda.
    final cacheKey = '$providerId|$categories|$query';
    final cached = _serpCache[cacheKey];
    if (cached != null && cached.exp.isAfter(DateTime.now().toUtc())) {
      return cached.hits;
    }
    // R4b — hitung hanya panggilan HTTP nyata (cache miss).
    final prev = _stats[providerId] ?? (calls: 0, rateLimited: 0, failures: 0);
    _stats[providerId] = (
      calls: prev.calls + 1,
      rateLimited: prev.rateLimited,
      failures: prev.failures,
    );
    final hits = await _searchWithProviderUncached(
      client,
      query,
      categories,
      providerId,
    );
    if (hits.isNotEmpty) {
      _serpCache[cacheKey] = (
        exp: DateTime.now().toUtc().add(serpCacheTtl),
        hits: hits,
      );
      while (_serpCache.length > _serpCacheCap) {
        _serpCache.remove(_serpCache.keys.first);
      }
    }
    return hits;
  }

  Future<List<({String title, String url, String content})>>
  _searchWithProviderUncached(
    http.Client client,
    String query,
    String categories,
    String providerId,
  ) async {
    switch (providerId) {
      case 'searxng':
        return _searchSearxng(client, query, categories);
      case 'tavily':
        return _searchTavily(client, query, categories, tavilyApiKey!);
      case 'ddgs':
        return _searchDDGS(client, query);
      case 'ddg_html':
        return _searchDdgHtml(client, query);
      case 'ddg_lite':
        return _searchDdgLite(client, query);
      case 'ddg_js':
        return _searchDdgJs(client, query);
      case 'wikipedia':
        return _searchWikipedia(client, query);
      case 'wikidata':
        return _searchWikidata(client, query);
      case 'dbpedia':
        return _searchDbpedia(client, query);
      case 'openalex':
        return _searchOpenalex(client, query);
      case 'arxiv':
        return _searchArxiv(client, query);
      case 'brave':
        return _searchBrave(client, query);
      case 'exa':
        return _searchExa(client, query);
      case 'firecrawl':
        return _searchFirecrawl(client, query);
      case 'parallel':
        return _searchParallel(client, query);
      case 'perplexity':
        return _searchPerplexity(client, query);
      case 'keenable':
        return _searchKeenable(client, query);
      case 'xai':
        return _searchXai(client, query);
      case 'openai_codex':
        return _searchOpenaiCodex(client, query);
      case 'nous_portal':
        return _searchNousPortal(client, query);
      case 'brightdata':
        return _searchBrightdata(client, query);
      case 'apify':
        return _searchApify(client, query);
      default:
        throw _SearchFailure(
          'Provider $providerId tidak dikenal',
          fallbackEligible: false,
        );
    }
  }

  /// BrightData SERP API — POST /request dengan zone SERP; hasil organic
  /// Google SERP dalam JSON terstruktur ({'organic': [{title,url,description}]}).
  Future<List<({String title, String url, String content})>> _searchBrightdata(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(brightdataBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'BrightData base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final target = Uri.parse(
      'https://www.google.com/search',
    ).replace(queryParameters: {'q': query, 'num': '$maxResults'}).toString();
    final http.Response res;
    try {
      res = await client
          .post(
            Uri.parse('$brightdataBaseUrl/request'),
            headers: {
              'Authorization': 'Bearer ${brightdataApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'zone': brightdataZone,
              'url': target,
              'format': 'json',
            }),
          )
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw _SearchFailure('BrightData error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'BrightData auth ditolak (HTTP ${res.statusCode}) — periksa token/zone',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'BrightData HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429 || res.statusCode >= 500,
        statusCode: res.statusCode,
      );
    }
    return _hitsFromBrightData(jsonDecode(decodeHttpResponse(res)));
  }

  /// Parser BrightData SERP — dipisah agar testable tanpa HTTP.
  static List<({String title, String url, String content})> _hitsFromBrightData(
    dynamic payload,
  ) {
    final organic = payload is Map ? payload['organic'] : null;
    if (organic is! List) return const [];
    return [
      for (final raw in organic)
        if (raw is Map)
          (
            title: '${raw['title'] ?? ''}'.trim(),
            url: '${raw['url'] ?? raw['link'] ?? ''}'.trim(),
            content: '${raw['description'] ?? raw['content'] ?? ''}'.trim(),
          ),
    ].where((h) => h.title.isNotEmpty && h.url.isNotEmpty).toList();
  }

  /// Apify — actor Google Search Results Scraper via endpoint run-sync;
  /// token dikirim lewat header Authorization (tidak pernah masuk URL).
  /// Blokir sampai run actor selesai (run-sync) — timeout lebih longgar.
  Future<List<({String title, String url, String content})>> _searchApify(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(apifyBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'Apify base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse(
      '$apifyBaseUrl/v2/acts/$apifyActor/run-sync-get-dataset-items',
    );
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${apifyApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'queries': query, 'maxResults': maxResults}),
          )
          .timeout(const Duration(seconds: 40));
    } catch (e) {
      throw _SearchFailure('Apify error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Apify auth ditolak (HTTP ${res.statusCode}) — periksa token/actor',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Apify HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429 || res.statusCode >= 500,
        statusCode: res.statusCode,
      );
    }
    return _hitsFromApify(jsonDecode(decodeHttpResponse(res)));
  }

  /// Parser dataset Apify — dipisah agar testable tanpa HTTP. Mendukung
  /// item dengan `organicResults` maupun `results` (perbedaan versi actor).
  static List<({String title, String url, String content})> _hitsFromApify(
    dynamic payload,
  ) {
    if (payload is! List) return const [];
    final out = <({String title, String url, String content})>[];
    for (final item in payload) {
      if (item is! Map) continue;
      final organic = item['organicResults'] ?? item['results'];
      if (organic is! List) continue;
      for (final raw in organic) {
        if (raw is! Map) continue;
        final title = '${raw['title'] ?? ''}'.trim();
        final url = '${raw['url'] ?? raw['link'] ?? ''}'.trim();
        if (title.isEmpty || url.isEmpty) continue;
        out.add((
          title: title,
          url: url,
          content: '${raw['description'] ?? raw['snippet'] ?? ''}'.trim(),
        ));
      }
    }
    return out;
  }

  Future<List<({String title, String url, String content})>> _searchSearxng(
    http.Client client,
    String query,
    String categories,
  ) async {
    final uri = Uri.parse(searxngBaseUrl).replace(
      path: '/search',
      queryParameters: {'q': query, 'format': 'json', 'categories': categories},
    );
    final http.Response res;
    try {
      res = await client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'agent_dart/0.1',
            },
          )
          .timeout(const Duration(seconds: 18));
    } catch (e) {
      throw _SearchFailure(
        'web_search error: $e\n'
        'Pastikan SearXNG jalan di $searxngBaseUrl dengan format JSON.',
        fallbackEligible: true,
      );
    }
    if (res.statusCode == 403) {
      throw const _SearchFailure(
        'SearXNG menolak format=json. '
        'Aktifkan di settings.yml: search.formats: [html, json]',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'SearXNG HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429 || res.statusCode >= 500,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchTavily(
    http.Client client,
    String query,
    String categories,
    String tavilyKey,
  ) async {
    final tavilyCheck = await _ssrf.checkUrl(tavilyBaseUrl);
    if (tavilyCheck != null) {
      throw _SearchFailure(
        'Tavily base URL ditolak: $tavilyCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse(tavilyBaseUrl).replace(path: '/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $tavilyKey',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'query': query,
              'search_depth': 'basic',
              'max_results': maxResults,
              'topic': categories == 'news' ? 'news' : 'general',
              'include_answer': false,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Tavily error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Tavily auth ditolak (HTTP ${res.statusCode}) — periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Tavily HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429 || res.statusCode >= 500,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchDDGS(
    http.Client client,
    String query,
  ) async {
    // DDGS (DuckDuckGo Search) - no API key required
    // Uses ddgs Python package API endpoint
    final uri = Uri.parse('https://api.duckduckgo.com/');
    final http.Response res;
    try {
      res = await client
          .get(
            uri.replace(
              queryParameters: {
                'q': query,
                'format': 'json',
                'no_redirect': '1',
                'no_html': '1',
              },
            ),
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'agent_dart/0.1',
            },
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('DDGS error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'DDGS HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429 || res.statusCode >= 500,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFromDDGS(json);
  }

  /// DuckDuckGo HTML endpoint (html.duckduckgo.com) — keyless, SERP penuh.
  /// Parsing HTML dengan selector `.result`; URL dibungkus redirect DDG
  /// (`/l/?uddg=<encoded>`) dan dibongkar ke URL aslinya.
  Future<List<({String title, String url, String content})>> _searchDdgHtml(
    http.Client client,
    String query,
  ) async {
    final ddgCheck = await _ssrf.checkUrl('https://html.duckduckgo.com');
    if (ddgCheck != null) {
      throw _SearchFailure(
        'DDG HTML base URL ditolak: $ddgCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse(
      'https://html.duckduckgo.com/html/',
    ).replace(queryParameters: {'q': query});
    final http.Response res;
    try {
      res = await client
          .get(
            uri,
            headers: {
              'Accept': 'text/html',
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            },
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('DDG HTML error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'DDG HTML HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode >= 500 || res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    return _hitsFromDdgHtml(decodeHttpResponse(res));
  }

  /// Parser DDG HTML — dipisah agar testable tanpa HTTP.
  static List<({String title, String url, String content})> _hitsFromDdgHtml(
    String body,
  ) {
    final doc = html_parser.parse(body);
    final hits = <({String title, String url, String content})>[];
    for (final el in doc.querySelectorAll('.result')) {
      final titleEl =
          el.querySelector('a.result__a') ??
          el.querySelector('.result__title a');
      if (titleEl == null) continue;
      final snippetEl = el.querySelector('.result__snippet');
      final title = titleEl.text.trim();
      var url = titleEl.attributes['href'] ?? '';
      // DDG membungkus hasil di redirect internal: //duckduckgo.com/l/?uddg=...
      if (url.contains('/l/') || url.startsWith('//duckduckgo.com')) {
        final absolute = url.startsWith('//') ? 'https:$url' : url;
        final uddg = Uri.tryParse(absolute)?.queryParameters['uddg'];
        if (uddg != null && uddg.isNotEmpty) url = uddg;
      }
      if (title.isEmpty || url.isEmpty) continue;
      hits.add((
        title: title,
        url: url,
        content: (snippetEl?.text ?? '').trim(),
      ));
    }
    return hits;
  }

  /// DuckDuckGo Lite (lite.duckduckgo.com/lite) — keyless, SERP penuh
  /// versi ringan berbasis tabel. Cadangan bila endpoint html utama
  /// berubah/diblok (referensi: engine ddglite SearXNG). 4xx dianggap
  /// endpoint berubah → fallback eligible (tidak seperti provider
  /// ber-API-key di mana 4xx berarti kesalahan konfigurasi).
  Future<List<({String title, String url, String content})>> _searchDdgLite(
    http.Client client,
    String query,
  ) async {
    final liteCheck = await _ssrf.checkUrl('https://lite.duckduckgo.com');
    if (liteCheck != null) {
      throw _SearchFailure(
        'DDG Lite base URL ditolak: $liteCheck',
        fallbackEligible: false,
      );
    }
    final http.Response res;
    try {
      res = await client
          .post(
            Uri.parse('https://lite.duckduckgo.com/lite/'),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              'Accept': 'text/html',
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            },
            body: {'q': query}.entries
                .map(
                  (e) =>
                      '${Uri.encodeQueryComponent(e.key)}='
                      '${Uri.encodeQueryComponent(e.value)}',
                )
                .join('&'),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('DDG Lite error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'DDG Lite HTTP ${res.statusCode}',
        // Endpoint keyless tanpa kontrak: 4xx (termasuk 401/403 bot-block)
        // berarti endpoint berubah/menolak → coba provider berikutnya.
        fallbackEligible: true,
        statusCode: res.statusCode,
      );
    }
    return _hitsFromDdgLite(decodeHttpResponse(res));
  }

  /// Parser DDG Lite — dipisah agar testable tanpa HTTP. Struktur: tabel
  /// baris dengan anchor `a.result-link` (judul + URL) dan sel
  /// `td.result-snippet` (cuplikan) pada baris setelahnya; pasangan
  /// dicocokkan berdasar urutan dokumen.
  static List<({String title, String url, String content})> _hitsFromDdgLite(
    String body,
  ) {
    final doc = html_parser.parse(body);
    final hits = <({String title, String url, String content})>[];

    ({String title, String url})? pending;
    void walk(dom.Element el) {
      for (final child in el.children) {
        if (child.localName == 'a' && child.classes.contains('result-link')) {
          final title = child.text.trim();
          var url = child.attributes['href'] ?? '';
          if (url.contains('/l/') || url.startsWith('//duckduckgo.com')) {
            final absolute = url.startsWith('//') ? 'https:$url' : url;
            final uddg = Uri.tryParse(absolute)?.queryParameters['uddg'];
            if (uddg != null && uddg.isNotEmpty) url = uddg;
          }
          if (title.isNotEmpty && url.isNotEmpty) {
            pending = (title: title, url: url);
          }
        } else if (child.localName == 'td' &&
            child.classes.contains('result-snippet')) {
          final p = pending;
          if (p != null) {
            hits.add((title: p.title, url: p.url, content: child.text.trim()));
            pending = null;
          }
        } else {
          walk(child);
        }
      }
    }

    walk(doc.body ?? doc.documentElement!);
    return hits;
  }

  Future<List<({String title, String url, String content})>> _searchDdgJs(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(ddgJsBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'DDG JS base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final http.Response res;
    try {
      res = await client
          .post(
            Uri.parse('$ddgJsBaseUrl/html/'),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              'Accept': 'application/json, text/html',
              'Referer': 'https://html.duckduckgo.com/',
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            },
            body: {'q': query, 'api': 'd.js', 'o': 'json', 'v': 'l'}.entries
                .map(
                  (e) =>
                      '${Uri.encodeQueryComponent(e.key)}='
                      '${Uri.encodeQueryComponent(e.value)}',
                )
                .join('&'),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('DDG JS error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'DDG JS HTTP ${res.statusCode}',
        fallbackEligible: true,
        statusCode: res.statusCode,
      );
    }
    try {
      final hits = _hitsFromDdgJsJson(jsonDecode(decodeHttpResponse(res)));
      return hits.isNotEmpty ? hits : _hitsFromDdgHtml(decodeHttpResponse(res));
    } on FormatException {
      return _hitsFromDdgHtml(decodeHttpResponse(res));
    }
  }

  static List<({String title, String url, String content})> _hitsFromDdgJsJson(
    dynamic payload,
  ) {
    final raw = payload is Map
        ? payload['results'] ??
              payload['organic_results'] ??
              payload['web_results'] ??
              payload['data']
        : payload;
    if (raw is! List) return const [];
    final hits = <({String title, String url, String content})>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final title = _field(item, ['title', 'name', 'label']);
      var url = _field(item, ['url', 'link', 'uri', 'resource']);
      if (url.contains('/l/') || url.startsWith('//duckduckgo.com')) {
        final absolute = url.startsWith('//') ? 'https:$url' : url;
        url = Uri.tryParse(absolute)?.queryParameters['uddg'] ?? url;
      }
      final content = _field(item, [
        'snippet',
        'description',
        'content',
        'abstract',
        'comment',
      ]);
      if (title.isNotEmpty && url.isNotEmpty) {
        hits.add((title: title, url: url, content: content));
      }
    }
    return hits;
  }

  Future<List<({String title, String url, String content})>> _searchWikidata(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(wikidataBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'Wikidata base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$wikidataBaseUrl/w/api.php').replace(
      queryParameters: {
        'action': 'query',
        'list': 'search',
        'srsearch': query,
        'srlimit': '$maxResults',
        'format': 'json',
        'utf8': '1',
      },
    );
    final http.Response res;
    try {
      res = await client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'agent_dart/0.1',
            },
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Wikidata error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Wikidata HTTP ${res.statusCode}',
        fallbackEligible: true,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    final queryMap = json['query'];
    final search = queryMap is Map ? queryMap['search'] : null;
    if (search is! List) return const [];
    final hits = <({String title, String url, String content})>[];
    for (final item in search) {
      if (item is! Map) continue;
      final title = (item['title'] as String? ?? '').trim();
      if (title.isEmpty) continue;
      hits.add((
        title: title,
        url:
            '$wikidataBaseUrl/wiki/${Uri.encodeComponent(title.replaceAll(' ', '_'))}',
        content: _stripHtml((item['snippet'] as String?) ?? ''),
      ));
    }
    return hits;
  }

  Future<List<({String title, String url, String content})>> _searchDbpedia(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(dbpediaBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'DBpedia base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse(
      '$dbpediaBaseUrl/api/search',
    ).replace(queryParameters: {'query': query, 'format': 'JSON'});
    final http.Response res;
    try {
      res = await client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'agent_dart/0.1',
            },
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('DBpedia error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'DBpedia HTTP ${res.statusCode}',
        fallbackEligible: true,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    final raw =
        json['results'] ?? json['result'] ?? json['docs'] ?? json['data'];
    if (raw is! List) return const [];
    final hits = <({String title, String url, String content})>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final title = _field(item, ['label', 'title', 'name']);
      final url = _field(item, ['uri', 'url', 'resource', 'id']);
      final content = _field(item, [
        'comment',
        'description',
        'abstract',
        'snippet',
      ]);
      if (title.isNotEmpty && url.isNotEmpty) {
        hits.add((title: title, url: url, content: content));
      }
    }
    return hits;
  }

  static String _field(Map raw, List<String> keys) {
    for (final key in keys) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      if (value is List && value.isNotEmpty) {
        final parts = value
            .whereType<String>()
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty);
        if (parts.isNotEmpty) return parts.join(' ');
      }
    }
    return '';
  }

  /// Wikipedia — MediaWiki API resmi (`action=query&list=search`),
  /// keyless dan stabil (bukan scraping). Cuplikan berisi HTML
  /// `<span class="searchmatch">` → di-strip. URL dibangun dari judul.
  Future<List<({String title, String url, String content})>> _searchWikipedia(
    http.Client client,
    String query,
  ) async {
    final host = '$wikipediaLang.wikipedia.org';
    final wikiCheck = await _ssrf.checkUrl('https://$host');
    if (wikiCheck != null) {
      throw _SearchFailure(
        'Wikipedia base URL ditolak: $wikiCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.https(host, '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': query,
      'srlimit': '$maxResults',
      'format': 'json',
      'utf8': '1',
    });
    final http.Response res;
    try {
      res = await client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'agent_dart/0.1',
            },
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Wikipedia error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Wikipedia HTTP ${res.statusCode}',
        // API publik keyless tanpa kontrak auth: 4xx (termasuk 401/403)
        // berarti endpoint menolak/berubah → coba provider berikutnya.
        fallbackEligible: true,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    final search =
        ((json['query'] as Map<String, dynamic>?)?['search'] as List?)
            ?.cast<Map<String, dynamic>>() ??
        const [];
    final hits = <({String title, String url, String content})>[];
    for (final item in search) {
      final title = ((item['title'] as String?) ?? '').trim();
      if (title.isEmpty) continue;
      final url =
          'https://$host/wiki/${Uri.encodeComponent(title.replaceAll(' ', '_'))}';
      hits.add((
        title: title,
        url: url,
        content: _stripHtml((item['snippet'] as String?) ?? ''),
      ));
    }
    return hits;
  }

  /// OpenAlex — API resmi keyless untuk karya ilmiah. Abstrak berbentuk
  /// inverted index {kata: [posisi]} direkonstruksi berdasarkan posisi.
  Future<List<({String title, String url, String content})>> _searchOpenalex(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(openalexBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'OpenAlex base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse(
      '$openalexBaseUrl/works',
    ).replace(queryParameters: {'search': query, 'per_page': '$maxResults'});
    final http.Response res;
    try {
      res = await client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'agent_dart/0.1',
            },
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('OpenAlex error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'OpenAlex HTTP ${res.statusCode}',
        // API publik keyless tanpa kontrak auth: 4xx (termasuk 401/403)
        // berarti endpoint menolak/berubah → coba provider berikutnya.
        fallbackEligible: true,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    final results =
        (json['results'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final hits = <({String title, String url, String content})>[];
    for (final item in results) {
      final title = ((item['display_name'] as String?) ?? '').trim();
      final doi = ((item['doi'] as String?) ?? '').trim();
      final id = ((item['id'] as String?) ?? '').trim();
      if (title.isEmpty || (doi.isEmpty && id.isEmpty)) continue;
      hits.add((
        title: title,
        url: doi.isNotEmpty ? doi : id,
        content: _abstractFromInvertedIndex(item['abstract_inverted_index']),
      ));
    }
    return hits;
  }

  /// Rekonstruksi abstrak OpenAlex dari inverted index: setiap kata
  /// ditempatkan pada posisi yang disebut, lalu dirapikan.
  static String _abstractFromInvertedIndex(Object? raw) {
    if (raw is! Map) return '';
    final positions = <int, String>{};
    raw.forEach((key, value) {
      if (value is! List) return;
      for (final pos in value) {
        final idx = pos is int ? pos : int.tryParse('$pos');
        if (idx != null && idx >= 0) positions[idx] = '$key';
      }
    });
    final sorted = positions.keys.toList()..sort();
    return sorted.map((i) => positions[i]).join(' ');
  }

  /// arXiv — API resmi Atom (keyless). Entry diparse dari XML via parser
  /// HTML: `entry > id/title/summary`. Hanya aktif untuk kategori science.
  Future<List<({String title, String url, String content})>> _searchArxiv(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(arxivBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'arXiv base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$arxivBaseUrl/api/query').replace(
      queryParameters: {
        'search_query': 'all:$query',
        'max_results': '$maxResults',
      },
    );
    final http.Response res;
    try {
      res = await client
          .get(
            uri,
            headers: {
              'Accept': 'application/atom+xml',
              'User-Agent': 'agent_dart/0.1',
            },
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('arXiv error: $e', fallbackEligible: true);
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'arXiv HTTP ${res.statusCode}',
        // API publik keyless tanpa kontrak auth: 4xx (termasuk 401/403)
        // berarti endpoint menolak/berubah → coba provider berikutnya.
        fallbackEligible: true,
        statusCode: res.statusCode,
      );
    }
    return _hitsFromArxiv(decodeHttpResponse(res));
  }

  /// Parser Atom arXiv — dipisah agar testable tanpa HTTP.
  static List<({String title, String url, String content})> _hitsFromArxiv(
    String body,
  ) {
    final doc = html_parser.parse(body);
    final hits = <({String title, String url, String content})>[];
    for (final entry in doc.querySelectorAll('entry')) {
      final title = (entry.querySelector('title')?.text ?? '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final id = (entry.querySelector('id')?.text ?? '').trim();
      final summary = (entry.querySelector('summary')?.text ?? '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (title.isEmpty || id.isEmpty) continue;
      hits.add((title: title, url: id, content: summary));
    }
    return hits;
  }

  Future<List<({String title, String url, String content})>> _searchBrave(
    http.Client client,
    String query,
  ) async {
    // Brave Search API
    final braveCheck = await _ssrf.checkUrl(braveBaseUrl);
    if (braveCheck != null) {
      throw _SearchFailure(
        'Brave base URL ditolak: $braveCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$braveBaseUrl/api/v1/search/web');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${braveApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'count': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Brave error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Brave auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Brave HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchExa(
    http.Client client,
    String query,
  ) async {
    // Exa Search API
    final exaCheck = await _ssrf.checkUrl(exaBaseUrl);
    if (exaCheck != null) {
      throw _SearchFailure(
        'Exa base URL ditolak: $exaCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$exaBaseUrl/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${exaApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'numResults': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Exa error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Exa auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Exa HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchFirecrawl(
    http.Client client,
    String query,
  ) async {
    // Firecrawl Search API
    final firecrawlCheck = await _ssrf.checkUrl(firecrawlBaseUrl);
    if (firecrawlCheck != null) {
      throw _SearchFailure(
        'Firecrawl base URL ditolak: $firecrawlCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$firecrawlBaseUrl/v1/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${firecrawlApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'limit': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Firecrawl error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Firecrawl auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Firecrawl HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchParallel(
    http.Client client,
    String query,
  ) async {
    final check = await _ssrf.checkUrl(parallelBaseUrl);
    if (check != null) {
      throw _SearchFailure(
        'Parallel base URL ditolak: $check',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$parallelBaseUrl/v1/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'x-api-key': parallelApiKey!,
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'objective': query,
              'search_queries': [query],
              'mode': 'fast',
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw _SearchFailure('Parallel error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Parallel auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Parallel HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429 || res.statusCode >= 500,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    final rawResults = json['results'] ?? json['data'];
    if (rawResults is! List<dynamic>) return const [];
    return [
      for (final raw in rawResults)
        if (raw is Map<String, dynamic>)
          (
            title:
                raw['title']?.toString() ??
                raw['name']?.toString() ??
                '(tanpa judul)',
            url: raw['url']?.toString() ?? raw['link']?.toString() ?? '',
            content: raw['excerpts'] is List<dynamic>
                ? (raw['excerpts'] as List<dynamic>).whereType<String>().join(
                    '\n',
                  )
                : raw['excerpts']?.toString() ??
                      raw['content']?.toString() ??
                      raw['snippet']?.toString() ??
                      '',
          ),
    ];
  }

  Future<List<({String title, String url, String content})>> _searchPerplexity(
    http.Client client,
    String query,
  ) async {
    // Perplexity Search API
    final perplexityCheck = await _ssrf.checkUrl(perplexityBaseUrl);
    if (perplexityCheck != null) {
      throw _SearchFailure(
        'Perplexity base URL ditolak: $perplexityCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$perplexityBaseUrl/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${perplexityApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'numResults': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Perplexity error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Perplexity auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Perplexity HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchKeenable(
    http.Client client,
    String query,
  ) async {
    // Keenable Search API
    final keenableCheck = await _ssrf.checkUrl(keenableBaseUrl);
    if (keenableCheck != null) {
      throw _SearchFailure(
        'Keenable base URL ditolak: $keenableCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$keenableBaseUrl/v1/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${keenableApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'limit': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Keenable error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Keenable auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Keenable HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchXai(
    http.Client client,
    String query,
  ) async {
    // xAI (Grok) Search API
    final xaiCheck = await _ssrf.checkUrl(xaiBaseUrl);
    if (xaiCheck != null) {
      throw _SearchFailure(
        'xAI base URL ditolak: $xaiCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$xaiBaseUrl/v1/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${xaiApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'max_results': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('xAI Search error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'xAI auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'xAI HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchOpenaiCodex(
    http.Client client,
    String query,
  ) async {
    // OpenAI Codex Search API
    final codexCheck = await _ssrf.checkUrl(openaiCodexBaseUrl);
    if (codexCheck != null) {
      throw _SearchFailure(
        'OpenAI Codex base URL ditolak: $codexCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$openaiCodexBaseUrl/v1/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${openaiCodexApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'max_results': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('OpenAI Codex error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'OpenAI Codex auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'OpenAI Codex HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  Future<List<({String title, String url, String content})>> _searchNousPortal(
    http.Client client,
    String query,
  ) async {
    // Nous Portal Tool Gateway Search API
    final portalCheck = await _ssrf.checkUrl(nousPortalBaseUrl);
    if (portalCheck != null) {
      throw _SearchFailure(
        'Nous Portal base URL ditolak: $portalCheck',
        fallbackEligible: false,
      );
    }
    final uri = Uri.parse('$nousPortalBaseUrl/v1/search');
    final http.Response res;
    try {
      res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${nousPortalApiKey!}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'query': query, 'limit': maxResults}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw _SearchFailure('Nous Portal error: $e', fallbackEligible: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw _SearchFailure(
        'Nous Portal auth ditolak (HTTP ${res.statusCode}) - periksa API key',
        fallbackEligible: false,
      );
    }
    if (res.statusCode >= 400) {
      throw _SearchFailure(
        'Nous Portal HTTP ${res.statusCode}',
        fallbackEligible: res.statusCode == 429,
        statusCode: res.statusCode,
      );
    }
    final json = jsonDecode(decodeHttpResponse(res)) as Map<String, dynamic>;
    return _hitsFrom(json);
  }

  static List<({String title, String url, String content})> _hitsFrom(
    Map<String, dynamic> json,
  ) {
    final results = json['results'] as List<dynamic>? ?? [];
    final hits = <({String title, String url, String content})>[];
    for (final raw in results) {
      if (raw is! Map<String, dynamic>) continue;
      hits.add((
        title: (raw['title'] as String?) ?? '(tanpa judul)',
        url: (raw['url'] as String?) ?? '',
        content: (raw['content'] as String?) ?? '',
      ));
    }
    return hits;
  }

  static List<({String title, String url, String content})> _hitsFromDDGS(
    Map<String, dynamic> json,
  ) {
    // DDGS (DuckDuckGo) API response format
    // Results are in 'RelatedTopics' array
    final results = json['RelatedTopics'] as List<dynamic>? ?? [];
    final hits = <({String title, String url, String content})>[];
    for (final raw in results) {
      if (raw is! Map<String, dynamic>) continue;
      final title =
          (raw['Text'] as String?) ??
          (raw['Name'] as String?) ??
          '(tanpa judul)';
      // Handle nested Icon.URL safely
      final icon = raw['Icon'] as Map<String, dynamic>?;
      final iconUrl = icon?['URL'] as String?;
      final url = (raw['FirstURL'] as String?) ?? iconUrl ?? '';
      final content = (raw['Text'] as String?) ?? '';
      if (url.isNotEmpty) {
        hits.add((title: title, url: url, content: content));
      }
    }
    return hits;
  }

  static String _stripHtml(String html) {
    final s = html
        .replaceAll(
          RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'&nbsp;'), ' ')
        .replaceAll(RegExp(r'&amp;'), '&')
        .replaceAll(RegExp(r'&lt;'), '<')
        .replaceAll(RegExp(r'&gt;'), '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return s;
  }

  /// Fase 1 — ekstraksi konten utama ala trafilatura (sederhana): buang
  /// elemen boilerplate (script/style/nav/header/footer/aside/form), lalu
  /// pakai teks `<article>`/`<main>`/`[role=main]` bila cukup besar; jika
  /// tidak, seluruh body tanpa boilerplate. Mengurangi noise navigasi pada
  /// isi halaman yang dikonsumsi model (hemat token, ref: ACL 2021).
  static String _extractMainText(String html) {
    try {
      final doc = html_parser.parse(html);
      final body = doc.body;
      if (body == null) return _stripHtml(html);
      for (final sel in [
        'script',
        'style',
        'nav',
        'header',
        'footer',
        'aside',
        'form',
        'noscript',
        'iframe',
        'svg',
      ]) {
        doc.querySelectorAll(sel).forEach((el) => el.remove());
      }
      String? mainText;
      final candidates = <dom.Element>[
        ...doc.querySelectorAll('article'),
        ...doc.querySelectorAll('main'),
        ...doc.querySelectorAll('[role=main]'),
      ]..sort((a, b) => b.text.length.compareTo(a.text.length));
      final bodyTextLen = body.text.trim().length;
      if (candidates.isNotEmpty && bodyTextLen > 0) {
        final best = candidates.first;
        if (best.text.trim().length >= bodyTextLen * 0.4) {
          mainText = best.text;
        }
      }
      return _stripHtml(mainText ?? body.innerHtml);
    } on Object {
      // best-effort — parsing gagal jatuh ke strip HTML biasa
      return _stripHtml(html);
    }
  }

  /// Fase 1 — SimHash 64-bit sederhana: token huruf/angka, hash FNV-1a
  /// per token, akumulasi bobot ±1 per bit (ref: Manku et al., WWW 2007).
  static int _simhash(String text) {
    final tokens = RegExp(
      r'[a-z0-9]+',
    ).allMatches(text.toLowerCase()).map((m) => m.group(0)!).toList();
    final bits = List<int>.filled(64, 0);
    for (final t in tokens) {
      var h = 0xcbf29ce484222325;
      for (final code in t.codeUnits) {
        h ^= code;
        h = (h * 0x100000001b3) & 0x7fffffffffffffff;
      }
      for (var b = 0; b < 64; b++) {
        bits[b] += ((h >> b) & 1) == 1 ? 1 : -1;
      }
    }
    var out = 0;
    for (var b = 0; b < 64; b++) {
      if (bits[b] > 0) out |= 1 << b;
    }
    return out;
  }

  static int _hamming64(int a, int b) {
    var x = a ^ b;
    var count = 0;
    while (x != 0) {
      x &= x - 1;
      count++;
    }
    return count;
  }

  /// Ambang Hamming untuk near-duplicate cuplikan hasil SERP.
  static const int _nearDupHamming = 3;
}

/// Kegagalan satu mesin pencarian; [fallbackEligible] menandai kegagalan
/// level transport di mana mencoba mesin lain masuk akal.
class _SearchFailure implements Exception {
  const _SearchFailure(
    this.message, {
    required this.fallbackEligible,
    this.statusCode,
  });

  final String message;
  final bool fallbackEligible;

  /// HTTP status yang memicu failure (null untuk error jaringan/parsing).
  /// 429 dipakai `_acquireHits` untuk backoff per-provider (R4).
  final int? statusCode;
}
