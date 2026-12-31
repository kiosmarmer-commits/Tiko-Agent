import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

const _search = ToolSpec(
  name: 'tool_search',
  description: 'Cari tool',
  inputSchema: {'type': 'object'},
);
const _calc = ToolSpec(
  name: 'calc',
  description: 'Hitung',
  inputSchema: {'type': 'object'},
);
const _web = ToolSpec(
  name: 'web_search',
  description: 'Cari web',
  inputSchema: {'type': 'object'},
);

AgentContext _context({Set<String>? filter}) => AgentContext(
      messages: const [ChatMessage(role: 'user', content: 'cari tool')],
      tools: const [_search],
      session: Session(id: 's', channel: 'test', userKey: 'u'),
      toolFilter: filter,
    );

void main() {
  test('tool_search schema dimuat ke request berikutnya dengan filter', () {
    final context = _context(filter: {'tool_search', 'calc'});
    final call = const ToolCall(id: 'search-1', name: 'tool_search', args: {});
    final next = context.withToolResult(
      call,
      const ToolResult(
        callId: 'search-1',
        content: 'schema',
        discoveredTools: [_calc, _web],
      ),
    );

    expect(next.tools.map((tool) => tool.name), ['tool_search', 'calc']);
    expect(next.toRequest().tools.map((tool) => tool.name), ['tool_search', 'calc']);
    expect(next.recentToolCalls.single.id, 'search-1');
  });

  test('tanpa filter eksplisit schema baru tidak membuka tool di luar daftar', () {
    final context = _context();
    final call = const ToolCall(id: 'search-1', name: 'tool_search', args: {});
    final next = context.withToolResult(
      call,
      const ToolResult(
        callId: 'search-1',
        content: 'schema',
        discoveredTools: [_calc],
      ),
    );

    expect(next.tools.map((tool) => tool.name), ['tool_search']);
  });

  test('parallel results memakai satu assistant message dan ID masing-masing', () {
    final context = _context(filter: {'tool_search', 'calc'});
    final first = const ToolCall(id: 'a', name: 'calc', args: {});
    final second = const ToolCall(id: 'b', name: 'web_search', args: {});
    final next = context.withToolResults([
      (
        call: first,
        result: const ToolResult(
          callId: 'a',
          content: '2',
          discoveredTools: [_calc],
        ),
      ),
      (
        call: second,
        result: const ToolResult(callId: 'b', content: 'hasil web'),
      ),
    ]);

    final assistant = next.messages.where((message) => message.role == 'assistant');
    expect(assistant, hasLength(1));
    expect(assistant.single.toolCalls!.map((call) => call.id), ['a', 'b']);
    final toolMessages = next.messages.where((message) => message.role == 'tool').toList();
    expect(toolMessages.map((message) => message.toolCallId), ['a', 'b']);
    expect(toolMessages.map((message) => message.name), ['calc', 'web_search']);
    expect(next.tools.map((tool) => tool.name), ['tool_search', 'calc']);
    expect(next.recentToolCalls.map((call) => call.id), ['a', 'b']);
  });

  test('request non-tool membuang tool calls dan pesan tool', () {
    const request = ChatRequest(
      messages: [
        ChatMessage(role: 'user', content: 'hitung'),
        ChatMessage(
          role: 'assistant',
          content: '',
          toolCalls: [ToolCall(id: 'a', name: 'calc', args: {})],
        ),
        ChatMessage(
          role: 'assistant',
          content: 'jawaban teks',
          toolCalls: [ToolCall(id: 'b', name: 'calc', args: {})],
        ),
        ChatMessage(
          role: 'tool',
          content: '2',
          toolCallId: 'a',
          name: 'calc',
        ),
      ],
      tools: [_calc],
      toolChoice: 'required',
    );

    final cleaned = request.withoutToolCalling();

    expect(cleaned.tools, isEmpty);
    expect(cleaned.toolChoice, isNull);
    expect(cleaned.messages.map((message) => message.role), [
      'user',
      'assistant',
    ]);
    expect(cleaned.messages.last.content, 'jawaban teks');
    expect(cleaned.messages.last.toolCalls, isNull);
  });
}
