import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketagent/api.dart';
import 'package:pocketagent/connectors.dart';
import 'package:pocketagent/git.dart';
import 'package:pocketagent/models.dart';
import 'package:pocketagent/presets.dart';
import 'package:pocketagent/tools.dart';
import 'package:pocketagent/workspace.dart';

class MockTransport implements HttpTransport {
  MockTransport(this.handler);
  final ({int status, String body}) Function(String method, Uri url, Object? body)
      handler;
  final List<({String method, Uri url, Object? body})> calls = [];

  @override
  Future<({int status, String body})> get(
      Uri url, Map<String, String> headers) async {
    calls.add((method: 'GET', url: url, body: null));
    return handler('GET', url, null);
  }

  @override
  Future<({int status, String body})> postJson(
      Uri url, Map<String, String> headers, Object body) async {
    calls.add((method: 'POST', url: url, body: body));
    return handler('POST', url, body);
  }

  @override
  Stream<String> postJsonStream(
      Uri url, Map<String, String> headers, Object body) async* {
    calls.add((method: 'POST', url: url, body: body));
    final res = handler('POST', url, body);
    if (res.status >= 400) {
      throw ApiError(friendlyHttpError(res.status, res.body),
          statusCode: res.status);
    }
    // Emit in small chunks to prove SSE parsing handles splits.
    for (var i = 0; i < res.body.length; i += 7) {
      yield res.body.substring(
          i, i + 7 > res.body.length ? res.body.length : i + 7);
    }
  }
}

ProviderProfile profile(ApiKind kind) => ProviderProfile(
      id: 'p1',
      name: 'Test',
      kind: kind,
      baseUrl: 'https://api.example.com/v1',
      defaultModel: 'test-model',
    );

ChatRequest request(ApiKind kind) => ChatRequest(
      profile: profile(kind),
      apiKey: 'sk-test',
      model: 'test-model',
      systemPrompt: 'Be helpful.',
      messages: [ChatMessage(id: '1', role: 'user', content: 'Hi')],
      tools: const [
        ToolDef(
          name: 'calculator',
          description: 'calc',
          parameters: {
            'type': 'object',
            'properties': {
              'expression': {'type': 'string'}
            },
            'required': ['expression'],
          },
        ),
      ],
    );

void main() {
  group('calculator', () {
    test('precedence and parentheses', () {
      expect(evalExpression('2+3*4'), 14);
      expect(evalExpression('(2+3)*4'), 20);
    });
    test('functions and powers', () {
      expect(evalExpression('sqrt(144)+2^3'), 20);
      expect(evalExpression('abs(-5)'), 5);
    });
    test('rejects garbage', () {
      expect(() => evalExpression('2+; rm -rf'), throwsFormatException);
    });
  });

  group('sandbox', () {
    test('normalizes paths', () {
      expect(sandboxPath('/a/./b.txt'), 'a/b.txt');
      expect(sandboxPath('a\\b.txt'), 'a/b.txt');
    });
    test('blocks traversal', () {
      expect(() => sandboxPath('../secret'), throwsA(anything));
      expect(() => sandboxPath('a/../../secret'), throwsA(anything));
    });
    test('secret and binary detection', () {
      expect(isSecretPath('.env'), isTrue);
      expect(isSecretPath('keys/prod.pem'), isTrue);
      expect(isSecretPath('lib/main.dart'), isFalse);
      expect(isBinaryPath('photo.png'), isTrue);
    });
  });

  group('diff', () {
    test('unified diff shows changes', () {
      final d = unifiedDiff('a\nb\nc', 'a\nB\nc', path: 'f.txt');
      expect(d, contains('-b'));
      expect(d, contains('+B'));
      expect(d, contains('--- a/f.txt'));
    });
    test('identical files have no +/- lines', () {
      final d = unifiedDiff('x\ny', 'x\ny');
      final body = d.split('\n').skip(2);
      expect(body.any((l) => l.startsWith('-') || l.startsWith('+')), isFalse);
    });
  });

  group('workspace + shell built-ins', () {
    late Directory tmp;
    late LocalWorkspaceFs fs;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('pocket_test');
      fs = LocalWorkspaceFs(tmp);
      await fs.writeText('src/main.js', 'console.log("hello TODO");\n');
      await fs.writeText('README.md', '# Demo\nTODO: ship it\n');
      await fs.writeText('.env', 'SECRET=1');
    });
    tearDown(() async => tmp.delete(recursive: true));

    test('tree excludes .git and lists files', () async {
      final tree = await fs.tree();
      expect(tree.map((e) => e.path), contains('src/main.js'));
    });
    test('search finds hits, skips secrets', () async {
      final hits = await searchWorkspace(fs, 'TODO');
      expect(hits.length, 2);
      final secretHits = await searchWorkspace(fs, 'SECRET');
      expect(secretHits, isEmpty);
    });
    test('shell ls/cat/grep/wc/head', () async {
      final shell = BuiltinShell(fs);
      expect(await shell.run('ls'), contains('README.md'));
      expect(await shell.run('cat README.md'), contains('Demo'));
      expect(await shell.run('grep TODO'), contains('src/main.js:1'));
      expect(await shell.run('wc README.md'), contains('words'));
      expect(await shell.run('head -n 1 README.md'), '# Demo');
    });
    test('shell write commands + cd sandbox', () async {
      final shell = BuiltinShell(fs);
      expect(shell.isWriteCommand('rm x'), isTrue);
      expect(shell.isWriteCommand('ls'), isFalse);
      await shell.run('mkdir docs');
      await shell.run('touch docs/a.md');
      expect(await fs.exists('docs/a.md'), isTrue);
      expect(await shell.run('cd ../..'), contains('/'));
      expect(shell.cwd, isNot(contains('..')));
    });
    test('validate json/yaml', () async {
      await fs.writeText('a.json', '{"x":1}');
      await fs.writeText('b.yaml', 'x: [1,2');
      final shell = BuiltinShell(fs);
      expect(await shell.run('validate a.json'), contains('Valid JSON'));
      expect(await shell.run('validate b.yaml'), contains('Invalid'));
    });
    test('zip round trip', () async {
      final shell = BuiltinShell(fs);
      expect(await shell.run('zip out.zip README.md'), contains('Wrote'));
      await fs.delete('README.md');
      expect(await shell.run('unzip out.zip'), contains('Extracted 1'));
      expect(await fs.readText('README.md'), contains('Demo'));
    });
  });

  group('SSE + adapters (mock HTTP)', () {
    test('sseData parses split chunks', () async {
      final out = await sseData(
              Stream.fromIterable(['da', 'ta: {"a"', ':1}\n\ndata: [DONE]\n']))
          .toList();
      expect(out, ['{"a":1}', '[DONE]']);
    });

    test('OpenAI-compatible streaming text + tool call + usage', () async {
      final transport = MockTransport((method, url, body) => (
            status: 200,
            body: 'data: {"choices":[{"delta":{"content":"Hel"}}]}\n'
                'data: {"choices":[{"delta":{"content":"lo","tool_calls":[{"index":0,"id":"c1","function":{"name":"calculator","arguments":"{\\"expression\\":"}}]}}]}\n'
                'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"2+2\\"}"}}]}}],"usage":{"prompt_tokens":10,"completion_tokens":5}}\n'
                'data: [DONE]\n',
          ));
      final events =
          await AiApi(transport: transport).streamChat(request(ApiKind.openAiCompatible)).toList();
      expect(events.whereType<TextDelta>().map((e) => e.text).join(), 'Hello');
      final calls = events.whereType<ToolCallsReady>().single.calls;
      expect(calls.single.name, 'calculator');
      expect(calls.single.arguments['expression'], '2+2');
      expect(events.whereType<UsageEvent>().single.inputTokens, 10);
      // Custom headers / auth were sent to the user-configured host only.
      expect(transport.calls.single.url.host, 'api.example.com');
    });

    test('Anthropic streaming text + tool_use', () async {
      final transport = MockTransport((method, url, body) => (
            status: 200,
            body: 'data: {"type":"message_start","message":{"usage":{"input_tokens":7}}}\n'
                'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}\n'
                'data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t1","name":"calculator"}}\n'
                'data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\\"expression\\":\\"3*3\\"}"}}\n'
                'data: {"type":"message_delta","usage":{"output_tokens":4}}\n',
          ));
      final events =
          await AiApi(transport: transport).streamChat(request(ApiKind.anthropic)).toList();
      expect(events.whereType<TextDelta>().single.text, 'Hi');
      expect(events.whereType<ToolCallsReady>().single.calls.single.arguments['expression'], '3*3');
      expect(events.whereType<UsageEvent>().single.outputTokens, 4);
    });

    test('Gemini streaming text + functionCall', () async {
      final transport = MockTransport((method, url, body) => (
            status: 200,
            body: 'data: {"candidates":[{"content":{"parts":[{"text":"Yo"}]}}],"usageMetadata":{"promptTokenCount":3,"candidatesTokenCount":2}}\n'
                'data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"calculator","args":{"expression":"1+1"}}}]}}]}\n',
          ));
      final events =
          await AiApi(transport: transport).streamChat(request(ApiKind.gemini)).toList();
      expect(events.whereType<TextDelta>().single.text, 'Yo');
      expect(events.whereType<ToolCallsReady>().single.calls.single.name, 'calculator');
    });

    test('friendly errors', () {
      expect(friendlyHttpError(401, '{"error":{"message":"bad key"}}'),
          contains('bad key'));
      expect(friendlyHttpError(429, ''), contains('Rate limited'));
    });

    test('fetchModels parses OpenAI shape', () async {
      final transport = MockTransport((method, url, body) => (
            status: 200,
            body: '{"data":[{"id":"b-model"},{"id":"a-model"}]}',
          ));
      final models = await AiApi(transport: transport)
          .fetchModels(profile(ApiKind.openAiCompatible), 'k');
      expect(models, ['a-model', 'b-model']);
    });

    test('presets cover required providers + custom', () {
      final ids = providerPresets.map((p) => p.id).toSet();
      expect(
          ids,
          containsAll([
            'openai', 'anthropic', 'gemini', 'openrouter', 'groq',
            'deepseek', 'mistral', 'xai', 'together', 'perplexity',
            'ollama', 'custom',
          ]));
    });
  });

  group('GitHub connector (mock HTTP)', () {
    test('repos, contents, commit flow, PR, actions', () async {
      final transport = MockTransport((method, url, body) {
        final path = url.path;
        if (path == '/user') return (status: 200, body: '{"login":"rafixbo"}');
        if (path == '/user/repos') {
          return (status: 200, body: '[{"full_name":"rafixbo/x","private":false,"stargazers_count":1}]');
        }
        if (path.contains('/contents/')) {
          return (status: 200, body: jsonEncode({
            'content': base64Encode(utf8.encode('hello')),
            'sha': 'abc',
          }));
        }
        if (path.contains('/git/ref/heads/')) {
          return (status: 200, body: '{"object":{"sha":"headsha"}}');
        }
        if (path.contains('/git/commits/headsha')) {
          return (status: 200, body: '{"tree":{"sha":"treesha"}}');
        }
        if (path.endsWith('/git/blobs')) {
          return (status: 201, body: '{"sha":"blobsha"}');
        }
        if (path.endsWith('/git/trees')) {
          return (status: 201, body: '{"sha":"newtree"}');
        }
        if (path.endsWith('/git/commits')) {
          return (status: 201, body: '{"sha":"newcommit"}');
        }
        if (path.contains('/pulls')) {
          return (status: 201, body: '{"html_url":"https://github.com/x/y/pull/1","number":1}');
        }
        if (path.contains('/actions/runs')) {
          return (status: 200, body: '{"workflow_runs":[{"id":9,"name":"Build","status":"completed","conclusion":"success"}]}');
        }
        if (path.contains('/dispatches')) return (status: 204, body: '');
        return (status: 200, body: '{}');
      });
      final gh = GitHubClient(token: 'tok', transport: transport);
      expect((await gh.me())['login'], 'rafixbo');
      expect((await gh.myRepos()).single['full_name'], 'rafixbo/x');
      expect((await gh.getFile('o', 'r', 'a.txt')).content, 'hello');
      final sha = await gh.commitFiles(
          'o', 'r', 'main', {'a.txt': 'new'}, 'feat: x');
      expect(sha, 'newcommit');
      final pr = await gh.createPull('o', 'r', 't', 'feat', 'main', 'b');
      expect(pr['number'], 1);
      expect((await gh.listWorkflowRuns('o', 'r')).single['conclusion'],
          'success');
      await gh.dispatchWorkflow('o', 'r', 'build.yml', 'main');
      // Every request went to api.github.com with the token.
      expect(transport.calls.every((c) => c.url.host == 'api.github.com'),
          isTrue);
    });

    test('secret payload shape', () {
      final gh = GitHubClient(token: 't', transport: MockTransport((m, u, b) => (status: 200, body: '{}')));
      expect(gh.secretPayload('enc', 'kid'),
          {'encrypted_value': 'enc', 'key_id': 'kid'});
    });

    test('workflow templates are valid-shaped YAML with artifact upload', () {
      for (final name in WorkflowTemplates.templateNames) {
        final yaml = WorkflowTemplates.byName(name);
        expect(yaml, contains('workflow_dispatch'));
        expect(yaml, contains('upload-artifact'));
        expect(yaml, contains('ubuntu-latest'));
      }
      expect(WorkflowTemplates.flutterAndroid(), contains('flutter build apk'));
    });

    test('fix loop state machine', () {
      final loop = FixLoop(maxRounds: 2);
      loop.onDispatch();
      expect(loop.onFinished(success: false), isTrue);
      loop.onDispatch();
      expect(loop.onFinished(success: false), isFalse);
      expect(loop.phase, FixLoopPhase.exhausted);
      final loop2 = FixLoop();
      loop2.onDispatch();
      expect(loop2.onFinished(success: true), isFalse);
      expect(loop2.phase, FixLoopPhase.succeeded);
    });

    test('logTail keeps the error context', () {
      final log = '${List.generate(300, (i) => 'line $i').join('\n')}\nError: build failed\nlast line';
      final tail = logTail(log);
      expect(tail, contains('Error: build failed'));
      expect(tail.split('\n').length, lessThanOrEqualTo(130));
    });
  });

  group('MCP + REST connectors (mock)', () {
    test('MCP initialize, tools/list, tools/call', () async {
      final transport = MockTransport((method, url, body) {
        final rpc = body as Map<String, dynamic>;
        return switch (rpc['method']) {
          'initialize' => (status: 200, body: '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-03-26"}}'),
          'tools/list' => (status: 200, body: '{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"echo","description":"Echo","inputSchema":{"type":"object","properties":{"text":{"type":"string"}}}}]}}'),
          'tools/call' => (status: 200, body: '{"jsonrpc":"2.0","id":3,"result":{"content":[{"type":"text","text":"hello back"}]}}'),
          _ => (status: 400, body: '{}'),
        };
      });
      final client = McpClient(url: 'https://mcp.example.com', transport: transport);
      await client.initialize();
      final tools = await client.listTools('Test MCP');
      expect(tools.single.name, 'mcp__echo');
      expect(tools.single.source, 'Test MCP');
      expect(await client.callTool('mcp__echo', {'text': 'hi'}), 'hello back');
    });

    test('OpenAPI parsing', () {
      final ops = RestConnector.parseOpenApi({
        'paths': {
          '/users': {
            'get': {'summary': 'List users'},
            'post': {'summary': 'Create user'},
          }
        }
      });
      expect(ops.length, 2);
      expect(ops.first.method, 'GET');
    });

    test('approval modes', () {
      final c = ConnectorConfig(
          id: 'c', name: 'x', kind: ConnectorKind.github, baseUrl: '');
      expect(c.needsApprovalForWrite, isTrue);
      expect(c.needsApprovalForRead, isFalse);
      c.approvalMode = ApprovalMode.alwaysAsk;
      expect(c.needsApprovalForRead, isTrue);
      c.approvalMode = ApprovalMode.autoAll;
      expect(c.needsApprovalForWrite, isFalse);
    });
  });

  group('pkg manager', () {
    test('index parsing + checksum install + remove', () async {
      final tmp = await Directory.systemTemp.createTemp('pkg_test');
      addTearDown(() => tmp.delete(recursive: true));
      final script = utf8.encode('#!/system/bin/sh\necho hi\n');
      final sha = sha256.convert(script).toString();
      final mgr = PkgManager(
        prefix: Directory('${tmp.path}/prefix'),
        fetch: (url) async => script,
      );
      final index = PkgManager.parseIndex(jsonEncode({
        'packages': [
          {
            'name': 'hello',
            'version': '1.0.0',
            'description': 'hi',
            'url': 'https://example.com/hello',
            'sha256': sha,
            'type': 'script',
          }
        ]
      }));
      expect(index.single['name'], 'hello');
      final out = await mgr.install(index.single);
      expect(out, contains('Installed hello'));
      expect(await File('${tmp.path}/prefix/bin/hello').exists(), isTrue);
      expect(await mgr.listInstalled(), contains('hello'));
      await mgr.remove('hello');
      expect(await mgr.listInstalled(), contains('No packages'));
    });

    test('checksum mismatch is refused', () async {
      final tmp = await Directory.systemTemp.createTemp('pkg_test2');
      addTearDown(() => tmp.delete(recursive: true));
      final mgr = PkgManager(
        prefix: Directory('${tmp.path}/prefix'),
        fetch: (url) async => utf8.encode('tampered'),
      );
      expect(
        () => mgr.install({
          'name': 'evil',
          'version': '1',
          'url': 'https://example.com/evil',
          'sha256': 'deadbeef',
          'type': 'script',
        }),
        throwsStateError,
      );
    });
  });

  group('terminal + ANSI', () {
    test('ANSI parser strips codes and keeps colors', () {
      final spans = parseAnsi('\x1B[32mgreen\x1B[0m plain \x1B[1;31mbold red\x1B[0m');
      expect(spans.map((s) => s.text).join(), 'green plain bold red');
      expect(spans.first.color, 32);
      expect(spans.last.bold, isTrue);
    });
    test('shell tokenizer handles quotes', () {
      final shell = BuiltinShell(LocalWorkspaceFs(Directory.systemTemp));
      expect(shell.tokenize('grep "hello world" src'),
          ['grep', 'hello world', 'src']);
    });
  });

  group('built-in git reading', () {
    test('status/diff/log on a hand-built repo', () async {
      final tmp = await Directory.systemTemp.createTemp('git_test');
      addTearDown(() => tmp.delete(recursive: true));
      final fs = LocalWorkspaceFs(tmp);
      await fs.writeText('a.txt', 'hello\n');
      // Loose blob + commit objects.
      Future<String> writeObject(String type, String content) async {
        final raw = utf8.encode('$type ${utf8.encode(content).length}\x00$content');
        final sha = sha1.convert(raw).toString();
        final dir = Directory('${tmp.path}/.git/objects/${sha.substring(0, 2)}');
        await dir.create(recursive: true);
        await File('${dir.path}/${sha.substring(2)}')
            .writeAsBytes(ZLibEncoder().convert(raw));
        return sha;
      }

      final blobSha = await writeObject('blob', 'hello\n');
      final commitSha = await writeObject('commit',
          'tree ${'0' * 40}\nauthor Rafi <r@example.com> 0 +0000\n\nfirst commit\n');
      await fs.writeText('.git/HEAD', 'ref: refs/heads/main\n');
      await fs.writeText('.git/refs/heads/main', '$commitSha\n');
      // Index v2 with one entry for a.txt.
      final name = utf8.encode('a.txt');
      final entryLen = 62 + name.length;
      final padded = ((entryLen + 8) ~/ 8) * 8;
      final index = List<int>.filled(12 + padded + 20, 0);
      index.setRange(0, 4, utf8.encode('DIRC'));
      index[7] = 2; // version
      index[11] = 1; // entry count
      final shaBytes = <int>[];
      for (var i = 0; i < blobSha.length; i += 2) {
        shaBytes.add(int.parse(blobSha.substring(i, i + 2), radix: 16));
      }
      index.setRange(12 + 40, 12 + 60, shaBytes);
      index[12 + 61] = name.length;
      index.setRange(12 + 62, 12 + 62 + name.length, name);
      await File('${tmp.path}/.git/index').writeAsBytes(index);

      final repo = GitRepo(fs);
      expect(await repo.branch(), 'main');
      expect(await repo.statusText(), contains('clean'));
      await fs.writeText('a.txt', 'hello world\n');
      final status = await repo.status();
      expect(status.modified, ['a.txt']);
      expect(await repo.diffText(), contains('+hello world'));
      final log = await repo.log();
      expect(log.single.message, 'first commit');
    });

    test('commit message generator', () {
      expect(generateCommitMessage(changedPaths: ['README.md']),
          startsWith('docs'));
      expect(generateCommitMessage(changedPaths: ['test/a_test.dart']),
          startsWith('test'));
      expect(generateCommitMessage(changedPaths: ['lib/a.dart']),
          startsWith('feat'));
    });
  });

  group('models round-trip', () {
    test('provider/agent/chat JSON', () {
      final p = profile(ApiKind.anthropic);
      expect(ProviderProfile.fromJson(p.toJson()).kind, ApiKind.anthropic);
      final chat = Chat(id: 'c', title: 't', agentId: 'a', messages: [
        ChatMessage(id: 'm', role: 'user', content: 'hi'),
      ]);
      expect(Chat.fromJson(chat.toJson()).messages.single.content, 'hi');
    });
  });
}
