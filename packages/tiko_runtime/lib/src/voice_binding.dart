// Fase 55 — Voice wiring (docs/23 §5b.6): ikat konfigurasi `voice:` ke
// `TtsProviderFactory` dari agent_gateway. Sebelumnya katalog TTS ada di
// agent_gateway tetapi tidak pernah dirujuk runtime mana pun.
//
// Kontrak fail-closed:
//  - `tts_provider` kosong (default) → null (voice off, tanpa event).
//  - Kunci API HANYA via referensi env `env:NAMA_VAR` — nilai literal di
//    config tidak pernah dipakai (konsisten dengan fal/openai key ref).
//  - Provider tanpa kunci yang tersedia → null (hosted tanpa kunci gagal).
//  - id tidak dikenal tanpa `command_template` → null (factory melempar,
//    ditelan best-effort), tidak pernah raise ke pemanggil.
library;

import 'dart:io' show Platform;

import 'package:agent_gateway/agent_gateway.dart';

import 'tiko_config.dart';

/// Wrapper statis config → provider TTS. Murni fungsi, never-raises.
abstract final class VoiceBinding {
  /// Resolve provider TTS dari [cfg]; null = voice off / konfigurasi gagal.
  static TtsProvider? resolve(
    VoiceCfg cfg, {
    String Function(String name)? lookupEnv,
  }) {
    final id = cfg.ttsProvider.trim();
    if (id.isEmpty) return null;
    final String Function(String name) env =
        lookupEnv ?? (name) => Platform.environment[name] ?? '';
    String? apiKey;
    final ref = cfg.ttsApiKeyRef.trim();
    if (ref.startsWith('env:')) {
      final varName = ref.substring(4).trim();
      final value = varName.isEmpty ? null : env(varName);
      if (value != null && value.isNotEmpty) apiKey = value;
    }
    try {
      return const TtsProviderFactory().create(
        id,
        apiKey: apiKey,
        baseUrl: cfg.ttsBaseUrl.isEmpty ? null : cfg.ttsBaseUrl,
        commandTemplate:
            cfg.commandTemplate.isEmpty ? null : cfg.commandTemplate,
        defaultVoice: cfg.defaultVoice.isEmpty ? null : cfg.defaultVoice,
        defaultModel: cfg.defaultModel.isEmpty ? null : cfg.defaultModel,
      );
    } catch (_) {
      return null; // best-effort — id tidak dikenal / tanpa kunci → off
    }
  }
}
