/// SDK publik Tiko-Agent.
///
/// Klien HTTP + WebSocket murni Dart untuk REST API agentd (`/v1/*`),
/// tanpa dependensi pihak ketiga. Contoh:
///
/// ```dart
/// final client = TikoClient(
///   baseUrl: Uri.parse('http://127.0.0.1:7333'),
///   apiKey: const String.fromEnvironment('TIKO_API_KEY'),
/// );
/// final health = await client.system.health();
/// final answer = await client.messages.send(
///   'Ringkas berita hari ini',
///   idempotencyKey: 'contoh-001',
/// );
/// print(answer['text']);
/// client.close();
/// ```
///
/// Untuk bahasa lain (Rust, Python, Go, Node), pakai HTTP/JSON yang sama —
/// lihat `docs/42-SDK-PUBLIK-2026-12.md` dan `docs/sdk/openapi.yaml`.
library;

export 'src/api_exception.dart';
export 'src/resources.dart';
export 'src/tiko_client.dart';
export 'src/tiko_stream.dart';
