import 'dart:convert';

import 'package:agent_core/agent_core.dart';

/// Serializer untuk keluarga API Chat Completions yang kompatibel dengan
/// OpenAI. Dipakai bersama supaya tools dan korelasi tool result tidak
/// hilang pada adapter provider yang berbeda.
List<Map<String, dynamic>> openAiCompatMessages(
  Iterable<ChatMessage> messages, {
  String Function(String role)? roleMapper,
}) =>
    [
      for (final message in messages)
        {
          'role': roleMapper == null ? message.role : roleMapper(message.role),
          'content': message.content,
          if (message.toolCallId != null)
            'tool_call_id': message.toolCallId,
          if (message.name != null) 'name': message.name,
          if (message.toolCalls != null && message.toolCalls!.isNotEmpty)
            'tool_calls': [
              for (final call in message.toolCalls!)
                {
                  'id': call.id,
                  'type': 'function',
                  'function': {
                    'name': call.name,
                    'arguments': jsonEncode(call.args),
                  },
                },
            ],
        },
    ];

List<Map<String, dynamic>> openAiCompatTools(Iterable<ToolSpec> tools) => [
  for (final tool in tools)
    {
      'type': 'function',
      'function': {
        'name': tool.name,
        'description': tool.description,
        'parameters': tool.inputSchema,
      },
    },
];

void addOpenAiCompatToolFields(
  Map<String, dynamic> body,
  ChatRequest request,
) {
  if (request.tools.isNotEmpty) {
    body['tools'] = openAiCompatTools(request.tools);
  }
  if (request.toolChoice != null) {
    body['tool_choice'] = request.toolChoice;
  }
}
