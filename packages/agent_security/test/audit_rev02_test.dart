import 'package:agent_security/src/shell_policy.dart';
import 'package:test/test.dart';

void main() {
  test('opsi global git ditolak meski allowlist berisi git saja', () {
    final policy = ShellPolicy(
      allowlist: const [
        ['git'],
      ],
    );
    expect(policy.check('git -c core.pager=id log'), isNotNull);
    expect(policy.check('git --exec-path=/tmp status'), isNotNull);
    expect(policy.check('git status'), isNull);
  });
}
