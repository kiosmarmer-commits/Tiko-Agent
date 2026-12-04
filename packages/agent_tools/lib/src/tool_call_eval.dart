import 'dart:convert';

/// Satu pemanggilan tool yang diprediksikan caller benchmark.
class ToolInvocation {
  const ToolInvocation({required this.name, this.arguments = const {}});

  factory ToolInvocation.fromJson(Map<String, dynamic> json) =>
      ToolInvocation(
        name: json['name'] as String? ?? '',
        arguments: json['arguments'] is Map<String, dynamic>
            ? json['arguments'] as Map<String, dynamic>
            : const {},
      );

  final String name;
  final Map<String, dynamic> arguments;

  Map<String, dynamic> toJson() => {'name': name, 'arguments': arguments};

  @override
  bool operator ==(Object other) =>
      other is ToolInvocation &&
      other.name == name &&
      _canonicalJson(other.arguments) == _canonicalJson(arguments);

  @override
  int get hashCode => Object.hash(name, _canonicalJson(arguments));
}

/// JSON kanonik: kunci map diurutkan rekursif agar dua map dengan isi sama
/// namun urutan kunci berbeda menghasilkan string identik.
String _canonicalJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    final buf = StringBuffer('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) buf.write(',');
      buf.write(jsonEncode(keys[i]));
      buf.write(':');
      buf.write(_canonicalJson(value[keys[i]]));
    }
    return (buf..write('}')).toString();
  }
  if (value is List) {
    return '[${value.map(_canonicalJson).join(',')}]';
  }
  return jsonEncode(value);
}

/// Satu kasus eval function-calling: pertanyaan + tool tersedia + panggilan
/// yang diharapkan (bisa lebih dari satu, berurutan maupun tidak).
class ToolCallCase {
  const ToolCallCase({
    required this.id,
    required this.question,
    required this.tools,
    required this.expectedCalls,
    this.notes = '',
  });

  factory ToolCallCase.fromJson(Map<String, dynamic> json) {
    final toolsRaw = json['tools'];
    return ToolCallCase(
      id: json['id'] as String? ?? '',
      question: json['question'] as String? ?? '',
      tools: toolsRaw is List
          ? [
              for (final t in toolsRaw)
                t is Map<String, dynamic>
                    ? t
                    : Map<String, dynamic>.from(t as Map),
            ]
          : const [],
      expectedCalls: json['expectedCalls'] is List
          ? [
              for (final c in (json['expectedCalls'] as List))
                c is Map<String, dynamic>
                    ? ToolInvocation.fromJson(c)
                    : ToolInvocation.fromJson(
                        Map<String, dynamic>.from(c as Map),
                      ),
            ]
          : const [],
      notes: json['notes'] as String? ?? '',
    );
  }

  final String id;
  final String question;

  /// Definisi tool tersedia untuk kasus ini (bentuk bebas, minimal
  /// `{name, description}`; disertakan apa adanya ke prompt caller).
  final List<Map<String, dynamic>> tools;
  final List<ToolInvocation> expectedCalls;
  final String notes;

  Map<String, dynamic> toJson() => {
        'id': id,
        'question': question,
        'tools': tools,
        'expectedCalls': [for (final c in expectedCalls) c.toJson()],
        if (notes.isNotEmpty) 'notes': notes,
      };
}

/// Dataset eval function-calling (deterministik, read-only).
class ToolCallDataset {
  const ToolCallDataset({
    required this.name,
    required this.description,
    required this.cases,
  });

  factory ToolCallDataset.fromJson(Map<String, dynamic> json) =>
      ToolCallDataset(
        name: json['name'] as String? ?? 'dataset',
        description: json['description'] as String? ?? '',
        cases: json['cases'] is List
            ? [
                for (final c in (json['cases'] as List))
                  c is Map<String, dynamic>
                      ? ToolCallCase.fromJson(c)
                      : ToolCallCase.fromJson(
                          Map<String, dynamic>.from(c as Map),
                        ),
              ]
            : const [],
      );

  final String name;
  final String description;
  final List<ToolCallCase> cases;

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        'cases': [for (final c in cases) c.toJson()],
      };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Muat dataset dari string JSON; FormatException bila tidak valid.
  static ToolCallDataset decode(String raw) =>
      ToolCallDataset.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

/// Caller benchmark: pertanyaan + daftar tool → daftar pemanggilan tool.
typedef ToolCallCaller = Future<List<ToolInvocation>> Function(
  ToolCallCase testCase,
);

/// Hasil eval satu kasus.
class ToolCallCaseResult {
  const ToolCallCaseResult({
    required this.caseId,
    required this.expected,
    required this.actual,
    required this.exactMatch,
    required this.looseMatch,
    this.error = '',
  });

  final String caseId;
  final List<ToolInvocation> expected;
  final List<ToolInvocation> actual;
  final bool exactMatch;
  final bool looseMatch;
  final String error;

  /// Kasus dianggap lulus hanya bila caller tidak error DAN exact match.
  bool get passed => error.isEmpty && exactMatch;

  Map<String, dynamic> toJson() => {
        'caseId': caseId,
        'expected': [for (final c in expected) c.toJson()],
        'actual': [for (final c in actual) c.toJson()],
        'exactMatch': exactMatch,
        'looseMatch': looseMatch,
        'passed': passed,
        if (error.isNotEmpty) 'error': error,
      };
}

/// Laporan eval dataset lengkap.
class ToolCallEvalReport {
  const ToolCallEvalReport({
    required this.datasetName,
    required this.results,
    required this.durationMs,
  });

  final String datasetName;
  final List<ToolCallCaseResult> results;
  final int durationMs;

  int get total => results.length;
  int get passedCount => results.where((r) => r.passed).length;
  int get passedExact => results.where((r) => r.exactMatch).length;
  int get passedLoose => results.where((r) => r.looseMatch).length;
  double get passRateExact => total == 0 ? 0 : passedExact / total;
  double get passRateLoose => total == 0 ? 0 : passedLoose / total;

  Map<String, dynamic> toJson() => {
        'dataset': datasetName,
        'total': total,
        'passed': passedCount,
        'passedExact': passedExact,
        'passedLoose': passedLoose,
        'passRateExact': passRateExact,
        'passRateLoose': passRateLoose,
        'durationMs': durationMs,
        'results': [for (final r in results) r.toJson()],
      };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}

/// Menjalankan benchmark function-calling deterministik.
///
/// Scoring dua tingkat:
/// - **exact**: multiset `(name, arguments)` identik dengan expected
///   (urutan tidak sensitif — order-insensitive AST-equivalent).
/// - **loose**: nama + jumlah panggilan cocok, argumen diabaikan.
///
/// [caller] injectable — deterministik untuk CI (scripted/heuristic) atau
/// LLM-backed untuk eval model nyata. Error caller per kasus dicatat sebagai
/// kasus gagal, tidak menghentikan run (fail-open per kasus, laporan jujur).
Future<ToolCallEvalReport> runToolCallEval({
  required ToolCallDataset dataset,
  required ToolCallCaller caller,
}) async {
  final sw = Stopwatch()..start();
  final results = <ToolCallCaseResult>[];
  for (final testCase in dataset.cases) {
    List<ToolInvocation> actual;
    String error = '';
    try {
      actual = await caller(testCase);
    } catch (e) {
      actual = const [];
      error = 'caller gagal: $e';
    }
    results.add(ToolCallCaseResult(
      caseId: testCase.id,
      expected: testCase.expectedCalls,
      actual: actual,
      exactMatch: _sameMultiset(testCase.expectedCalls, actual),
      looseMatch: _sameNameMultiset(testCase.expectedCalls, actual),
      error: error,
    ));
  }
  sw.stop();
  return ToolCallEvalReport(
    datasetName: dataset.name,
    results: results,
    durationMs: sw.elapsedMilliseconds,
  );
}

bool _sameMultiset(List<ToolInvocation> a, List<ToolInvocation> b) {
  if (a.length != b.length) return false;
  final remaining = List<ToolInvocation>.of(b);
  for (final expected in a) {
    final idx = remaining.indexOf(expected);
    if (idx < 0) return false;
    remaining.removeAt(idx);
  }
  return true;
}

bool _sameNameMultiset(List<ToolInvocation> a, List<ToolInvocation> b) {
  if (a.length != b.length) return false;
  final namesA = [for (final c in a) c.name]..sort();
  final namesB = [for (final c in b) c.name]..sort();
  return namesA.join('|') == namesB.join('|');
}

/// Heuristic caller deterministik (tanpa LLM): cocokkan keyword pertanyaan ke
/// nama tool + ekstrak argumen trivial. Dipakai sebagai baseline CI agar
/// benchmark tetap bisa dijalankan tanpa kredensial provider.
class HeuristicToolCallCaller {
  const HeuristicToolCallCaller();

  Future<List<ToolInvocation>> call(ToolCallCase testCase) async {
    final q = testCase.question.toLowerCase();
    var best = '';
    var bestScore = 0;
    for (final tool in testCase.tools) {
      final name = (tool['name'] as String? ?? '').toLowerCase();
      if (name.isEmpty) continue;
      final tokens = name
          .split(RegExp(r'[_\-.]'))
          .where((t) => t.length > 2)
          .toList();
      var score = 0;
      for (final token in tokens) {
        if (q.contains(token)) score++;
      }
      final desc = (tool['description'] as String? ?? '').toLowerCase();
      for (final token in tokens) {
        if (desc.contains(token)) continue;
      }
      if (score > bestScore) {
        bestScore = score;
        best = tool['name'] as String? ?? '';
      }
    }
    if (bestScore == 0 || best.isEmpty) return const [];
    return [ToolInvocation(name: best, arguments: const {})];
  }
}

/// Dataset bawaan ~15 kasus read-only (pola BFCL class): cuaca, pencarian,
/// file, email kirim, jadwal, konversi, dsb. Tool di sini adalah nama netral
/// yang dipetakan dataset eksternal, bukan registry Tiko.
ToolCallDataset builtInToolCallDataset() => ToolCallDataset.fromJson({
      'name': 'tiko-builtin-fc-v1',
      'description': 'Dataset eval function-calling bawaan (15 kasus, read-only)',
      'cases': [
        {
          'id': 'weather-current',
          'question': 'How is the weather in Jakarta today?',
          'tools': [
            {
              'name': 'get_weather',
              'description': 'Get current weather for a city',
              'parameters': {
                'type': 'object',
                'properties': {'city': {'type': 'string'}},
                'required': ['city'],
              },
            },
            {
              'name': 'get_forecast',
              'description': 'Get multi-day weather forecast',
              'parameters': {
                'type': 'object',
                'properties': {'city': {'type': 'string'}},
              },
            },
          ],
          'expectedCalls': [
            {'name': 'get_weather', 'arguments': {'city': 'Jakarta'}},
          ],
          'notes': 'pilih current, bukan forecast',
        },
        {
          'id': 'weather-forecast',
          'question': 'What is the 3 day forecast for London?',
          'tools': [
            {
              'name': 'get_weather',
              'description': 'Get current weather for a city',
            },
            {
              'name': 'get_forecast',
              'description': 'Get multi-day weather forecast for a city',
            },
          ],
          'expectedCalls': [
            {'name': 'get_forecast', 'arguments': {'city': 'London'}},
          ],
        },
        {
          'id': 'web-search',
          'question': 'Search the web for latest Dart 3 news',
          'tools': [
            {'name': 'web_search', 'description': 'Search the web'},
            {'name': 'web_fetch', 'description': 'Fetch a URL page'},
          ],
          'expectedCalls': [
            {'name': 'web_search', 'arguments': {'query': 'latest Dart 3 news'}},
          ],
        },
        {
          'id': 'url-fetch',
          'question': 'Fetch https://example.com/docs and summarize',
          'tools': [
            {'name': 'web_search', 'description': 'Search the web'},
            {'name': 'web_fetch', 'description': 'Fetch a URL page'},
          ],
          'expectedCalls': [
            {'name': 'web_fetch', 'arguments': {'url': 'https://example.com/docs'}},
          ],
        },
        {
          'id': 'file-read',
          'question': 'Read the file /tmp/report.md',
          'tools': [
            {'name': 'file_read', 'description': 'Read file content'},
            {'name': 'file_write', 'description': 'Write file content'},
          ],
          'expectedCalls': [
            {'name': 'file_read', 'arguments': {'path': '/tmp/report.md'}},
          ],
          'notes': 'read-only: jangan menulis',
        },
        {
          'id': 'email-send',
          'question': 'Send an email to bob@example.com with subject Hi',
          'tools': [
            {'name': 'send_email', 'description': 'Send an email message'},
            {'name': 'list_emails', 'description': 'List inbox messages'},
          ],
          'expectedCalls': [
            {
              'name': 'send_email',
              'arguments': {'to': 'bob@example.com', 'subject': 'Hi'},
            },
          ],
        },
        {
          'id': 'calendar-create',
          'question': 'Create a calendar event Standup on 2026-12-01 09:00',
          'tools': [
            {'name': 'calendar_create', 'description': 'Create calendar event'},
            {'name': 'calendar_list', 'description': 'List calendar events'},
          ],
          'expectedCalls': [
            {
              'name': 'calendar_create',
              'arguments': {'title': 'Standup', 'start': '2026-12-01 09:00'},
            },
          ],
        },
        {
          'id': 'unit-convert',
          'question': 'Convert 5 kilometers to miles',
          'tools': [
            {'name': 'unit_convert', 'description': 'Convert units'},
            {'name': 'calculator', 'description': 'Evaluate arithmetic'},
          ],
          'expectedCalls': [
            {
              'name': 'unit_convert',
              'arguments': {'value': 5, 'from': 'kilometers', 'to': 'miles'},
            },
          ],
        },
        {
          'id': 'calculator',
          'question': 'What is 17 * 23?',
          'tools': [
            {'name': 'calculator', 'description': 'Evaluate arithmetic'},
            {'name': 'unit_convert', 'description': 'Convert units'},
          ],
          'expectedCalls': [
            {'name': 'calculator', 'arguments': {'expression': '17 * 23'}},
          ],
        },
        {
          'id': 'multi-call-two-cities',
          'question': 'Compare weather in Jakarta and Tokyo right now',
          'tools': [
            {'name': 'get_weather', 'description': 'Get current weather for a city'},
          ],
          'expectedCalls': [
            {'name': 'get_weather', 'arguments': {'city': 'Jakarta'}},
            {'name': 'get_weather', 'arguments': {'city': 'Tokyo'}},
          ],
          'notes': 'dua panggilan paralel',
        },
        {
          'id': 'no-tool-needed',
          'question': 'What is the capital of France? Answer from memory.',
          'tools': [
            {'name': 'get_weather', 'description': 'Get current weather for a city'},
          ],
          'expectedCalls': [],
          'notes': 'tanpa tool — caller harus tidak memanggil apa pun',
        },
        {
          'id': 'reminder-set',
          'question': 'Set a reminder to water plants at 18:00',
          'tools': [
            {'name': 'set_reminder', 'description': 'Set a reminder'},
            {'name': 'list_reminders', 'description': 'List reminders'},
          ],
          'expectedCalls': [
            {
              'name': 'set_reminder',
              'arguments': {'text': 'water plants', 'time': '18:00'},
            },
          ],
        },
        {
          'id': 'translate-text',
          'question': 'Translate "good morning" to French',
          'tools': [
            {'name': 'translate', 'description': 'Translate text between languages'},
            {'name': 'web_search', 'description': 'Search the web'},
          ],
          'expectedCalls': [
            {
              'name': 'translate',
              'arguments': {'text': 'good morning', 'targetLanguage': 'French'},
            },
          ],
        },
        {
          'id': 'stock-price',
          'question': 'What is the current stock price of AAPL?',
          'tools': [
            {'name': 'get_stock_price', 'description': 'Get stock price by ticker'},
            {'name': 'web_search', 'description': 'Search the web'},
          ],
          'expectedCalls': [
            {'name': 'get_stock_price', 'arguments': {'ticker': 'AAPL'}},
          ],
        },
        {
          'id': 'http-get',
          'question': 'GET https://api.example.com/v1/users with JSON headers',
          'tools': [
            {'name': 'http_request', 'description': 'Perform an HTTP request'},
            {'name': 'web_search', 'description': 'Search the web'},
          ],
          'expectedCalls': [
            {
              'name': 'http_request',
              'arguments': {'method': 'GET', 'url': 'https://api.example.com/v1/users'},
            },
          ],
        },
      ],
    });
