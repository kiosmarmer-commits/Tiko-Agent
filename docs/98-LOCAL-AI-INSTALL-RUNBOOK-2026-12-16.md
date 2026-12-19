# 98 — Runbook Instalasi AI Lokal + Deteksi Otomatis Wizard/Doctor — 2026-12-16

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## 1. Ringkasan

Melengkapi docs/97 (7 preset lokal): Tiko Agent **tidak menginstal** server
AI — ia mendeteksi, terhubung, dan mengelola konfigurasinya. PR ini
menutup tiga gap deteksi/wiring:

1. **Wizard `tiko setup` kini mendeteksi semua server lokal baku** —
   `OnboardingProbe.probeLocalServers` (`onboarding_probe.dart`) memprobe
   paralel 7 endpoint baku (docs/98 §2); yang merespons muncul sebagai
   kandidat otomatis, bukan hanya Ollama.
2. **Wiring wizard lokal ber-preset diperbaiki**: tipe tanpa API key
   diperluas ke semua preset lokal (`lmstudio`, `vllm`, `jan`, `gpt4all`,
   `localai`, `sglang`, `mlx_lm`, `llamacpp`) — wizard tidak lagi memaksa
   input API key; `base_url` opsional (default dari preset); probe koneksi
   + model discovery berjalan untuk semua tipe non-mock;
   `recommendSecurityMode` mengembalikan `auto` untuk semua runtime lokal.
3. **`tiko doctor` actionable saat provider kosong**: bila belum ada
   provider terkonfigurasi, doctor kini menjalankan deteksi lokal yang sama
   dan melaporkan server yang jalan sebagai `WARN` dengan saran
   `tiko setup` (bukan sekadar `FAIL` tanpa arah). Injeksi `localProbe`
   menjaga testability.

## 2. Endpoint deteksi baku

| Port | Server | Tipe wizard |
|---|---|---|
| 11434 | Ollama | `ollama_native` (probe `/api/tags`) |
| 1234 | LM Studio | `lmstudio` |
| 1337 | Jan | `jan` |
| 4891 | GPT4All | `gpt4all` |
| 8000 | vLLM | `vllm` |
| 30000 | SGLang | `sglang` |
| 8080 | LocalAI / llama-server / MLX-LM | `localai` (catatan ambigu: sesuaikan `type` bila servernya lain — docs/97 §4) |

Fail-open per endpoint: yang mati diabaikan, tidak pernah throw.

## 3. Instalasi server lokal (di luar Tiko, per OS)

> Jalankan semua perintah ini di host Anda sendiri — Tiko hanya perlu
> server menyala di port di atas. Tidak ada perintah instalasi di dalam
> Tiko, dan `tiko doctor --fix` hanya melakukan provisioning toolchain
> workspace (apt/manual, human-in-loop), bukan server AI.

### Ollama (paling mudah, semua OS)

- macOS/Linux: `curl -fsSL https://ollama.com/install.sh | sh`
- Windows: installer dari `ollama.com/download`
- Unduh model: `ollama pull qwen2.5:7b` (daemon otomatis jalan di 11434)

### llama.cpp / llama-server

- Unduh rilis biner: `github.com/ggml-org/llama.cpp/releases` (atau `brew install llama.cpp` di macOS)
- Jalankan: `llama-server -m model.gguf --port 8080` (sesuaikan bila LocalAI/MLX ikut menyala di 8080)
- Alternatif tanpa server: FFI in-process `type: llama_cpp` + `model_path: <.gguf>` + `TIKO_LLAMA_PATH` (docs/02 §1)

### LM Studio

- Installer GUI dari `lmstudio.ai` → tab Developer → **Start Server** (port 1234)

### Jan

- Installer dari `jan.ai` → Local API Server menyala di 1337

### GPT4All

- Installer dari `gpt4all.io` → Settings → **Enable Local API Server** (port 4891)

### LocalAI

- Docker: `docker run -p 8080:8080 localai/localai` (atau biner dari `localai.io`)

### SGLang

- `pip install "sglang[all]"` lalu `python -m sglang.launch_server --model <model> --port 30000`

### MLX-LM (Apple Silicon)

- `pip install mlx-lm` lalu `mlx_lm.server --model <model>` (port 8080 — bentrok dengan LocalAI/llama-server, docs/97 §4)

## 4. Wiring setelah instalasi

```bash
tiko setup          # server yang menyala muncul otomatis sebagai kandidat
tiko doctor         # laporan health; provider kosong + server jalan → WARN + saran
tiko doctor --probe # probe semua provider yang sudah terkonfigurasi
tiko models         # daftar model live
```

Konfigurasi hasil wizard untuk server lokal ber-preset tidak memuat
`api_key` sama sekali (SecretRef tidak diperlukan untuk runtime lokal).

## 5. Batasan jujur

- Deteksi hanya membaca endpoint HTTP lokal (127.0.0.1) — tidak ada
  pemindaian port jaringan luar, tidak ada eksekusi installer.
- Port 8080 ambigu (tiga server); deteksi memetakan ke `localai` dengan
  catatan — bila ternyata llama-server, ganti `type: llamacpp` di config.
- Belum diuji e2e terhadap server live di sandbox (tidak ada server lokal
  berjalan); pengujian unit memakai HTTP mock penuh (pola sama dengan
  probe Ollama yang sudah ada).
- `tiko setup` tetap menawarkan `mock` sebagai fallback deterministik.

## 6. Verifikasi

- `packages/agent_providers/test/onboarding_probe_test.dart`: 3 test baru
  `probeLocalServers` (hanya endpoint yang merespons; semua mati → kosong;
  catatan ambigu 8080).
- `apps/tiko/test/setup_wizard_test.dart`: test baru alur LM Studio
  terdeteksi — config `type: "lmstudio"` tanpa `api_key`, security `auto`;
  4 deps lama di-stub `probeLocalServers: () async => const []`.
- `packages/tiko_runtime/test/runtime_doctor_test.dart`: 3 panggilan
  `doctor()` di-stub `localProbe` + test baru deteksi → `WARN` + saran
  `tiko setup`.
- `dart analyze` bersih di `packages/agent_providers`, `packages/tiko_runtime`,
  `apps/tiko` (tanpa temuan baru).
