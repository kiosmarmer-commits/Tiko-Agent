import 'dart:typed_data';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;

import 'bedrock_eventstream.dart';

/// AWS Bedrock Converse adapter (Hermes-parity `bedrock` provider).
///
/// Requests are signed with AWS Signature V4 (pure Dart via package:crypto)
/// against `https://bedrock-runtime.{region}.amazonaws.com/model/{modelId}/
/// converse`. Streaming (`converse-stream`) mem-parse framing eventstream
/// biner AWS (prelude+headers+payload+crc32, lihat `bedrock_eventstream.dart`);
/// tool calling uses the Converse
/// `toolUse`/`toolResult` content blocks; reasoning (Claude thinking)
/// dikirim via `additionalModelRequestFields.thinking` + temperature 1
/// + max_tokens >= budget + 4096 (pola resmi Converse untuk parameter
/// native provider).
class BedrockProvider implements LlmProvider {
  BedrockProvider({
    required this.id,
    required this.region,
    required this.model,
    required this.accessKeyId,
    required this.secretAccessKey,
    this.sessionToken,
    this.endpoint,
    this.httpClient,
    this.requestTimeout,
    this.thinkingEnabled = false,
    Capabilities? capabilities,
  }) : capabilities =
           capabilities ??
           const Capabilities(
             toolCalling: true,
             streaming: true,
             maxContext: 200000,
           );

  @override
  final String id;
  final String region;
  final String model;
  final String accessKeyId;
  final String secretAccessKey;

  /// Optional temporary credentials (STS) token.
  final String? sessionToken;

  /// Override for tests / VPC endpoints; default derives from [region].
  final String? endpoint;
  final http.Client? httpClient;
  final Duration? requestTimeout;

  /// Kirim extended thinking legacy (`additionalModelRequestFields.thinking`
  /// + budget) bila reasoning effort eksplisit. Default false: jalur budget
  /// manual sudah deprecated di Claude 4.7+ (HTTP 400). Nyalakan lewat config
  /// provider `thinking_enabled: true` hanya untuk model yang mendukungnya.
  final bool thinkingEnabled;

  @override
  final Capabilities capabilities;

  @override
  Future<List<double>> embed(String text) async => const [];

  Uri get converseUri {
    final host = endpoint ?? 'bedrock-runtime.$region.amazonaws.com';
    final encoded = Uri.encodeComponent(model);
    return Uri.parse('https://$host/model/$encoded/converse');
  }

  Uri get converseStreamUri {
    final host = endpoint ?? 'bedrock-runtime.$region.amazonaws.com';
    final encoded = Uri.encodeComponent(model);
    return Uri.parse('https://$host/model/$encoded/converse-stream');
  }

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final body = _buildBody(req);
    if (req.stream && capabilities.streaming) {
      yield* _chatStream(body);
      return;
    }
    final client = httpClient ?? http.Client();
    try {
      final response = await client
          .post(
            converseUri,
            headers: _signedHeaders(body),
            body: jsonEncode(body),
          )
          .timeout(requestTimeout ?? const Duration(hours: 1));
      if (response.statusCode >= 400) {
        yield LlmError(
          'HTTP ${response.statusCode}: ${decodeHttpResponseText(response.bodyBytes, response.headers)}',
          code: '${response.statusCode}',
        );
        return;
      }
      yield* _parseConverse(jsonDecode(decodeHttpResponseText(response.bodyBytes, response.headers)) as Map<String, dynamic>);
    } catch (e) {
      yield LlmError(e.toString());
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Streaming via `converse-stream`: respons eventstream biner di-decode
  /// frame-per-frame (crc32 diverifikasi). Delta teks diteruskan langsung;
  /// toolUse di-buffer per contentBlockIndex (input JSON datang fragmen) dan
  /// dipancarkan sebagai `LlmToolCall` saat contentBlockStop/messageStop.
  Stream<LlmEvent> _chatStream(Map<String, dynamic> body) async* {
    final client = httpClient ?? http.Client();
    try {
      final request = http.Request('POST', converseStreamUri)
        ..headers.addAll(_signedHeaders(body, uri: converseStreamUri))
        ..body = jsonEncode(body);
      final response = await client
          .send(request)
          .timeout(requestTimeout ?? const Duration(hours: 1));
      if (response.statusCode >= 400) {
        final errBody = await response.stream.bytesToString();
        yield LlmError(
          'HTTP ${response.statusCode}: $errBody',
          code: '${response.statusCode}',
        );
        return;
      }
      yield* _consumeEventStream(response.stream);
    } catch (e) {
      yield LlmError(e.toString());
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Endpoint `invoke-with-response-stream` (API asli Bedrock Runtime;
  /// payload bukan Converse melainkan format tiap model family).
  Uri get invokeStreamUri {
    final host = endpoint ?? 'bedrock-runtime.$region.amazonaws.com';
    final encoded = Uri.encodeComponent(model);
    return Uri.parse(
      'https://$host/model/$encoded/invoke-with-response-stream',
    );
  }

  /// Streaming `invoke-with-response-stream`: framing eventstream biner sama
  /// dengan converse-stream, tapi payload per event dibungkus `bytes`
  /// (base64) dan teks diekstrak dari bentuk tiap model family (`completion`
  /// Claude/Llama, `delta.text` Titan Text, `outputs[i].text` Titan lama,
  /// `output.text` Nova). Usage dari header payload
  /// `amazon-bedrock-invocationMetrics`. Stream tanpa frame stop eksplisit
  /// — selesai saat socket ditutup (finishReason `stop`).
  Stream<LlmEvent> invokeStream(Map<String, dynamic> invokeBody) async* {
    final client = httpClient ?? http.Client();
    try {
      final request = http.Request('POST', invokeStreamUri)
        ..headers.addAll(_signedHeaders(invokeBody, uri: invokeStreamUri))
        ..body = jsonEncode(invokeBody);
      final response = await client
          .send(request)
          .timeout(requestTimeout ?? const Duration(hours: 1));
      if (response.statusCode >= 400) {
        final errBody = await response.stream.bytesToString();
        yield LlmError(
          'HTTP ${response.statusCode}: $errBody',
          code: '${response.statusCode}',
        );
        return;
      }
      yield* _consumeInvokeStream(response.stream);
    } catch (e) {
      yield LlmError(e.toString());
    } finally {
      if (httpClient == null) client.close();
    }
  }

  Stream<LlmEvent> _consumeInvokeStream(Stream<List<int>> bytes) async* {
    await for (final ev in decodeBedrockEventStream(bytes)) {
      final error = ev['error'] as String?;
      if (error != null) {
        yield LlmError(error);
        return;
      }
      if (ev[':message-type'] == 'exception') {
        final type = ev[':exception-type'] as String? ?? ev[':event-type'];
        final payload = ev['payload'] as Map<String, dynamic>;
        yield LlmError(
          'Bedrock exception $type: ${payload['message'] ?? payload}',
        );
        return;
      }
      if (ev[':event-type'] != 'chunk') continue;
      final payload = ev['payload'] as Map<String, dynamic>;
      final b64 = payload['bytes'] as String?;
      if (b64 == null) continue;
      Map<String, dynamic> chunk;
      try {
        final decoded = jsonDecode(utf8.decode(base64Decode(b64)));
        chunk = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      } catch (e) {
        yield LlmError('eventstream: payload chunk tidak valid: $e');
        return;
      }
      final metrics =
          payload['amazon-bedrock-invocationMetrics'] as Map<String, dynamic>?;
      if (metrics != null) {
        yield LlmUsage(
          TokenUsage(
            prompt: (metrics['inputTokenCount'] as num?)?.toInt() ?? 0,
            completion: (metrics['outputTokenCount'] as num?)?.toInt() ?? 0,
            total:
                ((metrics['inputTokenCount'] as num?)?.toInt() ?? 0) +
                ((metrics['outputTokenCount'] as num?)?.toInt() ?? 0),
          ),
        );
      }
      final text = _invokeChunkText(chunk);
      if (text != null && text.isNotEmpty) yield LlmTextDelta(text);
    }
    yield LlmDone(finishReason: 'stop');
  }

  /// Ekstraksi teks delta dari bentuk payload per model family
  /// (dokumentasi InvokeModelWithResponseStream AWS).
  String? _invokeChunkText(Map<String, dynamic> chunk) {
    final completion = chunk['completion'];
    if (completion is String) return completion;
    final deltaText = (chunk['delta'] as Map<String, dynamic>?)?['text'];
    if (deltaText is String) return deltaText;
    final output = chunk['output'] as Map<String, dynamic>?;
    final outputText = output?['text'];
    if (outputText is String) return outputText;
    final outputs = chunk['outputs'] as List<dynamic>?;
    if (outputs != null && outputs.isNotEmpty) {
      final first = outputs.first as Map<String, dynamic>?;
      final t = first?['text'];
      if (t is String) return t;
    }
    return null;
  }

  Stream<LlmEvent> _consumeEventStream(Stream<List<int>> bytes) async* {
    String? stopReason;
    TokenUsage? usage;
    final tools = <int, ({String id, String name, StringBuffer json})>{};
    await for (final ev in decodeBedrockEventStream(bytes)) {
      final error = ev['error'] as String?;
      if (error != null) {
        yield LlmError(error);
        return;
      }
      if (ev[':message-type'] == 'exception') {
        final type = ev[':exception-type'] as String? ?? ev[':event-type'];
        final payload = ev['payload'] as Map<String, dynamic>;
        yield LlmError(
          'Bedrock exception $type: ${payload['message'] ?? payload}',
        );
        return;
      }
      final type = ev[':event-type'] as String?;
      final payload = ev['payload'] as Map<String, dynamic>;
      switch (type) {
        case 'contentBlockStart':
          final index = (payload['contentBlockIndex'] as num?)?.toInt() ?? 0;
          final toolUse =
              (payload['start'] as Map<String, dynamic>?)?['toolUse']
                  as Map<String, dynamic>?;
          if (toolUse != null) {
            tools[index] = (
              id: toolUse['toolUseId'] as String? ?? '',
              name: toolUse['name'] as String? ?? '',
              json: StringBuffer(),
            );
          }
        case 'contentBlockDelta':
          final index = (payload['contentBlockIndex'] as num?)?.toInt() ?? 0;
          final delta = payload['delta'] as Map<String, dynamic>?;
          final text = delta?['text'] as String?;
          if (text != null && text.isNotEmpty) yield LlmTextDelta(text);
          final input = delta?['toolUse']?['input'];
          if (input is String) {
            tools[index]?.json.write(input);
          }
        case 'messageDelta':
          final delta = payload['delta'] as Map<String, dynamic>?;
          final reason = delta?['stopReason'] as String?;
          if (reason != null) stopReason = reason;
          final u = payload['usage'] as Map<String, dynamic>?;
          if (u != null) {
            usage = TokenUsage(
              prompt: (u['inputTokens'] as num?)?.toInt() ?? 0,
              completion: (u['outputTokens'] as num?)?.toInt() ?? 0,
              total: (u['totalTokens'] as num?)?.toInt() ?? 0,
            );
          }
        case 'messageStop':
          for (final t in tools.values) {
            Map<String, dynamic> args;
            try {
              final decoded = t.json.isEmpty
                  ? <String, dynamic>{}
                  : jsonDecode(t.json.toString());
              args = decoded is Map<String, dynamic>
                  ? decoded
                  : <String, dynamic>{};
            } catch (e) {
              yield LlmError(
                'eventstream: argumen tool "${t.name}" JSON tidak valid: $e',
              );
              return;
            }
            yield LlmToolCall(ToolCall(id: t.id, name: t.name, args: args));
          }
          if (usage != null) yield LlmUsage(usage);
          yield LlmDone(
            finishReason:
                stopReason ?? (payload['reason'] as String?) ?? 'stop',
          );
          return;
      }
    }
    // messageStop tidak pernah datang (stream putus) — jujur sebagai error,
    // jangan deadlock turn.
    yield LlmError('eventstream: messageStop tidak diterima (stream putus)');
  }

  Map<String, dynamic> _buildBody(ChatRequest req) {
    // Reasoning Claude di Bedrock lewat parameter native provider pada
    // Converse (`additionalModelRequestFields`): budget dari effort canonical
    // (`none` → field off wire, sama seperti adapter Anthropic langsung).
    final budget = thinkingEnabled
        ? anthropicThinkingBudgetFor(req.reasoningEffort)
        : null;
    String? system;
    final messages = <Map<String, dynamic>>[];
    for (final m in req.messages) {
      if (m.role == 'system') {
        system = (system == null) ? m.content : '$system\n${m.content}';
        continue;
      }
      if (m.role == 'assistant' &&
          m.toolCalls != null &&
          m.toolCalls!.isNotEmpty) {
        messages.add({
          'role': 'assistant',
          'content': [
            // Teks assistant sebelum tool call ikut dikirim — Converse
            // menerima campuran blok text + toolUse; membuangnya
            // menghilangkan konteks penalaran dari riwayat (paritas dengan
            // adapter Anthropic).
            if (m.content.isNotEmpty) {'text': m.content},
            for (final c in m.toolCalls!)
              {
                'toolUse': {'toolUseId': c.id, 'name': c.name, 'input': c.args},
              },
          ],
        });
        continue;
      }
      if (m.role == 'tool') {
        messages.add({
          'role': 'user',
          'content': [
            {
              'toolResult': {
                'toolUseId': m.toolCallId ?? '',
                'content': [
                  {'text': m.content},
                ],
              },
            },
          ],
        });
        continue;
      }
      messages.add({
        'role': m.role == 'assistant' ? 'assistant' : 'user',
        'content': [
          {'text': m.content},
        ],
      });
    }
    final baseMaxTokens = req.maxTokens ?? 4096;
    final effectiveMaxTokens = budget == null
        ? baseMaxTokens
        : (baseMaxTokens > budget + 4096 ? baseMaxTokens : budget + 4096);
    final toolChoice = (req.toolChoice == null || req.tools.isEmpty)
        ? null
        : _bedrockToolChoice(req.toolChoice!);
    return {
      if (system != null)
        'system': [
          {'text': system},
        ],
      'messages': messages,
      if (req.maxTokens != null || req.temperature != null || budget != null)
        'inferenceConfig': {
          if (req.maxTokens != null || budget != null)
            'maxTokens': effectiveMaxTokens,
          if (budget != null)
            'temperature': 1
          else if (req.temperature != null)
            'temperature': req.temperature,
        },
      if (budget != null)
        'additionalModelRequestFields': {
          'thinking': {'type': 'enabled', 'budget_tokens': budget},
        },
      if (req.tools.isNotEmpty)
        'toolConfig': {
          'tools': [
            for (final t in req.tools)
              {
                'toolSpec': {
                  'name': t.name,
                  'description': t.description,
                  'inputSchema': {'json': t.inputSchema},
                },
              },
          ],
          if (toolChoice != null) 'toolChoice': toolChoice,
        },
    };
  }

  /// toolChoice gaya OpenAI (`auto|none|required|<nama tool>`) → bentuk
  /// Converse (`auto`/`any`/`tool`). `none` tidak ada di Bedrock →
  /// null (field off wire; tools tetap terkirim, model bebas memilih).
  Object? _bedrockToolChoice(String choice) => switch (choice) {
    'auto' => const {'auto': {}},
    'required' => const {'any': {}},
    'none' => null,
    final name => {
      'tool': {'name': name},
    },
  };

  Stream<LlmEvent> _parseConverse(Map<String, dynamic> json) async* {
    final output = json['output'] as Map<String, dynamic>?;
    final message = output?['message'] as Map<String, dynamic>?;
    final content = message?['content'] as List<dynamic>? ?? const [];
    for (final raw in content) {
      final block = raw as Map<String, dynamic>;
      final text = block['text'] as String?;
      if (text != null && text.isNotEmpty) yield LlmTextDelta(text);
      final toolUse = block['toolUse'] as Map<String, dynamic>?;
      if (toolUse != null) {
        yield LlmToolCall(
          ToolCall(
            id: toolUse['toolUseId'] as String? ?? '',
            name: toolUse['name'] as String? ?? '',
            args:
                (toolUse['input'] as Map<String, dynamic>?) ??
                const <String, dynamic>{},
          ),
        );
      }
    }
    final u = json['usage'] as Map<String, dynamic>?;
    if (u != null) {
      yield LlmUsage(
        TokenUsage(
          prompt: (u['inputTokens'] as num?)?.toInt() ?? 0,
          completion: (u['outputTokens'] as num?)?.toInt() ?? 0,
          total: (u['totalTokens'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    yield LlmDone(finishReason: json['stopReason'] as String? ?? 'stop');
  }

  Map<String, String> _signedHeaders(Map<String, dynamic> body, {Uri? uri}) {
    final now = DateTime.now().toUtc();
    final amzDate =
        '${now.year}${_pad(now.month)}${_pad(now.day)}T'
        '${_pad(now.hour)}${_pad(now.minute)}${_pad(now.second)}Z';
    return awsSigV4Headers(
      method: 'POST',
      uri: uri ?? converseUri,
      payload: jsonEncode(body),
      contentType: 'application/json',
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      sessionToken: sessionToken,
      region: region,
      service: 'bedrock',
      amzDate: amzDate,
    );
  }

  String _pad(int v) => v.toString().padLeft(2, '0');
}

/// SigV4 presigned query untuk WebSocket `invoke-with-bidirectional-stream`
/// (koneksi WS tidak bisa membawa header Authorization). Canonical request
/// GET: hanya header `host` yang ditandatangani, payload = sha256 string
/// kosong. Return query params yang harus di-append ke URI (sudah termasuk
/// `X-Amz-Signature`).
Map<String, String> awsSigV4PresignedQuery({
  required Uri uri,
  required String accessKeyId,
  required String secretAccessKey,
  String? sessionToken,
  required String region,
  required String service,
  required String amzDate,
  int expiresSeconds = 300,
}) {
  final dateStamp = amzDate.substring(0, 8);
  final credential = '$accessKeyId/$dateStamp/$region/$service/aws4_request';
  final params = <String, String>{
    'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
    'X-Amz-Credential': credential,
    'X-Amz-Date': amzDate,
    'X-Amz-Expires': '$expiresSeconds',
    'X-Amz-SignedHeaders': 'host',
    if (sessionToken != null && sessionToken.isNotEmpty)
      'X-Amz-Security-Token': sessionToken,
  };
  final sortedKeys = params.keys.toList()..sort();
  final canonicalQuery = sortedKeys
      .map(
        (k) =>
            '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(params[k]!)}',
      )
      .join('&');
  final canonicalRequest = [
    'GET',
    uri.path,
    canonicalQuery,
    'host:${uri.host}\n',
    'host',
    crypto.sha256.convert(utf8.encode('')),
  ].join('\n');

  final scope = '$dateStamp/$region/$service/aws4_request';
  final stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    scope,
    crypto.sha256.convert(utf8.encode(canonicalRequest)),
  ].join('\n');

  var signingKey = Uint8List.fromList(utf8.encode('AWS4$secretAccessKey'));
  for (final part in [dateStamp, region, service, 'aws4_request']) {
    signingKey = Uint8List.fromList(
      crypto.Hmac(crypto.sha256, signingKey).convert(utf8.encode(part)).bytes,
    );
  }
  final signature = crypto.Hmac(
    crypto.sha256,
    signingKey,
  ).convert(utf8.encode(stringToSign)).toString();

  return {...params, 'X-Amz-Signature': signature};
}

/// Pure AWS Signature V4 signer (testable against fixed timestamps).
Map<String, String> awsSigV4Headers({
  required String method,
  required Uri uri,
  required String payload,
  required String contentType,
  required String accessKeyId,
  required String secretAccessKey,
  String? sessionToken,
  required String region,
  required String service,
  required String amzDate,
}) {
  final dateStamp = amzDate.substring(0, 8);
  final headers = <String, String>{
    'content-type': contentType,
    'host': uri.host,
    'x-amz-date': amzDate,
    if (sessionToken != null && sessionToken.isNotEmpty)
      'x-amz-security-token': sessionToken,
  };
  final signedHeaderKeys = headers.keys.toList()..sort();
  final canonicalHeaders = signedHeaderKeys
      .map((k) => '$k:${headers[k]}\n')
      .join();
  final signedHeaders = signedHeaderKeys.join(';');

  final canonicalRequest = [
    method,
    uri.path,
    '',
    canonicalHeaders,
    signedHeaders,
    crypto.sha256.convert(utf8.encode(payload)),
  ].join('\n');

  final scope = '$dateStamp/$region/$service/aws4_request';
  final stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    scope,
    crypto.sha256.convert(utf8.encode(canonicalRequest)),
  ].join('\n');

  var signingKey = Uint8List.fromList(utf8.encode('AWS4$secretAccessKey'));
  for (final part in [dateStamp, region, service, 'aws4_request']) {
    signingKey = Uint8List.fromList(
      crypto.Hmac(crypto.sha256, signingKey).convert(utf8.encode(part)).bytes,
    );
  }
  final signature = crypto.Hmac(
    crypto.sha256,
    signingKey,
  ).convert(utf8.encode(stringToSign)).toString();

  return {
    ...headers,
    'Authorization':
        'AWS4-HMAC-SHA256 Credential=$accessKeyId/$scope, '
        'SignedHeaders=$signedHeaders, Signature=$signature',
  };
}
