import 'package:agent_providers/src/credential_pool.dart';
import 'package:agent_providers/src/openai_compat.dart';
import 'package:test/test.dart';

void main() {
  test('credential pool didahulukan dari apiKey tunggal', () async {
    final provider = OpenAiCompatProvider(
      id: 'x',
      baseUrl: 'http://127.0.0.1:1/v1',
      model: 'm',
      apiKey: 'tunggal',
      credentialPool: CredentialPool(['pool-1', 'pool-2']),
    );
    expect(await provider.resolveKey(), 'pool-1');
  });
}
