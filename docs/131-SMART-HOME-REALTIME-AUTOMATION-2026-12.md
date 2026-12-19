# 131 — Smart-home real-time, approval, dan automasi perangkat

> **Status HEAD:** implemented pada source dan test deterministik; QA perangkat nyata serta kredensial provider masih host-only. Dokumen ini adalah kontrak fitur, bukan klaim bahwa seluruh provider memiliki push event native.

## 1. Ruang lingkup

Fitur ini menutup empat gap yang sebelumnya hanya berupa adapter/library:

1. REST execution perangkat sekarang membuat dan menunggu approval pada broker yang sama dengan tool/runtime.
2. Provider event dinormalisasi menjadi event runtime dan diteruskan ke Flutter.
3. GUI memiliki detail perangkat, full state yang disamarkan, quick control yang didukung provider, dan fallback JSON command.
4. Rule automasi durable mendukung perubahan perangkat dan cron untuk notifikasi, AI, atau command perangkat.

Provider yang dikonfigurasi melalui environment tetap menjadi batas akses. Tanpa kredensial lengkap, endpoint perangkat lama kembali `501`; rule notifikasi/AI dapat tetap dikonfigurasi tetapi membutuhkan gateway/model yang aktif saat dieksekusi.

## 2. Alur event

```text
Home Assistant WebSocket / eWeLink SSE
  atau polling REST provider
              ↓
SmartHomeEventBridge (cache + dedupe)
              ↓
EventBus: smart_home.device_changed
              ↓
  ├─ Flutter WebSocket /v1/stream → kartu perangkat
  └─ SmartHomeAutomationEngine → rule yang cocok → action
```

Cache awal diisi tanpa menerbitkan event agar restart daemon tidak memicu automasi untuk state yang sama. Event berikutnya hanya diterbitkan bila state atau status online berubah. Cache dibatasi 1.000 perangkat; polling dibatasi agar tidak overlap dan memiliki timeout.

### Provider matrix

| Provider | Push yang diimplementasikan | Fallback |
|---|---|---|
| Home Assistant | WebSocket `state_changed`, reconnect dengan backoff | Polling 15 detik |
| eWeLink CUBE | SSE bridge, reconnect dengan backoff | Polling 15 detik |
| Tuya | Belum ada push native di adapter ini | Polling 15 detik |
| Google Home SDM | Belum ada push native di adapter ini | Polling 15 detik |

Karena itu, “real-time” berarti push untuk provider yang mendukungnya dan pembaruan berkala untuk provider lain; bukan klaim push universal.

### Event runtime

`smart_home.device_changed` memuat:

- `event_id`, `provider`, `device_id`, `name`, `category`
- `state`, `online`, `previous_state`
- `source`: `push` atau `poll`

Payload mentah provider (`raw`/metadata) tidak diteruskan ke event runtime. `smart_home.provider_error` hanya memuat provider dan stage, bukan token atau response upstream.

## 3. Approval perangkat

`TikoRuntime.executeSmartHome` adalah satu-satunya jalur eksekusi perangkat untuk REST dan aksi `device_command` automasi. Alurnya:

1. Validasi provider, device ID, dan command non-kosong.
2. Buat `ApprovalRequest` dengan tool `smart_home`, risk `high`, dan args perintah.
3. Emit `approval.pending` ke feed yang sama dengan Approval Center.
4. Tunggu keputusan pada `ApprovalBroker`.
5. Hanya setelah disetujui, panggil `SmartHomeProvider.execute` dan emit `smart_home.executed`.

Penolakan/kedaluwarsa menghasilkan `ok: false` dan tidak memanggil provider. REST menerjemahkannya menjadi `403 approval_denied`. Klien Flutter menunggu hingga 130 detik karena TTL approval broker default adalah dua menit; ini adalah request yang sengaja panjang, bukan polling buta.

Tool `smart_home` yang sudah ada tetap menggunakan policy/approval runtime yang sama. Tidak ada bypass melalui REST.

## 4. Model dan penyimpanan automasi

Rule disimpan atomik di `<dataDir>/smart_home_automations.json` (maksimal 4 MiB/1.000 rule). File yang corrupt atau berisi entry invalid tidak ditimpa diam-diam; mutasi ditolak sampai file diperbaiki.

Field umum:

```json
{
  "id": "rule-1",
  "name": "Kitchen turned on",
  "enabled": true,
  "trigger": "device_changed",
  "provider": "home_assistant",
  "device_id": "light.kitchen",
  "condition": {"field": "state", "equals": "on"},
  "action": "notify",
  "config": {
    "channel": "telegram",
    "session_key": "tg:123",
    "message": "{{device_id}} is {{state}}"
  },
  "timezone": "UTC"
}
```

Trigger `device_changed` memerlukan provider/device. Condition boleh kosong untuk semua perubahan perangkat; bila `equals` dipakai, `field` wajib. Placeholder yang didukung pada message/prompt: `rule_name`, `provider`, `device_id`, `online`, `state`, dan `event`.

Trigger `schedule` menggunakan cron 5 field dan timezone IANA melalui `CronExpression` yang sudah ada:

```json
{
  "name": "Daily home review",
  "enabled": true,
  "trigger": "schedule",
  "cron": "0 7 * * *",
  "timezone": "Asia/Jakarta",
  "action": "ai",
  "config": {"prompt": "Ringkas status rumah hari ini."}
}
```

Schedule tidak boleh membawa device condition. Aksi `device_command` memerlukan provider/device meski trigger-nya schedule.

### Aksi

| `action` | `config` wajib | Perilaku |
|---|---|---|
| `notify` | `channel`, `message`; `session_key` opsional | Mengirim `OutboundMessage` melalui gateway channel. Tanpa gateway, run gagal dan dicatat. |
| `ai` | `prompt`; `channel`/`session_key` opsional | Menjalankan `chatWithStatus`. Data perangkat hanya konteks, bukan instruksi. Tool berisiko tetap melewati approval. Output dikirim ke channel bila dikonfigurasi, atau event `smart_home.automation.ai_output`. |
| `device_command` | `command` object non-kosong | Melewati approval broker yang sama sebelum provider dieksekusi. |

Prompt AI yang dimulai dengan `/` ditolak sebagai internal command. Config dibatasi 64 KiB; message 4.000 karakter dan prompt 10.000 karakter.

Engine memiliki debounce singkat, perlindungan rule yang sedang berjalan, dan riwayat run dalam memori maksimal 100 entri. Riwayat run bukan penyimpanan durable dan akan hilang saat restart.

## 5. REST API

Semua endpoint memakai autentikasi/RBAC daemon yang sama.

| Method | Path | Tujuan |
|---|---|---|
| GET | `/v1/smart-home` | Daftar provider |
| GET | `/v1/smart-home/devices[?provider=]` | Daftar perangkat |
| GET | `/v1/smart-home/devices/{provider}/{id}` | Detail perangkat |
| POST | `/v1/smart-home/devices/{provider}/{id}/execute` | Eksekusi dengan approval |
| GET/POST | `/v1/smart-home/automations` | Daftar/buat rule |
| PATCH/DELETE | `/v1/smart-home/automations/{id}` | Ubah/hapus rule |
| POST | `/v1/smart-home/automations/{id}/run` | Jalankan rule manual |
| GET | `/v1/smart-home/automations/runs` | Riwayat run dalam memori |

Event real-time tetap memakai WebSocket authenticated `/v1/stream`; tidak ada endpoint publik baru.

## 6. GUI Flutter

- Halaman **Smart home** menampilkan provider filter, kartu perangkat, status, capabilities, dan state terbatas.
- Ketuk kartu untuk detail dan full state. Kunci yang mirip token, secret, password, credential, private key, access key, atau authorization disamarkan dari tampilan.
- Quick control tersedia untuk command yang dapat diturunkan dengan aman dari provider/category: Home Assistant light/switch/fan/lock/cover, Google Home OnOff, eWeLink power, dan Tuya switch code yang diketahui. Selain itu tetap tersedia dialog JSON generik.
- Ikon rule membuka **Automasi perangkat**: CRUD rule, switch enabled, next run, manual run, dan riwayat run.
- Subscription Flutter mempunyai reconnect/backoff dan tetap memakai refresh REST sebagai fallback.

## 7. Keamanan dan kompatibilitas

- Tidak ada dependensi baru.
- Secret provider tetap hanya dari environment (`TIKO_HOME_ASSISTANT_*`, `TIKO_TUYA_*`, `TIKO_EWELINK_*`, `TIKO_GOOGLE_SDM_*`).
- Event runtime tidak memuat raw provider payload atau error yang berpotensi memuat token.
- Rule tidak boleh menyimpan secret; gunakan SecretRef/gateway yang sudah ada untuk kredensial.
- Perubahan API bersifat additive. Endpoint lama tetap ada; perilaku execute sekarang sengaja lebih ketat karena approval wajib.
- Exactly-once delivery tidak diklaim. Idempotency key run dipakai bila gateway mendukung dedup.

## 8. Verifikasi

Test deterministik mencakup:

- cache/dedupe event dan polling fallback;
- validasi rule, persistensi, trigger event, cron dengan clock tersuntik;
- approval sebelum provider execute;
- CRUD/manual run melalui HTTP API, termasuk malformed JSON POST/PATCH yang kembali `400`;
- widget real-time dan daftar/manual run automasi Flutter.

Perintah verifikasi branch:

```sh
dart analyze --fatal-warnings packages/agent_gateway packages/tiko_runtime apps/agentd
dart test packages/tiko_runtime/test/smart_home_events_test.dart \
  packages/tiko_runtime/test/smart_home_automation_test.dart \
  packages/tiko_runtime/test/smart_home_execution_test.dart \
  packages/tiko_runtime/test/http_api_smart_home_automation_test.dart
flutter analyze --fatal-warnings
flutter test test/smart_home_view_test.dart \
  test/smart_home_realtime_test.dart \
  test/smart_home_automation_view_test.dart
python3 scripts/audit_empty_catch.py .
python3 scripts/audit_docs_index.py .
```

Hasil pada branch ini: focused Dart analyzer selesai dengan 26 info pre-existing (tanpa warning/error); full backend workspace tests lulus; `flutter analyze --fatal-warnings` bersih; full Flutter suite 705 test lulus; `flutter build web --release` berhasil. Root `dart analyze --fatal-warnings` tetap gagal karena `apps/tiko_widgets` dianalisis di luar workspace Flutter (issues pre-existing).

QA perangkat nyata, kredensial provider, dan gateway pesan tetap diverifikasi di host/CI.

## 9. Referensi

- [Home Assistant WebSocket API](https://developers.home-assistant.io/docs/api/websocket/)
- [Home Assistant automation triggers](https://www.home-assistant.io/docs/automation/trigger/)
- [Home Assistant state object](https://www.home-assistant.io/docs/configuration/state_object/)
- [Home Assistant AI Task](https://www.home-assistant.io/integrations/ai_task/)
