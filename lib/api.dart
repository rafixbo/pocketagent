import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// One tool the model may call. [parameters] is a JSON Schema object.
class ToolDef {
  const ToolDef({
    required this.name,
    required this.description,
    required this.parameters,
    this.source = 'built-in',
    this.isWrite = false,
  });
  final String name;
  final String description;
  final Map<String, dynamic> parameters;
  final String source;
  final bool isWrite;
}

class ApiToolCall {
  ApiToolCall({required this.id, required this.name, required this.arguments});
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
}

sealed class ApiEvent {}

class TextDelta extends ApiEvent {
  TextDelta(this.text);
  final String text;
}

class ToolCallsReady extends ApiEvent {
  ToolCallsReady(this.calls);
  final List<ApiToolCall> calls;
}

class UsageEvent extends ApiEvent {
  UsageEvent(this.inputTokens, this.outputTokens);
  final int inputTokens;
  final int outputTokens;
}

class ApiError extends ApiEvent {
  ApiError(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Minimal HTTP abstraction so adapters are unit-testable with mocks.
abstract class HttpTransport {
  Future<({int status, String body})> get(
      Uri url, Map<String, String> headers);
  Future<({int status, String body})> postJson(
      Uri url, Map<String, String> headers, Object body);
  Stream<String> postJsonStream(
      Uri url, Map<String, String> headers, Object body);
}

class IoHttpTransport implements HttpTransport {
  IoHttpTransport({HttpClient? client}) : _client = client ?? HttpClient();
  final HttpClient _client;

  @override
  Future<({int status, String body})> get(
      Uri url, Map<String, String> headers) async {
    final req = await _client.getUrl(url);
    headers.forEach(req.headers.set);
    final res = await req.close();
    return (status: res.statusCode, body: await utf8.decoder.bind(res).join());
  }

  @override
  Future<({int status, String body})> postJson(
      Uri url, Map<String, String> headers, Object body) async {
    final req = await _client.postUrl(url);
    headers.forEach(req.headers.set);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
    final res = await req.close();
    return (status: res.statusCode, body: await utf8.decoder.bind(res).join());
  }

  @override
  Stream<String> postJsonStream(
      Uri url, Map<String, String> headers, Object body) async* {
    final req = await _client.postUrl(url);
    headers.forEach(req.headers.set);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
    final res = await req.close();
    if (res.statusCode >= 400) {
      final text = await utf8.decoder.bind(res).join();
      throw ApiError(friendlyHttpError(res.statusCode, text),
          statusCode: res.statusCode);
    }
    yield* utf8.decoder.bind(res);
  }
}

String friendlyHttpError(int status, String body) {
  var detail = body.trim();
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      detail = (j['error'] is Map
              ? (j['error']['message'] ?? j['error'])
              : (j['message'] ?? j['error'] ?? detail))
          .toString();
    }
  } catch (_) {}
  if (detail.length > 400) detail = '${detail.substring(0, 400)}…';
  return switch (status) {
    401 || 403 => 'Authentication failed ($status). Check the API key. $detail',
    404 => 'Not found ($status). Check base URL and model name. $detail',
    429 => 'Rate limited ($status). Wait or switch provider/model. $detail',
    >= 500 => 'Provider server error ($status). Try again shortly. $detail',
    _ => 'Request failed ($status). $detail',
  };
}

/// Parses a Server-Sent Events byte/text stream into `data:` payloads.
Stream<String> sseData(Stream<String> chunks) async* {
  var buffer = '';
  await for (final chunk in chunks) {
    buffer += chunk;
    while (true) {
      final idx = buffer.indexOf('\n');
      if (idx < 0) break;
      final line = buffer.substring(0, idx).trimRight();
      buffer = buffer.substring(idx + 1);
      if (line.startsWith('data:')) {
        final data = line.substring(5).trim();
        if (data.isNotEmpty) yield data;
      }
    }
  }
  final tail = buffer.trim();
  if (tail.startsWith('data:')) yield tail.substring(5).trim();
}

class ChatRequest {
  ChatRequest({
    required this.profile,
    required this.apiKey,
    required this.model,
    required this.systemPrompt,
    required this.messages,
    this.tools = const [],
  });
  final ProviderProfile profile;
  final String apiKey;
  final String model;
  final String systemPrompt;
  final List<ChatMessage> messages;
  final List<ToolDef> tools;
}

String _trimSlash(String s) => s.endsWith('/') ? s.substring(0, s.length - 1) : s;

class AiApi {
  AiApi({HttpTransport? transport}) : _t = transport ?? IoHttpTransport();
  final HttpTransport _t;

  Map<String, String> _headers(ProviderProfile p, String key) {
    final h = <String, String>{...p.customHeaders};
    switch (p.kind) {
      case ApiKind.openAiCompatible:
        if (key.isNotEmpty) h['Authorization'] = 'Bearer $key';
      case ApiKind.anthropic:
        h['x-api-key'] = key;
        h['anthropic-version'] = '2023-06-01';
      case ApiKind.gemini:
        if (key.isNotEmpty) h['x-goog-api-key'] = key;
    }
    return h;
  }

  /// Fetch model ids where the provider supports it. Throws [ApiError].
  Future<List<String>> fetchModels(ProviderProfile p, String key) async {
    final base = _trimSlash(p.baseUrl);
    final Uri url = switch (p.kind) {
      ApiKind.openAiCompatible => Uri.parse('$base/models'),
      ApiKind.anthropic => Uri.parse('$base/v1/models'),
      ApiKind.gemini => Uri.parse('$base/v1beta/models'),
    };
    final res = await _t.get(url, _headers(p, key));
    if (res.status >= 400) {
      throw ApiError(friendlyHttpError(res.status, res.body),
          statusCode: res.status);
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (j['data'] ?? j['models'] ?? []) as List;
    return list
        .map((e) => ((e as Map)['id'] ?? e['name'] ?? '').toString()
            .replaceFirst('models/', ''))
        .where((s) => s.isNotEmpty)
        .toList()
      ..sort();
  }

  /// Connection test: model list first, tiny chat as fallback.
  Future<String> testConnection(ProviderProfile p, String key, String model) async {
    try {
      final models = await fetchModels(p, key);
      return 'Connected. ${models.length} models visible'
          '${model.isNotEmpty && models.contains(model) ? ', "$model" available' : ''}.';
    } on ApiError {
      if (model.isEmpty) rethrow;
      // Some compatible endpoints have no /models; try a 1-token chat.
      final events = streamChat(ChatRequest(
        profile: p,
        apiKey: key,
        model: model,
        systemPrompt: '',
        messages: [
          ChatMessage(id: 't', role: 'user', content: 'Reply with: ok')
        ],
      ));
      await for (final ev in events) {
        if (ev is ApiError) throw ev;
        if (ev is TextDelta) return 'Connected (chat test passed).';
      }
      rethrow;
    }
  }

  Stream<ApiEvent> streamChat(ChatRequest r) {
    return switch (r.profile.kind) {
      ApiKind.openAiCompatible => _openAiStream(r),
      ApiKind.anthropic => _anthropicStream(r),
      ApiKind.gemini => _geminiStream(r),
    };
  }

  // ---- OpenAI-compatible (OpenAI, OpenRouter, Groq, DeepSeek, Mistral,
  // xAI, Together, Perplexity, Ollama, any custom endpoint) ----
  Stream<ApiEvent> _openAiStream(ChatRequest r) async* {
    final base = _trimSlash(r.profile.baseUrl);
    final msgs = <Map<String, dynamic>>[];
    if (r.systemPrompt.isNotEmpty) {
      msgs.add({'role': 'system', 'content': r.systemPrompt});
    }
    for (final m in r.messages) {
      if (m.role == 'tool') {
        for (final tc in m.toolCalls) {
          msgs.add({
            'role': 'tool',
            'tool_call_id': tc.id,
            'content': tc.result ?? '',
          });
        }
        continue;
      }
      if (m.role == 'assistant' && m.toolCalls.isNotEmpty) {
        msgs.add({
          'role': 'assistant',
          'content': m.content.isEmpty ? null : m.content,
          'tool_calls': m.toolCalls
              .map((tc) => {
                    'id': tc.id,
                    'type': 'function',
                    'function': {
                      'name': tc.name,
                      'arguments': jsonEncode(tc.arguments),
                    },
                  })
              .toList(),
        });
        continue;
      }
      if (m.imageBase64 != null && m.role == 'user') {
        msgs.add({
          'role': 'user',
          'content': [
            {'type': 'text', 'text': m.content},
            {
              'type': 'image_url',
              'image_url': {
                'url': 'data:${m.imageMime ?? 'image/jpeg'};base64,${m.imageBase64}'
              },
            },
          ],
        });
      } else {
        msgs.add({'role': m.role, 'content': m.content});
      }
    }
    final body = <String, dynamic>{
      'model': r.model,
      'messages': msgs,
      'stream': true,
      'stream_options': {'include_usage': true},
      'temperature': r.profile.temperature,
      'max_tokens': r.profile.maxTokens,
      if (r.tools.isNotEmpty)
        'tools': r.tools
            .map((t) => {
                  'type': 'function',
                  'function': {
                    'name': t.name,
                    'description': t.description,
                    'parameters': t.parameters,
                  },
                })
            .toList(),
    };
    final calls = <int, ({String id, String name, String args})>{};
    try {
      await for (final data in sseData(_t.postJsonStream(
          Uri.parse('$base/chat/completions'),
          _headers(r.profile, r.apiKey),
          body))) {
        if (data == '[DONE]') break;
        final j = jsonDecode(data) as Map<String, dynamic>;
        final usage = j['usage'];
        if (usage is Map) {
          yield UsageEvent((usage['prompt_tokens'] as num?)?.toInt() ?? 0,
              (usage['completion_tokens'] as num?)?.toInt() ?? 0);
        }
        final choices = (j['choices'] as List?) ?? [];
        if (choices.isEmpty) continue;
        final delta = (choices.first as Map)['delta'] as Map? ?? {};
        final content = delta['content'];
        if (content is String && content.isNotEmpty) yield TextDelta(content);
        final tcs = (delta['tool_calls'] as List?) ?? [];
        for (final raw in tcs) {
          final tc = raw as Map;
          final idx = (tc['index'] as num?)?.toInt() ?? 0;
          final fn = (tc['function'] as Map?) ?? {};
          final prev = calls[idx];
          calls[idx] = (
            id: (tc['id'] as String?) ?? prev?.id ?? 'call_$idx',
            name: (fn['name'] as String?) ?? prev?.name ?? '',
            args: (prev?.args ?? '') + ((fn['arguments'] as String?) ?? ''),
          );
        }
      }
    } on ApiError catch (e) {
      yield e;
      return;
    } catch (e) {
      yield ApiError('Network error: $e');
      return;
    }
    if (calls.isNotEmpty) {
      yield ToolCallsReady(calls.values
          .where((c) => c.name.isNotEmpty)
          .map((c) => ApiToolCall(
                id: c.id,
                name: c.name,
                arguments: _safeJsonMap(c.args),
              ))
          .toList());
    }
  }

  // ---- Anthropic Messages API ----
  Stream<ApiEvent> _anthropicStream(ChatRequest r) async* {
    final base = _trimSlash(r.profile.baseUrl);
    final msgs = <Map<String, dynamic>>[];
    for (final m in r.messages) {
      if (m.role == 'tool') {
        msgs.add({
          'role': 'user',
          'content': m.toolCalls
              .map((tc) => {
                    'type': 'tool_result',
                    'tool_use_id': tc.id,
                    'content': tc.result ?? '',
                  })
              .toList(),
        });
        continue;
      }
      if (m.role == 'assistant' && m.toolCalls.isNotEmpty) {
        msgs.add({
          'role': 'assistant',
          'content': [
            if (m.content.isNotEmpty) {'type': 'text', 'text': m.content},
            ...m.toolCalls.map((tc) => {
                  'type': 'tool_use',
                  'id': tc.id,
                  'name': tc.name,
                  'input': tc.arguments,
                }),
          ],
        });
        continue;
      }
      if (m.imageBase64 != null && m.role == 'user') {
        msgs.add({
          'role': 'user',
          'content': [
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': m.imageMime ?? 'image/jpeg',
                'data': m.imageBase64,
              },
            },
            {'type': 'text', 'text': m.content},
          ],
        });
      } else if (m.role == 'user' || m.role == 'assistant') {
        msgs.add({'role': m.role, 'content': m.content});
      }
    }
    final body = <String, dynamic>{
      'model': r.model,
      'max_tokens': r.profile.maxTokens,
      'temperature': r.profile.temperature,
      'stream': true,
      if (r.systemPrompt.isNotEmpty) 'system': r.systemPrompt,
      'messages': msgs,
      if (r.tools.isNotEmpty)
        'tools': r.tools
            .map((t) => {
                  'name': t.name,
                  'description': t.description,
                  'input_schema': t.parameters,
                })
            .toList(),
    };
    final blocks = <int, ({String id, String name, String json})>{};
    var inTok = 0, outTok = 0;
    try {
      await for (final data in sseData(_t.postJsonStream(
          Uri.parse('$base/v1/messages'), _headers(r.profile, r.apiKey), body))) {
        final j = jsonDecode(data) as Map<String, dynamic>;
        switch (j['type']) {
          case 'message_start':
            final u = (j['message'] as Map?)?['usage'] as Map?;
            inTok = (u?['input_tokens'] as num?)?.toInt() ?? 0;
          case 'content_block_start':
            final idx = (j['index'] as num?)?.toInt() ?? 0;
            final block = j['content_block'] as Map? ?? {};
            if (block['type'] == 'tool_use') {
              blocks[idx] = (
                id: block['id'] as String? ?? 'call_$idx',
                name: block['name'] as String? ?? '',
                json: '',
              );
            }
          case 'content_block_delta':
            final idx = (j['index'] as num?)?.toInt() ?? 0;
            final delta = j['delta'] as Map? ?? {};
            if (delta['type'] == 'text_delta') {
              final text = delta['text'] as String? ?? '';
              if (text.isNotEmpty) yield TextDelta(text);
            } else if (delta['type'] == 'input_json_delta') {
              final prev = blocks[idx];
              if (prev != null) {
                blocks[idx] = (
                  id: prev.id,
                  name: prev.name,
                  json: prev.json + (delta['partial_json'] as String? ?? ''),
                );
              }
            }
          case 'message_delta':
            final u = j['usage'] as Map?;
            outTok = (u?['output_tokens'] as num?)?.toInt() ?? outTok;
          case 'error':
            yield ApiError(friendlyHttpError(
                400, jsonEncode(j['error'] ?? j)));
            return;
        }
      }
    } on ApiError catch (e) {
      yield e;
      return;
    } catch (e) {
      yield ApiError('Network error: $e');
      return;
    }
    if (inTok > 0 || outTok > 0) yield UsageEvent(inTok, outTok);
    if (blocks.isNotEmpty) {
      yield ToolCallsReady(blocks.values
          .where((b) => b.name.isNotEmpty)
          .map((b) => ApiToolCall(
              id: b.id, name: b.name, arguments: _safeJsonMap(b.json)))
          .toList());
    }
  }

  // ---- Google Gemini ----
  Stream<ApiEvent> _geminiStream(ChatRequest r) async* {
    final base = _trimSlash(r.profile.baseUrl);
    final contents = <Map<String, dynamic>>[];
    for (final m in r.messages) {
      if (m.role == 'tool') {
        contents.add({
          'role': 'user',
          'parts': m.toolCalls
              .map((tc) => {
                    'functionResponse': {
                      'name': tc.name,
                      'response': {'result': tc.result ?? ''},
                    },
                  })
              .toList(),
        });
        continue;
      }
      if (m.role == 'assistant' && m.toolCalls.isNotEmpty) {
        contents.add({
          'role': 'model',
          'parts': [
            if (m.content.isNotEmpty) {'text': m.content},
            ...m.toolCalls.map((tc) => {
                  'functionCall': {'name': tc.name, 'args': tc.arguments},
                }),
          ],
        });
        continue;
      }
      contents.add({
        'role': m.role == 'assistant' ? 'model' : 'user',
        'parts': [
          if (m.imageBase64 != null)
            {
              'inlineData': {
                'mimeType': m.imageMime ?? 'image/jpeg',
                'data': m.imageBase64,
              },
            },
          {'text': m.content},
        ],
      });
    }
    final body = <String, dynamic>{
      'contents': contents,
      if (r.systemPrompt.isNotEmpty)
        'systemInstruction': {
          'parts': [
            {'text': r.systemPrompt}
          ]
        },
      'generationConfig': {
        'temperature': r.profile.temperature,
        'maxOutputTokens': r.profile.maxTokens,
      },
      if (r.tools.isNotEmpty)
        'tools': [
          {
            'functionDeclarations': r.tools
                .map((t) => {
                      'name': t.name,
                      'description': t.description,
                      'parameters': _geminiSchema(t.parameters),
                    })
                .toList(),
          }
        ],
    };
    final calls = <ApiToolCall>[];
    var callSeq = 0;
    try {
      await for (final data in sseData(_t.postJsonStream(
          Uri.parse(
              '$base/v1beta/models/${r.model}:streamGenerateContent?alt=sse'),
          _headers(r.profile, r.apiKey),
          body))) {
        final j = jsonDecode(data) as Map<String, dynamic>;
        final usage = j['usageMetadata'] as Map?;
        if (usage != null) {
          yield UsageEvent(
              (usage['promptTokenCount'] as num?)?.toInt() ?? 0,
              (usage['candidatesTokenCount'] as num?)?.toInt() ?? 0);
        }
        final candidates = (j['candidates'] as List?) ?? [];
        if (candidates.isEmpty) continue;
        final parts =
            (((candidates.first as Map)['content'] as Map?)?['parts']
                    as List?) ??
                [];
        for (final raw in parts) {
          final part = raw as Map;
          if (part['text'] is String && (part['text'] as String).isNotEmpty) {
            yield TextDelta(part['text'] as String);
          }
          final fc = part['functionCall'] as Map?;
          if (fc != null) {
            calls.add(ApiToolCall(
              id: 'gemini_call_${callSeq++}',
              name: fc['name'] as String? ?? '',
              arguments:
                  Map<String, dynamic>.from((fc['args'] as Map?) ?? {}),
            ));
          }
        }
      }
    } on ApiError catch (e) {
      yield e;
      return;
    } catch (e) {
      yield ApiError('Network error: $e');
      return;
    }
    if (calls.isNotEmpty) yield ToolCallsReady(calls);
  }
}

Map<String, dynamic> _safeJsonMap(String s) {
  if (s.trim().isEmpty) return {};
  try {
    final v = jsonDecode(s);
    if (v is Map) return Map<String, dynamic>.from(v);
  } catch (_) {}
  return {'_raw': s};
}

/// Gemini rejects some JSON-Schema keywords; strip the common ones.
Map<String, dynamic> _geminiSchema(Map<String, dynamic> schema) {
  final out = <String, dynamic>{};
  schema.forEach((k, v) {
    if (k == 'additionalProperties' || k == r'$schema') return;
    if (v is Map) {
      out[k] = _geminiSchema(Map<String, dynamic>.from(v));
    } else if (v is List) {
      out[k] = v
          .map((e) => e is Map
              ? _geminiSchema(Map<String, dynamic>.from(e))
              : e)
          .toList();
    } else {
      out[k] = v;
    }
  });
  return out;
}
