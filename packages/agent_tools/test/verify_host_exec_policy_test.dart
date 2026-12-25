import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late Session session;

  setUp(() {
    root = Directory.systemTemp.createTempSync('tiko_host_exec_policy_');
    session = Session(id: 'host-exec-policy', channel: 'test', userKey: 'u');
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  ToolContext context() =>
      ToolContext(session: session, workspacePath: root.path);

  test('default operator policy denies verify_project host execution', () async {
    final marker = File('${root.path}/must-not-run');
    final tools = createBuiltinTools(workspaceRoot: root.path);
    final verify = tools.firstWhere((tool) => tool.spec.name == 'verify_project');
    final result = await verify.run({'cmd': 'touch ${marker.path}'}, context());
    expect(result.isError, isTrue);
    expect(marker.existsSync(), isFalse);
  });

  test('explicit allowHostExec opt-in enables verify_project execution', () async {
    final marker = File('${root.path}/operator-opt-in');
    final tools = createBuiltinTools(workspaceRoot: root.path, allowHostExec: true);
    final verify = tools.firstWhere((tool) => tool.spec.name == 'verify_project');
    final result = await verify.run({'cmd': 'touch ${marker.path}'}, context());
    expect(result.isError, isFalse);
    expect(marker.existsSync(), isTrue);
  });
}
