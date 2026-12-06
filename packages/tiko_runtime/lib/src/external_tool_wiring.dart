import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';

/// Wiring tool "parity Hermes" (docs/12) yang sebelumnya hanya kelas+test
/// tanpa registrasi (tertangkap kontrak `tool_wiring_contract_test.dart`).
///
/// Prinsip:
/// - Tool lokal/ber-binary fail-closed (CamofoxBrowser, Lightpanda,
///   FileBrowser, SessionLens, Termux, TraceverseOtel) didaftarkan
///   tanpa syarat — tanpa binary/server/env yang relevan, `run()`
///   mengembalikan ToolResult error yang jujur, bukan exception.
/// - Tool kredensial didaftarkan hanya bila env yang wajib ada:
///   `LangfuseTool` butuh `TIKO_LANGFUSE_API_KEY` + `TIKO_LANGFUSE_PROJECT_ID`,
///   `HermesTelemetryTool` butuh `TIKO_HERMES_TELEMETRY_KEY`.
/// - `TermuxTool` hanya untuk host Android (`isAndroid`), karena seluruh
///   command-nya membungkus prefix `termux-`.
///
/// Fungsi ini murni (input env + flag platform, output daftar tool) agar
/// gating-nya teruji deterministik di `external_tool_wiring_test.dart`.
List<Tool> createExternalParityTools({
  required Map<String, String> env,
  required bool isAndroid,
}) {
  final tools = <Tool>[
    // Browser & scraping parity (docs/12): lifecycle camoufox, CDP lightpanda,
    // cloud browser Nous Portal, firecrawl any-doc extract.
    CamofoxBrowserTool(),
    LightpandaBrowserTool(),
    NousPortalBrowserTool(),
    FirecrawlAnyDocTool(),
    // File & sesi.
    FileBrowserTool(),
    SessionLensTool(),
    // Observability eksternal fail-closed: OTLP default localhost:4318,
    // Alibaba SLS dan Hermes Cloud butuh env (run() menolak tanpa itu).
    TraceverseOtelTool(),
    AlibabaObservabilityTool(
      project: env['TIKO_ALIBABA_SLS_PROJECT'],
      endpoint: env['TIKO_ALIBABA_SLS_ENDPOINT'],
      logstore: env['TIKO_ALIBABA_SLS_LOGSTORE'],
    ),
    HermesCloudTool(
      baseUrl: env['TIKO_HERMES_CLOUD_URL'],
      token: env['HERMES_CLOUD_TOKEN'],
    ),
  ];
  if (isAndroid) {
    tools.add(TermuxTool());
  }
  final langfuseKey = env['TIKO_LANGFUSE_API_KEY']?.trim() ?? '';
  final langfuseProject = env['TIKO_LANGFUSE_PROJECT_ID']?.trim() ?? '';
  if (langfuseKey.isNotEmpty && langfuseProject.isNotEmpty) {
    tools.add(LangfuseTool(
      apiKey: langfuseKey,
      projectId: langfuseProject,
    ));
  }
  final hermesTelemetryKey = env['TIKO_HERMES_TELEMETRY_KEY']?.trim() ?? '';
  if (hermesTelemetryKey.isNotEmpty) {
    tools.add(HermesTelemetryTool(apiKey: hermesTelemetryKey));
  }
  return tools;
}

/// Daftar nama tool hasil [createExternalParityTools] — dipakai test untuk
/// asersi tanpa perlu membandingkan instance.
Set<String> externalParityToolNames({
  required Map<String, String> env,
  required bool isAndroid,
}) =>
    {
      for (final t
          in createExternalParityTools(env: env, isAndroid: isAndroid))
        t.spec.name,
    };

/// Platform Android saat ini — dipisah agar test tidak menyentuh dart:io.
bool get runningOnAndroid => Platform.isAndroid;
