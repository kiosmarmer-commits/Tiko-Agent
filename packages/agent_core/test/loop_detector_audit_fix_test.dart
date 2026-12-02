import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

ToolCall _call(String name, Map<String, dynamic> args) =>
    ToolCall(id: 'c${args.hashCode}', name: name, args: args);

void main() {
  test('3 panggilan identik berurutan tetap terdeteksi', () {
    final d = LoopDetector();
    final calls = [
      _call('search', {'q': 'a'}),
      _call('search', {'q': 'a'}),
      _call('search', {'q': 'a'}),
    ];
    expect(d.isLooping(calls), isTrue);
  });

  test('pola A-B-A-B terdeteksi (tidak lagi lolos)', () {
    final d = LoopDetector();
    final calls = [
      _call('search', {'q': 'a'}),
      _call('open', {'f': 'b'}),
      _call('search', {'q': 'a'}),
      _call('open', {'f': 'b'}),
    ];
    expect(d.isLooping(calls), isTrue,
        reason: 'retry bolak-balik dua tool adalah pola gagal umum yang '
            'sebelumnya lolos deteksi');
  });

  test('pola A-B-A-C tidak dianggap loop', () {
    final d = LoopDetector();
    final calls = [
      _call('search', {'q': 'a'}),
      _call('open', {'f': 'b'}),
      _call('search', {'q': 'a'}),
      _call('read', {'f': 'c'}),
    ];
    expect(d.isLooping(calls), isFalse);
  });

  test('progres normal (semua unik) tidak dianggap loop', () {
    final d = LoopDetector();
    final calls = [
      _call('search', {'q': 'a'}),
      _call('open', {'f': 'b'}),
      _call('read', {'f': 'c'}),
      _call('edit', {'f': 'd'}),
    ];
    expect(d.isLooping(calls), isFalse);
  });
}
