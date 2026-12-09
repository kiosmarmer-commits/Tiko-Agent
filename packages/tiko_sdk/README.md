# tiko_sdk

SDK publik Tiko-Agent: klien HTTP + WebSocket murni Dart (tanpa dependensi
pihak ketiga) untuk REST API agentd.

## Pasang

Paket ini adalah anggota pub workspace Tiko-Agent:

```yaml
dependencies:
  tiko_sdk:
    path: ../packages/tiko_sdk
```

## Pakai

```dart
import 'package:tiko_sdk/tiko_sdk.dart';

final client = TikoClient(
  baseUrl: Uri.parse('http://127.0.0.1:7333'),
  apiKey: Platform.environment['TIKO_API_KEY']!,
);

// Kesehatan & status
print(await client.system.health());

// Kirim pesan (idempoten — aman terhadap retry jaringan)
final answer = await client.messages.send(
  'Ringkas berita hari ini',
  idempotencyKey: 'pesanan-001',
);
print(answer['text']);

// Stream event (WS dengan tiket satu-pakai otomatis)
final stream = await client.connectStream();
stream.listen((event) => print(event));
```

Endpoint kompatibel OpenAI juga tersedia:

```dart
final res = await client.chat.completions({
  'model': 'tiko-agent',
  'messages': [
    {'role': 'user', 'content': 'hai'},
  ],
});
```

## Jaminan desain

- **Fail-closed**: respons non-2xx melempar `ApiException` (statusCode,
  code, message dari server).
- **Retry aman**: hanya metode idempoten (GET/HEAD/DELETE) atau POST
  dengan `Idempotency-Key`, hanya pada 429/5xx, dengan backoff
  eksponensial + menghormati `Retry-After`.
- **Zero-dependency**: hanya `dart:io`/`dart:convert`/`dart:async`,
  sehingga tidak menimbulkan konflik versi di aplikasi host.
- **Batas body**: `maxOutputBytes` mencegah respons raksasa menghabiskan
  memori.

## Bahasa lain (Rust, Python, Go, Node)

SDK ini hanyalah klien tipis di atas HTTP/JSON. Bahasa apa pun cukup
memanggil endpoint yang sama — tanpa FFI, tanpa shared state, tanpa
konflik. Spesifikasi OpenAPI 3.1 tersedia di `docs/sdk/openapi.yaml`
untuk codegen (mis. `openapi-generator`, `typify` untuk Rust).
Panduan lengkap: `docs/42-SDK-PUBLIK-2026-12.md`.
