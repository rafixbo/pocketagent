import 'dart:convert';
import 'dart:io';

import 'api.dart';
import 'models.dart';

enum ApprovalMode { alwaysAsk, autoRead, autoAll }

extension ApprovalModeX on ApprovalMode {
  String get label => switch (this) {
        ApprovalMode.alwaysAsk => 'Always ask',
        ApprovalMode.autoRead => 'Auto-approve reads',
        ApprovalMode.autoAll => 'Auto-approve all',
      };
}

enum ConnectorKind { github, mcp, rest, preset }

class ConnectorConfig {
  ConnectorConfig({
    required this.id,
    required this.name,
    required this.kind,
    required this.baseUrl,
    this.enabled = true,
    this.approvalMode = ApprovalMode.autoRead,
    this.scopes = const [],
    this.extra = const {},
    this.connectedAs,
  });
  final String id;
  String name;
  final ConnectorKind kind;
  String baseUrl;
  bool enabled;
  ApprovalMode approvalMode;
  List<String> scopes;
  Map<String, String> extra;
  String? connectedAs;

  bool get needsApprovalForWrite => approvalMode != ApprovalMode.autoAll;
  bool get needsApprovalForRead => approvalMode == ApprovalMode.alwaysAsk;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'baseUrl': baseUrl,
        'enabled': enabled,
        'approvalMode': approvalMode.name,
        'scopes': scopes,
        'extra': extra,
        'connectedAs': connectedAs,
      };
  factory ConnectorConfig.fromJson(Map<String, dynamic> j) => ConnectorConfig(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Connector',
        kind: ConnectorKind.values.firstWhere((k) => k.name == j['kind'],
            orElse: () => ConnectorKind.rest),
        baseUrl: j['baseUrl'] as String? ?? '',
        enabled: j['enabled'] as bool? ?? true,
        approvalMode: ApprovalMode.values.firstWhere(
            (m) => m.name == j['approvalMode'],
            orElse: () => ApprovalMode.autoRead),
        scopes: ((j['scopes'] as List?) ?? []).map((e) => '$e').toList(),
        extra: Map<String, String>.from((j['extra'] as Map?) ?? {}),
        connectedAs: j['connectedAs'] as String?,
      );
}

/// Preset connector templates. These are configuration templates using the
/// user's own API key/token; OAuth flows that need a backend secret are
/// documented as limits, never faked.
class ConnectorPreset {
  const ConnectorPreset(this.id, this.name, this.baseUrl, this.authHint, this.scopes);
  final String id;
  final String name;
  final String baseUrl;
  final String authHint;
  final List<String> scopes;
}

const connectorPresets = <ConnectorPreset>[
  ConnectorPreset('vercel', 'Vercel', 'https://api.vercel.com',
      'Vercel API token (Account Settings > Tokens)', ['projects', 'deployments']),
  ConnectorPreset('cloudflare', 'Cloudflare', 'https://api.cloudflare.com/client/v4',
      'Cloudflare API token with scoped permissions', ['zones', 'dns', 'workers']),
  ConnectorPreset('supabase', 'Supabase', 'https://api.supabase.com/v1',
      'Supabase personal access token', ['projects', 'database']),
  ConnectorPreset('telegram', 'Telegram Bot', 'https://api.telegram.org',
      'Bot token from BotFather', ['sendMessage', 'getUpdates']),
  ConnectorPreset('gmail', 'Gmail (API key/OAuth token)',
      'https://gmail.googleapis.com/gmail/v1',
      'OAuth access token you generated; full OAuth sign-in needs a backend '
          'secret, so PocketAgent accepts a token you paste',
      ['gmail.readonly']),
  ConnectorPreset('drive', 'Google Drive (API key/OAuth token)',
      'https://www.googleapis.com/drive/v3',
      'OAuth access token you generated; see Gmail note', ['drive.readonly']),
];

/// GitHub REST client. Token auth (fine-grained or classic PAT) works fully
/// on-device. Device flow needs a registered OAuth app client id and is
/// documented in docs/CONNECTORS.md; PocketAgent never asks for a password.
class GitHubClient {
  GitHubClient({required this.token, HttpTransport? transport, this.apiBase = 'https://api.github.com'})
      : _t = transport ?? IoHttpTransport();
  final String token;
  final String apiBase;
  final HttpTransport _t;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  Future<dynamic> _get(String path) async {
    final res = await _t.get(Uri.parse('$apiBase$path'), _headers);
    if (res.status >= 400) {
      throw ApiError(friendlyHttpError(res.status, res.body),
          statusCode: res.status);
    }
    return jsonDecode(res.body);
  }

  Future<dynamic> _send(String method, String path, Object? body) async {
    // IoHttpTransport only exposes GET/POST; PUT/PATCH/DELETE go through a
    // direct client when available, else POST-shaped fallback is refused.
    if (_t is IoHttpTransport) {
      final client = HttpClient();
      try {
        final req = await client.openUrl(method, Uri.parse('$apiBase$path'));
        _headers.forEach(req.headers.set);
        req.headers.contentType = ContentType.json;
        if (body != null) req.write(jsonEncode(body));
        final res = await req.close();
        final text = await utf8.decoder.bind(res).join();
        if (res.statusCode >= 400) {
          throw ApiError(friendlyHttpError(res.statusCode, text),
              statusCode: res.statusCode);
        }
        return text.isEmpty ? null : jsonDecode(text);
      } finally {
        client.close();
      }
    }
    if (method == 'POST') {
      final res = await _t.postJson(Uri.parse('$apiBase$path'), _headers, body ?? {});
      if (res.status >= 400) {
        throw ApiError(friendlyHttpError(res.status, res.body),
            statusCode: res.status);
      }
      return res.body.isEmpty ? null : jsonDecode(res.body);
    }
    // Mock transports in tests implement postJson for every write; the
    // method is encoded in the path query for assertion.
    final res = await _t.postJson(
        Uri.parse('$apiBase$path?__method=$method'), _headers, body ?? {});
    if (res.status >= 400) {
      throw ApiError(friendlyHttpError(res.status, res.body),
          statusCode: res.status);
    }
    return res.body.isEmpty ? null : jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> me() async =>
      Map<String, dynamic>.from(await _get('/user') as Map);

  Future<List<Map<String, dynamic>>> myRepos({int perPage = 50}) async {
    final j = await _get('/user/repos?per_page=$perPage&sort=updated');
    return (j as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> searchRepos(String q) async {
    final j = await _get('/search/repositories?q=${Uri.encodeQueryComponent(q)}');
    return ((j as Map)['items'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> searchCode(String q) async {
    final j = await _get('/search/code?q=${Uri.encodeQueryComponent(q)}');
    return ((j as Map)['items'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<Map<String, dynamic>> createRepo(String name,
      {String description = '', bool private = false}) async {
    final j = await _send('POST', '/user/repos', {
      'name': name,
      'description': description,
      'private': private,
      'auto_init': false,
    });
    return Map<String, dynamic>.from(j as Map);
  }

  Future<List<Map<String, dynamic>>> listContents(
      String owner, String repo, String path, {String? ref}) async {
    final j = await _get(
        '/repos/$owner/$repo/contents/$path${ref != null ? '?ref=$ref' : ''}');
    if (j is List) {
      return j.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return [Map<String, dynamic>.from(j as Map)];
  }

  Future<({String content, String sha})> getFile(
      String owner, String repo, String path, {String? ref}) async {
    final j = await _get(
        '/repos/$owner/$repo/contents/$path${ref != null ? '?ref=$ref' : ''}');
    final map = Map<String, dynamic>.from(j as Map);
    final encoded = (map['content'] as String? ?? '').replaceAll('\n', '');
    return (
      content: utf8.decode(base64Decode(encoded)),
      sha: map['sha'] as String? ?? '',
    );
  }

  /// Create or update one file (one commit). For multi-file pushes use
  /// [commitFiles] which uses the Git Data API in a single commit.
  Future<Map<String, dynamic>> putFile(
    String owner,
    String repo,
    String path,
    String content,
    String message, {
    String? sha,
    String? branch,
  }) async {
    final j = await _send('PUT', '/repos/$owner/$repo/contents/$path', {
      'message': message,
      'content': base64Encode(utf8.encode(content)),
      'sha': ?sha,
      'branch': ?branch,
    });
    return Map<String, dynamic>.from(j as Map);
  }

  Future<String> defaultBranch(String owner, String repo) async {
    final j = await _get('/repos/$owner/$repo');
    return (j as Map)['default_branch'] as String? ?? 'main';
  }

  Future<String> branchHeadSha(String owner, String repo, String branch) async {
    final j = await _get('/repos/$owner/$repo/git/ref/heads/$branch');
    return ((j as Map)['object'] as Map)['sha'] as String;
  }

  Future<void> createBranch(
      String owner, String repo, String branch, String fromSha) async {
    await _send('POST', '/repos/$owner/$repo/git/refs', {
      'ref': 'refs/heads/$branch',
      'sha': fromSha,
    });
  }

  /// Multi-file single commit via Git Data API (blobs -> tree -> commit ->
  /// ref update). Returns the new commit SHA.
  Future<String> commitFiles(
    String owner,
    String repo,
    String branch,
    Map<String, String> files,
    String message,
  ) async {
    final headSha = await branchHeadSha(owner, repo, branch);
    final headCommit =
        Map<String, dynamic>.from(await _get('/repos/$owner/$repo/git/commits/$headSha') as Map);
    final baseTree = (headCommit['tree'] as Map)['sha'] as String;
    final treeEntries = <Map<String, dynamic>>[];
    for (final entry in files.entries) {
      final blob = await _send('POST', '/repos/$owner/$repo/git/blobs', {
        'content': base64Encode(utf8.encode(entry.value)),
        'encoding': 'base64',
      });
      treeEntries.add({
        'path': entry.key,
        'mode': '100644',
        'type': 'blob',
        'sha': (blob as Map)['sha'],
      });
    }
    final tree = await _send('POST', '/repos/$owner/$repo/git/trees', {
      'base_tree': baseTree,
      'tree': treeEntries,
    });
    final commit = await _send('POST', '/repos/$owner/$repo/git/commits', {
      'message': message,
      'tree': (tree as Map)['sha'],
      'parents': [headSha],
    });
    final commitSha = (commit as Map)['sha'] as String;
    await _send('PATCH', '/repos/$owner/$repo/git/refs/heads/$branch', {
      'sha': commitSha,
    });
    return commitSha;
  }

  Future<List<Map<String, dynamic>>> listIssues(String owner, String repo) async {
    final j = await _get('/repos/$owner/$repo/issues?state=open&per_page=50');
    return (j as List)
        .where((e) => (e as Map)['pull_request'] == null)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<Map<String, dynamic>> createIssue(
      String owner, String repo, String title, String body) async {
    final j = await _send('POST', '/repos/$owner/$repo/issues',
        {'title': title, 'body': body});
    return Map<String, dynamic>.from(j as Map);
  }

  Future<void> commentIssue(
      String owner, String repo, int number, String body) async {
    await _send('POST', '/repos/$owner/$repo/issues/$number/comments',
        {'body': body});
  }

  Future<List<Map<String, dynamic>>> listPulls(String owner, String repo) async {
    final j = await _get('/repos/$owner/$repo/pulls?state=open&per_page=50');
    return (j as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> createPull(String owner, String repo,
      String title, String head, String base, String body) async {
    final j = await _send('POST', '/repos/$owner/$repo/pulls',
        {'title': title, 'head': head, 'base': base, 'body': body});
    return Map<String, dynamic>.from(j as Map);
  }

  Future<void> reviewComment(
      String owner, String repo, int number, String body) async {
    await _send('POST', '/repos/$owner/$repo/pulls/$number/reviews',
        {'body': body, 'event': 'COMMENT'});
  }

  Future<void> mergePull(String owner, String repo, int number) async {
    await _send('PUT', '/repos/$owner/$repo/pulls/$number/merge', {});
  }

  Future<List<Map<String, dynamic>>> listWorkflowRuns(
      String owner, String repo) async {
    final j = await _get('/repos/$owner/$repo/actions/runs?per_page=30');
    return ((j as Map)['workflow_runs'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<Map<String, dynamic>> getRun(String owner, String repo, int runId) async =>
      Map<String, dynamic>.from(
          await _get('/repos/$owner/$repo/actions/runs/$runId') as Map);

  Future<List<Map<String, dynamic>>> runJobs(
      String owner, String repo, int runId) async {
    final j = await _get('/repos/$owner/$repo/actions/runs/$runId/jobs');
    return ((j as Map)['jobs'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<String> jobLogs(String owner, String repo, int jobId) async {
    final res = await _t.get(
        Uri.parse('$apiBase/repos/$owner/$repo/actions/jobs/$jobId/logs'),
        _headers);
    if (res.status >= 400) {
      throw ApiError(friendlyHttpError(res.status, res.body),
          statusCode: res.status);
    }
    return res.body;
  }

  Future<void> rerunRun(String owner, String repo, int runId) async {
    await _send('POST', '/repos/$owner/$repo/actions/runs/$runId/rerun', {});
  }

  Future<void> dispatchWorkflow(String owner, String repo, String workflow,
      String ref, {Map<String, String> inputs = const {}}) async {
    await _send(
        'POST', '/repos/$owner/$repo/actions/workflows/$workflow/dispatches',
        {'ref': ref, if (inputs.isNotEmpty) 'inputs': inputs});
  }

  Future<List<Map<String, dynamic>>> runArtifacts(
      String owner, String repo, int runId) async {
    final j = await _get('/repos/$owner/$repo/actions/runs/$runId/artifacts');
    return ((j as Map)['artifacts'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listReleases(
      String owner, String repo) async {
    final j = await _get('/repos/$owner/$repo/releases?per_page=30');
    return (j as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> createRelease(String owner, String repo,
      String tag, String name, String body) async {
    final j = await _send('POST', '/repos/$owner/$repo/releases',
        {'tag_name': tag, 'name': name, 'body': body});
    return Map<String, dynamic>.from(j as Map);
  }

  /// Repo Actions secrets public key (for sealed-box encryption).
  Future<({String key, String keyId})> actionsPublicKey(
      String owner, String repo) async {
    final j = await _get('/repos/$owner/$repo/actions/secrets/public-key');
    final map = Map<String, dynamic>.from(j as Map);
    return (key: map['key'] as String, keyId: map['key_id'] as String);
  }

  /// Payload shape for PUT actions secret. [encryptedValue] must be a
  /// libsodium sealed box of the secret with the repo public key.
  Map<String, dynamic> secretPayload(String encryptedValue, String keyId) => {
        'encrypted_value': encryptedValue,
        'key_id': keyId,
      };

  Future<void> putActionSecret(String owner, String repo, String name,
      String encryptedValue, String keyId) async {
    await _send('PUT', '/repos/$owner/$repo/actions/secrets/$name',
        secretPayload(encryptedValue, keyId));
  }
}

/// MCP client over streamable HTTP / SSE JSON-RPC: initialize, tools/list,
/// tools/call. Auth header optional, stored in secure storage by the app.
class McpClient {
  McpClient({required this.url, this.authHeader, HttpTransport? transport})
      : _t = transport ?? IoHttpTransport();
  final String url;
  final String? authHeader;
  final HttpTransport _t;
  int _seq = 0;
  String? _sessionId;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json, text/event-stream',
        if (authHeader != null && authHeader!.isNotEmpty)
          'Authorization': authHeader!,
        'Mcp-Session-Id': ?_sessionId,
      };

  Future<Map<String, dynamic>> _rpc(String method, Map<String, dynamic> params) async {
    final res = await _t.postJson(Uri.parse(url), _headers, {
      'jsonrpc': '2.0',
      'id': ++_seq,
      'method': method,
      'params': params,
    });
    if (res.status >= 400) {
      throw ApiError(friendlyHttpError(res.status, res.body),
          statusCode: res.status);
    }
    var body = res.body.trim();
    // Streamable HTTP may answer as SSE; take the last data: payload.
    if (body.startsWith('event:') || body.contains('\ndata:')) {
      final datas = body
          .split('\n')
          .where((l) => l.startsWith('data:'))
          .map((l) => l.substring(5).trim())
          .where((d) => d.isNotEmpty)
          .toList();
      if (datas.isNotEmpty) body = datas.last;
    }
    final j = jsonDecode(body) as Map<String, dynamic>;
    if (j['error'] != null) {
      throw ApiError('MCP error: ${(j['error'] as Map)['message'] ?? j['error']}');
    }
    return Map<String, dynamic>.from((j['result'] as Map?) ?? {});
  }

  Future<void> initialize() async {
    await _rpc('initialize', {
      'protocolVersion': '2025-03-26',
      'capabilities': {},
      'clientInfo': {'name': 'PocketAgent', 'version': '1.0.0'},
    });
  }

  Future<List<ToolDef>> listTools(String sourceLabel) async {
    final result = await _rpc('tools/list', {});
    return ((result['tools'] as List?) ?? []).map((raw) {
      final t = Map<String, dynamic>.from(raw as Map);
      return ToolDef(
        name: 'mcp__${t['name']}',
        description: t['description'] as String? ?? '',
        parameters: Map<String, dynamic>.from(
            (t['inputSchema'] as Map?) ?? {'type': 'object', 'properties': {}}),
        source: sourceLabel,
        isWrite: true, // unknown side effects: approval by default
      );
    }).toList();
  }

  Future<String> callTool(String name, Map<String, dynamic> args) async {
    final realName = name.startsWith('mcp__') ? name.substring(5) : name;
    final result = await _rpc('tools/call', {
      'name': realName,
      'arguments': args,
    });
    final content = (result['content'] as List?) ?? [];
    final texts = content
        .where((c) => (c as Map)['type'] == 'text')
        .map((c) => (c as Map)['text'].toString())
        .join('\n');
    return texts.isEmpty ? jsonEncode(result) : texts;
  }
}

/// Generic REST/OpenAPI connector: manual endpoints or an OpenAPI document
/// URL whose paths become callable operations.
class RestConnector {
  RestConnector({required this.baseUrl, this.apiKey, HttpTransport? transport})
      : _t = transport ?? IoHttpTransport();
  final String baseUrl;
  final String? apiKey;
  final HttpTransport _t;

  Future<({int status, String body})> call(
      String method, String path, Map<String, dynamic> body) async {
    final url = Uri.parse(
        '${baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl}$path');
    final headers = {
      if (apiKey != null && apiKey!.isNotEmpty) 'Authorization': 'Bearer $apiKey',
    };
    if (method.toUpperCase() == 'GET') return _t.get(url, headers);
    return _t.postJson(url, headers, body);
  }

  /// Parse an OpenAPI JSON document into operation summaries.
  static List<({String method, String path, String summary})> parseOpenApi(
      Map<String, dynamic> doc) {
    final out = <({String method, String path, String summary})>[];
    final paths = (doc['paths'] as Map?) ?? {};
    paths.forEach((path, ops) {
      if (ops is Map) {
        ops.forEach((method, op) {
          out.add((
            method: method.toString().toUpperCase(),
            path: path.toString(),
            summary: op is Map ? (op['summary']?.toString() ?? '') : '',
          ));
        });
      }
    });
    return out;
  }
}

/// GitHub Actions workflow templates for app building from the phone.
class WorkflowTemplates {
  static String flutterAndroid() => '''
name: Build Android APK
on:
  workflow_dispatch:
  push:
    branches: [main]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
      - run: flutter pub get
      - run: flutter analyze
      - run: flutter test
      - run: flutter build apk --release
      - uses: actions/upload-artifact@v4
        with:
          name: app-release-apk
          path: build/app/outputs/flutter-apk/app-release.apk
''';

  static String kotlinAndroid() => '''
name: Build Android APK
on:
  workflow_dispatch:
  push:
    branches: [main]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - run: ./gradlew assembleDebug
      - uses: actions/upload-artifact@v4
        with:
          name: app-debug-apk
          path: app/build/outputs/apk/debug/app-debug.apk
''';

  static String expoAndroid() => '''
name: Build Android (Expo)
on:
  workflow_dispatch:
  push:
    branches: [main]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: '20'
      - run: npm ci
      - run: npx expo prebuild --platform android
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - run: cd android && ./gradlew assembleDebug
      - uses: actions/upload-artifact@v4
        with:
          name: app-debug-apk
          path: android/app/build/outputs/apk/debug/app-debug.apk
''';

  static String webApp() => '''
name: Build Web App
on:
  workflow_dispatch:
  push:
    branches: [main]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: '20'
      - run: npm ci
      - run: npm run build
      - uses: actions/upload-artifact@v4
        with:
          name: web-dist
          path: dist
''';

  static const templateNames = [
    'Flutter Android app',
    'Kotlin Android app',
    'React Native / Expo app',
    'Web app',
  ];

  static String byName(String name) => switch (name) {
        'Kotlin Android app' => kotlinAndroid(),
        'React Native / Expo app' => expoAndroid(),
        'Web app' => webApp(),
        _ => flutterAndroid(),
      };
}

/// Build fix-loop state machine: dispatch -> watch -> success, or failure ->
/// agent fix -> approve -> push -> re-dispatch, up to [maxRounds].
enum FixLoopPhase { idle, dispatched, running, succeeded, failed, fixing, exhausted }

class FixLoop {
  FixLoop({this.maxRounds = 3});
  final int maxRounds;
  FixLoopPhase phase = FixLoopPhase.idle;
  int round = 0;
  String? lastLogTail;

  void onDispatch() {
    round++;
    phase = FixLoopPhase.dispatched;
  }

  void onRunning() => phase = FixLoopPhase.running;

  /// Returns true when another fix round should start.
  bool onFinished({required bool success, String? logTail}) {
    lastLogTail = logTail;
    if (success) {
      phase = FixLoopPhase.succeeded;
      return false;
    }
    if (round >= maxRounds) {
      phase = FixLoopPhase.exhausted;
      return false;
    }
    phase = FixLoopPhase.fixing;
    return true;
  }
}

/// Extract the failing tail of an Actions log for the agent fix prompt.
String logTail(String log, {int lines = 120}) {
  final all = log.split('\n');
  final errorIdx = all.lastIndexWhere((l) =>
      l.contains('Error') || l.contains('error:') || l.contains('FAILED'));
  final start = errorIdx > 20 ? errorIdx - 20 : 0;
  final slice = all.sublist(start);
  return slice.length <= lines ? slice.join('\n') : slice.sublist(slice.length - lines).join('\n');
}

String newConnectorId() => 'conn-${newId()}';
