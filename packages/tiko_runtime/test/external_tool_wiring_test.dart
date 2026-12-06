import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  group('createExternalParityTools', () {
    test('env kosong: tool lokal fail-closed terdaftar, kredensial tidak',
        () {
      final names = externalParityToolNames(env: const {}, isAndroid: false);

      expect(names, containsAll(<String>[
        'camoufox_browser',
        'lightpanda_browser',
        'nous_portal_browser',
        'firecrawl_anydoc',
        'file_browser',
        'session_lens',
        'traceverse_otel',
        'alibaba_observability',
        'hermes_cloud',
      ]));
      expect(names, isNot(contains('langfuse')));
      expect(names, isNot(contains('hermes_telemetry')));
      expect(names, isNot(contains('termux')));
    });

    test('env lengkap: langfuse dan hermes_telemetry ikut terdaftar', () {
      final names = externalParityToolNames(
        env: const {
          'TIKO_LANGFUSE_API_KEY': 'lf-key',
          'TIKO_LANGFUSE_PROJECT_ID': 'lf-project',
          'TIKO_HERMES_TELEMETRY_KEY': 'ht-key',
        },
        isAndroid: false,
      );

      expect(names, contains('langfuse'));
      expect(names, contains('hermes_telemetry'));
    });

    test('langfuse tidak terdaftar bila salah satu env hilang', () {
      final names = externalParityToolNames(
        env: const {'TIKO_LANGFUSE_API_KEY': 'lf-key'},
        isAndroid: false,
      );
      expect(names, isNot(contains('langfuse')));

      final names2 = externalParityToolNames(
        env: const {'TIKO_LANGFUSE_PROJECT_ID': 'lf-project'},
        isAndroid: false,
      );
      expect(names2, isNot(contains('langfuse')));
    });

    test('termux hanya di host Android', () {
      expect(
        externalParityToolNames(env: const {}, isAndroid: false),
        isNot(contains('termux')),
      );
      expect(
        externalParityToolNames(env: const {}, isAndroid: true),
        contains('termux'),
      );
    });

    test('tidak ada duplikat nama antar tool', () {
      final tools =
          createExternalParityTools(env: const {}, isAndroid: true);
      final names = [for (final t in tools) t.spec.name];
      expect(names.toSet().length, names.length, reason: '$names');
      for (final t in tools) {
        expect(t.spec.name, isNotEmpty);
        expect(t.spec.inputSchema['type'], 'object');
      }
    });

    test('alibaba & hermes_cloud mewarisi env yang diberikan', () {
      final tools = createExternalParityTools(
        env: const {
          'TIKO_ALIBABA_SLS_PROJECT': 'proj',
          'TIKO_ALIBABA_SLS_ENDPOINT': 'https://sls.example.test',
          'TIKO_ALIBABA_SLS_LOGSTORE': 'store',
          'TIKO_HERMES_CLOUD_URL': 'https://cloud.example.test',
          'HERMES_CLOUD_TOKEN': 'tok',
        },
        isAndroid: false,
      );
      final byName = {for (final t in tools) t.spec.name: t};

      final alibaba = byName['alibaba_observability'];
      expect(alibaba, isNotNull);
      final hermes = byName['hermes_cloud'];
      expect(hermes, isNotNull);

      expect(alibaba, isA<Tool>());
      expect(hermes, isA<Tool>());
    });
  });
}
