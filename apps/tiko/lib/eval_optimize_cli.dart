import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// CLI `tiko eval prompt-optimize` & `tiko eval roleplay` (docs/103):
/// wiring DSPy bootstrap few-shot dan CAMEL role-play ke runtime produksi
/// via [TikoRuntime.chatWithStatus].
///
/// - **prompt-optimize**: baca kasus JSONL `{input, reference?}`, jalankan
///   baseline zero-shot, pilih demo few-shot dari kasus yang lolos
///   threshold, kompilasi ulang prompt, lalu bandingkan skor. Scorer:
///   `contains` (default; reference terkandung di output, case-insensitive)
///   atau `exact` (normalisasi spasi + case). Tanpa reference → skor 0.
/// - **roleplay**: dua persona (task-setting & task-executing) berdialog
///   bergantian via dua sessionId terpisah sampai stop phrase (`TASK DONE`)
///   atau batas turn.
///
/// Fail-closed terhadap input: file kasus tidak ada melempar
/// [FileSystemException]; baris JSON korup dilewati (dihitung `corrupt`).
/// Sesi id deterministik dari hash FNV-1a konten agar replayable.

int _fnv1a(String s) {
  var h = 0x811c9dc5;
  for (final code in s.codeUnits) {
    h ^= code & 0xff;
    h = (h * 0x01000193) & 0xffffffff;
    h ^= code >> 8;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

String _normalize(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

FewShotScorer _buildScorer(String name) {
  switch (name) {
    case 'exact':
      return (c, output) =>
          c.reference != null && _normalize(output) == _normalize(c.reference!)
              ? 1.0
              : 0.0;
    case 'contains':
    default:
      return (c, output) =>
          c.reference != null &&
                  _normalize(output).contains(_normalize(c.reference!))
              ? 1.0
              : 0.0;
  }
}

/// Baca kasus JSONL `{input, reference?}`; baris korup/kosong dilewati.
/// Throw [ArgumentError] bila tidak ada kasus valid.
Future<List<FewShotCase>> readFewShotCases(String path) async {
  final cases = <FewShotCase>[];
  final lines = await File(path).readAsLines();
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    try {
      final obj = jsonDecode(line) as Map<String, dynamic>;
      final input = (obj['input'] as String?)?.trim() ?? '';
      if (input.isEmpty) continue;
      cases.add(FewShotCase(
        input: input,
        reference: (obj['reference'] as String?)?.trim().isEmpty ?? true
            ? null
            : (obj['reference'] as String).trim(),
      ));
    } on FormatException {
      // best-effort: baris korup dilewati, tidak menggagalkan dataset.
      continue;
    }
  }
  if (cases.isEmpty) {
    throw ArgumentError('tidak ada kasus valid di $path (skema {input, reference?})');
  }
  return cases;
}

Future<Map<String, dynamic>> runEvalPromptOptimize({
  required TikoRuntime rt,
  required List<FewShotCase> cases,
  required BootstrapFewShotConfig config,
  required String scorerName,
  String? outPath,
}) async {
  final sessionSeed = _fnv1a(cases.map((c) => c.input).join('\u0000'));
  final scorer = _buildScorer(scorerName);
  final result = await BootstrapFewShot(config: config).optimize(
        cases: cases,
        call: (prompt) async {
          final outcome = await rt.chatWithStatus(
            prompt,
            sessionId: 'eval:prompt-optimize:$sessionSeed',
            channel: 'eval',
            userKey: 'local',
          );
          return outcome.success ? outcome.text : '';
        },
        score: scorer,
      );
  final report = <String, dynamic>{
    ...result.toJson(),
    'cases': cases.length,
    'scorer': scorerName,
    'max_demos': config.maxDemos,
    'demo_threshold': config.demoThreshold,
  };
  if (outPath != null && outPath.trim().isNotEmpty) {
    await File(outPath).writeAsString('${const JsonEncoder.withIndent('  ').convert(report)}\n');
    report['out'] = outPath;
  }
  return report;
}

Future<Map<String, dynamic>> runEvalRoleplay({
  required TikoRuntime rt,
  required String task,
  required RolePlayPersona settingPersona,
  required RolePlayPersona executingPersona,
  required RolePlayConfig config,
  String? outPath,
}) async {
  final seed = _fnv1a(task);
  Future<String> call(RolePlayPersona persona, List<RolePlayTurn> history) async {
    final transcript = StringBuffer();
    for (final t in history) {
      transcript.writeln('${t.speaker}: ${t.content}');
    }
    final prompt = StringBuffer()
      ..writeln(persona.systemPrompt)
      ..writeln()
      ..writeln('Tugas bersama: $task');
    if (transcript.isNotEmpty) {
      prompt.writeln(transcript.toString());
    }
    final outcome = await rt.chatWithStatus(
      prompt.toString(),
      sessionId: 'eval:roleplay:${persona.name}:$seed',
      channel: 'eval',
      userKey: 'local',
    );
    return outcome.success ? outcome.text : '';
  }

  final result = await CamelRolePlaySession(
    settingPersona: settingPersona,
    executingPersona: executingPersona,
    task: task,
    config: config,
    call: call,
  ).run();
  final report = <String, dynamic>{
    ...result.toJson(),
    'setting_persona': settingPersona.name,
    'executing_persona': executingPersona.name,
    'max_turns': config.maxTurns,
  };
  if (outPath != null && outPath.trim().isNotEmpty) {
    await File(outPath).writeAsString('${const JsonEncoder.withIndent('  ').convert(report)}\n');
    report['out'] = outPath;
  }
  return report;
}
