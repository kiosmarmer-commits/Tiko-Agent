import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

class _FixedProvider extends LlmProvider {
  _FixedProvider(this.pid, {this.callsTools = false});
  final String pid;
  final bool callsTools;
  @override
  String get id => pid;

  @override
  Capabilities get capabilities =>
      Capabilities(toolCalling: callsTools, streaming: false);

  @override
  Stream<LlmEvent> chat(ChatRequest req) => const Stream.empty();
}

Session _session(String id) =>
    Session(id: id, channel: 'cli', userKey: 'local');

CreditEconomyRouter _router({
  required Map<String, LlmProvider> providers,
  required CreditsTracker credits,
  bool enabled = true,
  double ratio = 0.8,
  String? localProviderId = 'lokal',
  String? defaultProviderId = 'cloud',
  void Function(Map<String, dynamic>)? onDowngrade,
}) {
  return CreditEconomyRouter(
    providers: providers,
    defaultProviderId: defaultProviderId,
    credits: credits,
    downgradeEnabled: enabled,
    downgradeRatio: ratio,
    localProviderId: localProviderId,
    onDowngrade: onDowngrade,
  );
}

void main() {
  group('CreditEconomyRouter (F14 — V5 ekonomi otonomi)', () {
    test('policy mati (default): routing identik Router biasa, tanpa event',
        () async {
      final credits = CreditsTracker(dailyLimitUsd: 10);
      credits.recordCost(9.9);
      final events = <Map<String, dynamic>>[];
      final router = _router(
        providers: {
          'cloud': _FixedProvider('cloud'),
          'lokal': _FixedProvider('lokal'),
        },
        credits: credits,
        enabled: false,
        onDowngrade: events.add,
      );
      final d = await router.route('halo', _session('s1'));
      expect(d.providerId, 'cloud');
      expect(events, isEmpty);
    });

    test('enabled + spent di bawah ambang: default provider menang', () async {
      final credits = CreditsTracker(dailyLimitUsd: 10);
      credits.recordCost(7.0);
      final router = _router(
        providers: {
          'cloud': _FixedProvider('cloud'),
          'lokal': _FixedProvider('lokal'),
        },
        credits: credits,
      );
      final d = await router.route('halo', _session('s1'));
      expect(d.providerId, 'cloud');
    });

    test('spent >= ambang: downgrade ke lokal + event sekali per aktivasi',
        () async {
      final credits = CreditsTracker(dailyLimitUsd: 10);
      credits.recordCost(8.0);
      final events = <Map<String, dynamic>>[];
      final router = _router(
        providers: {
          'cloud': _FixedProvider('cloud'),
          'lokal': _FixedProvider('lokal'),
        },
        credits: credits,
        onDowngrade: events.add,
      );
      final d1 = await router.route('halo', _session('s1'));
      expect(d1.providerId, 'lokal');
      expect(d1.llm.id, 'lokal');
      final d2 = await router.route('tugas lain', _session('s1'));
      expect(d2.providerId, 'lokal');
      expect(events.length, 1);
      expect(events.single['from'], 'cloud');
      expect(events.single['to'], 'lokal');
      expect(events.single['limit_usd'], 10.0);
      expect(events.single['spent_usd'], 8.0);
      expect(events.single['ratio'], 0.8);
    });

    test('tanpa provider lokal (localProviderId null): keputusan asli, jujur',
        () async {
      final credits = CreditsTracker(dailyLimitUsd: 10);
      credits.recordCost(9.5);
      final events = <Map<String, dynamic>>[];
      final router = _router(
        providers: {'cloud': _FixedProvider('cloud')},
        credits: credits,
        localProviderId: null,
        onDowngrade: events.add,
      );
      final d = await router.route('halo', _session('s1'));
      expect(d.providerId, 'cloud');
      expect(events, isEmpty);
    });

    test('localProviderId tak terdaftar di providers: keputusan asli',
        () async {
      final credits = CreditsTracker(dailyLimitUsd: 10);
      credits.recordCost(9.5);
      final router = _router(
        providers: {'cloud': _FixedProvider('cloud')},
        credits: credits,
        localProviderId: 'hilang',
      );
      final d = await router.route('halo', _session('s1'));
      expect(d.providerId, 'cloud');
    });

    test('limit 0 (off): tidak downgrade meski enabled', () async {
      final credits = CreditsTracker(dailyLimitUsd: 0);
      credits.recordCost(100.0);
      final router = _router(
        providers: {
          'cloud': _FixedProvider('cloud'),
          'lokal': _FixedProvider('lokal'),
        },
        credits: credits,
      );
      final d = await router.route('halo', _session('s1'));
      expect(d.providerId, 'cloud');
    });

    test('preferredProviderId eksplisit mengalahkan policy', () async {
      final credits = CreditsTracker(dailyLimitUsd: 10);
      credits.recordCost(9.9);
      final router = _router(
        providers: {
          'cloud': _FixedProvider('cloud'),
          'lokal': _FixedProvider('lokal'),
        },
        credits: credits,
      );
      final d = await router.route(
        'halo',
        _session('s1'),
        preferredProviderId: 'cloud',
      );
      expect(d.providerId, 'cloud');
    });

    test('slash command tetap tier 0 ke default, tidak didowngrade', () async {
      final credits = CreditsTracker(dailyLimitUsd: 10);
      credits.recordCost(9.9);
      final router = _router(
        providers: {
          'cloud': _FixedProvider('cloud'),
          'lokal': _FixedProvider('lokal'),
        },
        credits: credits,
      );
      final d = await router.route('/status', _session('s1'));
      expect(d.providerId, 'cloud');
      expect(d.tier, 0);
    });

    test('hari baru (rollover dayKey): kembali ke cloud, event reset',
        () async {
      var day = '2025-01-01';
      final credits = CreditsTracker(dailyLimitUsd: 10, dayKey: () => day);
      credits.recordCost(9.0);
      final events = <Map<String, dynamic>>[];
      final router = _router(
        providers: {
          'cloud': _FixedProvider('cloud'),
          'lokal': _FixedProvider('lokal'),
        },
        credits: credits,
        onDowngrade: events.add,
      );
      final d1 = await router.route('halo', _session('s1'));
      expect(d1.providerId, 'lokal');
      day = '2025-01-02';
      final d2 = await router.route('halo', _session('s1'));
      expect(d2.providerId, 'cloud');
      expect(events.length, 1);
      day = '2025-01-03';
      credits.recordCost(9.0);
      final d3 = await router.route('halo', _session('s1'));
      expect(d3.providerId, 'lokal');
      expect(events.length, 2);
      expect(events.last['from'], 'cloud');
    });
  });

  group('EconomyCfg parse config (F14)', () {
    TikoConfig _cfg(String yaml) => TikoConfig.parse(yaml).$1;

    test('default: off, ratio 0.8, local null', () {
      final c = _cfg('''
profile: test
workspace: /tmp/ws
data_dir: /tmp/ws/.tiko
providers:
  mock:
    type: mock
''');
      expect(c.economy.enabled, isFalse);
      expect(c.economy.downgradeRatio, 0.8);
      expect(c.economy.localProvider, isNull);
    });

    test('agent.economy lengkap: enabled + ratio + local_provider', () {
      final c = _cfg('''
profile: test
workspace: /tmp/ws
data_dir: /tmp/ws/.tiko
agent:
  economy:
    enabled: true
    downgrade_ratio: 0.6
    local_provider: ollama_lokal
providers:
  mock:
    type: mock
''');
      expect(c.economy.enabled, isTrue);
      expect(c.economy.downgradeRatio, 0.6);
      expect(c.economy.localProvider, 'ollama_lokal');
    });

    test('ratio di luar rentang di-clamp 0.1..1.0 (fail-open)', () {
      final c = _cfg('''
profile: test
workspace: /tmp/ws
data_dir: /tmp/ws/.tiko
agent:
  economy:
    enabled: true
    downgrade_ratio: 42
providers:
  mock:
    type: mock
''');
      expect(c.economy.downgradeRatio, 1.0);
    });

    test('nilai invalid: fallback default tanpa gagal parse', () {
      final c = _cfg('''
profile: test
workspace: /tmp/ws
data_dir: /tmp/ws/.tiko
agent:
  economy:
    enabled: "bukan-bool"
    downgrade_ratio: "bukan-angka"
    local_provider: 123
providers:
  mock:
    type: mock
''');
      expect(c.economy.enabled, isFalse);
      expect(c.economy.downgradeRatio, 0.8);
      expect(c.economy.localProvider, isNull);
    });
  });

  group('Wiring runtime (F14)', () {
    test('router ekonomi terpasang: downgrade aktif saat kredit mendekati limit',
        () async {
      final temp = await Directory.systemTemp.createTempSync('economy-wiring');
      addTearDown(() => temp.deleteSync(recursive: true));
      final configDir = Directory(p.join(temp.path, 'config'))..createSync();
      final config = File(p.join(configDir.path, 'agent.yaml'));
      await config.writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: cloud_mock
  chat:
    cloud_mock:
      type: mock
    lokal_mock:
      type: mock
agent:
  daily_credit_limit_usd: 10
  economy:
    enabled: true
    downgrade_ratio: 0.8
    local_provider: lokal_mock
''');
      final rt = await TikoRuntime.create(configPath: config.path);
      addTearDown(rt.close);

      // Di bawah ambang (8 dari 10): cloud dipakai.
      rt.credits.recordCost(7.0);
      final before = await rt.routeExplain('halo');
      expect(before['provider_id'], 'cloud_mock');

      // Melewati ambang: turun ke lokal.
      rt.credits.recordCost(1.5);
      final after = await rt.routeExplain('halo');
      expect(after['provider_id'], 'lokal_mock');
    });

    test('economy off (default): tidak ada downgrade', () async {
      final temp = await Directory.systemTemp.createTempSync('economy-off');
      addTearDown(() => temp.deleteSync(recursive: true));
      final configDir = Directory(p.join(temp.path, 'config'))..createSync();
      final config = File(p.join(configDir.path, 'agent.yaml'));
      await config.writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: cloud_mock
  chat:
    cloud_mock:
      type: mock
    lokal_mock:
      type: mock
agent:
  daily_credit_limit_usd: 10
''');
      final rt = await TikoRuntime.create(configPath: config.path);
      addTearDown(rt.close);
      rt.credits.recordCost(9.9);
      final explain = await rt.routeExplain('halo');
      expect(explain['provider_id'], 'cloud_mock');
    });
  });
}
