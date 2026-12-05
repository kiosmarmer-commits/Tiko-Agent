#!/usr/bin/env python3
"""Small MCP stdio fixture: standard JSONL, legacy and modern protocol eras."""
import json
import sys

MODERN = '--modern' in sys.argv[1:]


def read_message():
    line = sys.stdin.buffer.readline()
    if not line:
        return None
    if len(line) > 1024 * 1024:
        raise ValueError('message too large')
    return json.loads(line.decode('utf-8'))


def write_message(msg):
    body = json.dumps(msg, separators=(',', ':')).encode('utf-8')
    if len(body) > 1024 * 1024:
        raise ValueError('message too large')
    sys.stdout.buffer.write(body + b'\n')
    sys.stdout.buffer.flush()


def error(id_, code, message, data=None):
    result = {'jsonrpc': '2.0', 'id': id_, 'error': {'code': code, 'message': message}}
    if data is not None:
        result['error']['data'] = data
    write_message(result)


def main():
    while True:
        msg = read_message()
        if msg is None:
            break
        method = msg.get('method')
        id_ = msg.get('id')
        params = msg.get('params') or {}
        if method == 'server/discover':
            if not MODERN:
                error(id_, -32601, 'Method not found')
                continue
            meta = params.get('_meta') or {}
            if meta.get('io.modelcontextprotocol/protocolVersion') != '2026-07-28':
                error(id_, -32022, 'Unsupported protocol version', {
                    'supported': ['2026-07-28'], 'requested': meta.get('io.modelcontextprotocol/protocolVersion')
                })
                continue
            write_message({
                'jsonrpc': '2.0', 'id': id_,
                'result': {
                    'resultType': 'complete',
                    'supportedVersions': ['2026-07-28'],
                    'capabilities': {'tools': {}},
                    '_meta': {'io.modelcontextprotocol/serverInfo': {'name': 'modern-mock', 'version': '1.0'}},
                },
            })
        elif method == 'initialize':
            if MODERN:
                error(id_, -32601, 'Method not found')
                continue
            write_message({
                'jsonrpc': '2.0', 'id': id_,
                'result': {
                    'protocolVersion': '2025-11-25',
                    'capabilities': {'tools': {}},
                    'serverInfo': {'name': 'legacy-mock', 'version': '0.1'},
                },
            })
        elif method == 'notifications/initialized':
            pass
        elif method == 'tools/list':
            if MODERN and (params.get('_meta') or {}).get('io.modelcontextprotocol/protocolVersion') != '2026-07-28':
                error(id_, -32022, 'Unsupported protocol version', {'supported': ['2026-07-28']})
                continue
            write_message({
                'jsonrpc': '2.0', 'id': id_,
                'result': {'tools': [
                    {'name': 'ping', 'description': 'Return pong', 'inputSchema': {'type': 'object', 'properties': {}}},
                    {'name': 'echo', 'description': 'Echo text', 'inputSchema': {
                        'type': 'object', 'properties': {'text': {'type': 'string'}}, 'required': ['text']
                    }},
                    {'name': 'report', 'description': 'Structured report with progress', 'inputSchema': {'type': 'object', 'properties': {}}},
                    {'name': 'ask_me', 'description': 'Triggers elicitation/create then echoes the action', 'inputSchema': {'type': 'object', 'properties': {}}},
                    {'name': 'roots_probe', 'description': 'Calls roots/list on the client and echoes the roots', 'inputSchema': {'type': 'object', 'properties': {}}},
                ]},
            })
        elif method == 'prompts/list':
            write_message({
                'jsonrpc': '2.0', 'id': id_,
                'result': {'prompts': [
                    {'name': 'greet', 'description': 'Sapa user',
                     'arguments': [{'name': 'who', 'required': False}]},
                    {'name': 'plain', 'description': 'Tanpa argumen'},
                ]},
            })
        elif method == 'prompts/get':
            name = params.get('name')
            args = params.get('arguments') or {}
            if name == 'greet':
                write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                    'description': 'Sapa user',
                    'messages': [{'role': 'user', 'content': {
                        'type': 'text', 'text': f"Halo {args.get('who', 'dunia')}"}}],
                }})
            elif name == 'plain':
                write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                    'messages': [{'role': 'assistant', 'content': {
                        'type': 'text', 'text': 'Halo juga'}}],
                }})
            else:
                error(id_, -32602, 'Unknown prompt')
        elif method == 'tasks/get':
            task_id = params.get('taskId')
            write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                'taskId': task_id, 'status': 'completed'}})
        elif method == 'tools/call':
            if MODERN and (params.get('_meta') or {}).get('io.modelcontextprotocol/protocolVersion') != '2026-07-28':
                error(id_, -32022, 'Unsupported protocol version', {'supported': ['2026-07-28']})
                continue
            name = params.get('name')
            arguments = params.get('arguments') or {}
            task_mode = isinstance(params.get('task'), dict)
            if name == 'ping':
                text = 'pong'
            elif name == 'echo':
                text = arguments.get('text', '')
                if task_mode:
                    # Ekstensi Tasks: server mengantrikan eksekusi asinkron.
                    write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                        'content': [{'type': 'text', 'text': 'queued'}], 'isError': False,
                        'task': {'taskId': 'task-123'},
                    }})
                    continue
            elif name == 'now':
                text = 'done'
                if task_mode:
                    # Server menyelesaikan sinkron meski mode task diminta.
                    write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                        'content': [{'type': 'text', 'text': 'done'}], 'isError': False,
                        'structuredContent': {'ok': True},
                    }})
                    continue
            elif name == 'report':
                token = (params.get('_meta') or {}).get('progressToken')
                if token:
                    write_message({'jsonrpc': '2.0', 'method': 'notifications/progress', 'params': {
                        'progressToken': token, 'progress': 1, 'total': 2, 'message': 'menghitung'}})
                    write_message({'jsonrpc': '2.0', 'method': 'notifications/progress', 'params': {
                        'progressToken': token, 'progress': 2, 'total': 2, 'message': 'selesai'}})
                write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                    'content': [{'type': 'text', 'text': 'laporan'}], 'isError': False,
                    'structuredContent': {'total': 3, 'items': ['a', 'b']},
                }})
                continue
            elif name == 'roots_probe':
                write_message({'jsonrpc': '2.0', 'id': 'roots-1', 'method': 'roots/list', 'params': {}})
                reply = read_message()
                roots = []
                if reply and reply.get('id') == 'roots-1':
                    roots = ((reply.get('result') or {}).get('roots')) or []
                write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                    'content': [{'type': 'text', 'text': json.dumps(roots)}], 'isError': False,
                }})
                continue
            elif name == 'ask_me':
                write_message({'jsonrpc': '2.0', 'id': 'elic-1', 'method': 'elicitation/create', 'params': {
                    'message': 'Izinkan akses?', 'requestedSchema': {'type': 'object'}}})
                reply = read_message()
                action = 'no-reply'
                if reply and reply.get('id') == 'elic-1':
                    action = (reply.get('result') or {}).get('action', 'unknown')
                write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                    'content': [{'type': 'text', 'text': f'elicitation:{action}'}], 'isError': False,
                }})
                continue
            else:
                write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                    'content': [{'type': 'text', 'text': f'unknown tool {name}'}], 'isError': True,
                }})
                continue
            write_message({'jsonrpc': '2.0', 'id': id_, 'result': {
                'content': [{'type': 'text', 'text': text}], 'isError': False,
            }})
        elif id_ is not None:
            error(id_, -32601, f'Method not found: {method}')


if __name__ == '__main__':
    main()
