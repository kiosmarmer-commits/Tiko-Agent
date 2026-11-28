import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

class _MockProvider extends LlmProvider {
  _MockProvider(this.pid);

  final String pid;

  @override
  String get id => pid;

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: true, streaming: false);

  @override
  Stream<LlmEvent> chat(ChatRequest req) => const Stream.empty();
}

void main() {
  Session session() => Session(id: 's', channel: 'cli', userKey: 'u');

  Future<RouteDecision> routeOf(String text) {
    final router = Router(
      providers: {'mock': _MockProvider('mock')},
      defaultProviderId: 'mock',
    );
    return router.route(text, session());
  }

  test('permintaan prediksi pasar -> needTools=true', () async {
    final d = await routeOf('prediksi bitcoin hari ini pakai RSI');
    expect(d.needTools, isTrue, reason: d.reason);
  });

  test('kata kunci prediksi lain -> needTools=true', () async {
    for (final text in [
      'tolong backtest strategi ini',
      'hitung ukuran posisi dan stop loss',
      'simulasi monte carlo untuk harga ETH',
      'analisis pasar saham BBRI',
      'apakah pasar sekarang bullish atau bearish',
      'proyeksi harga 30 hari ke depan',
    ]) {
      final d = await routeOf(text);
      expect(d.needTools, isTrue, reason: '"$text" -> ${d.reason}');
    }
  });

  test('percakapan santai tetap needTools=false', () async {
    final d = await routeOf('Halo, apa kabar?');
    expect(d.needTools, isFalse, reason: d.reason);
  });
}
