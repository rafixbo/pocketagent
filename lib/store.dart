import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'connectors.dart';
import 'git.dart';
import 'models.dart';
import 'presets.dart';
import 'tools.dart';
import 'workspace.dart';

typedef ApprovalCallback = Future<bool> Function(
    String title, String detail, bool isWrite);

class AppStore extends ChangeNotifier {
  AppStore({AiApi? api}) : api = api ?? AiApi();
  final AiApi api;
  final _secure = const FlutterSecureStorage();
  SharedPreferences? _prefs;

  List<ProviderProfile> providers = [];
  List<AgentPersona> agents = defaultAgents();
  List<Chat> chats = [];
  List<UsageRecord> usage = [];
  List<NoteItem> notes = [];
  List<TaskItem> tasks = [];
  List<PromptTemplate> prompts = defaultPrompts();
  List<WorkspaceInfo> workspaces = [];
  List<ConnectorConfig> connectors = [];
  List<Snapshot> snapshots = [];
  List<ActivityEntry> activity = [];
  final Map<String, String> _keys = {}; // provider/connector id -> secret
  String? activeWorkspaceId;
  String themeMode = 'dark'; // dark | light | system
  String language = 'en'; // en | bn
  String searchApiUrl = '';
  String pkgIndexUrl =
      'https://raw.githubusercontent.com/rafixbo/pocketagent/main/packages/index.json';
  Directory? appHome;
  bool loaded = false;

  WorkspaceInfo? get activeWorkspace {
    for (final w in workspaces) {
      if (w.id == activeWorkspaceId) return w;
    }
    return workspaces.isEmpty ? null : workspaces.first;
  }

  Directory get demoDir => Directory('${appHome!.path}/demo-workspace');
  Directory get prefixDir => Directory('${appHome!.path}/prefix');
  Directory get homeDir => Directory('${appHome!.path}/home');

  WorkspaceFs fsFor(WorkspaceInfo w) => w.isDemo
      ? LocalWorkspaceFs(demoDir)
      : SafWorkspaceFs(w.uri);

  WorkspaceFs? get activeFs {
    final w = activeWorkspace;
    return w == null ? null : fsFor(w);
  }

  String keyFor(String id) => _keys[id] ?? '';

  Future<void> load(Directory home) async {
    appHome = home;
    _prefs = await SharedPreferences.getInstance();
    List<T> decodeList<T>(
        String key, T Function(Map<String, dynamic>) fromJson) {
      final raw = _prefs!.getString(key);
      if (raw == null) return [];
      try {
        return (jsonDecode(raw) as List)
            .map((e) => fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {
        return [];
      }
    }

    providers = decodeList('providers', ProviderProfile.fromJson);
    final savedAgents = decodeList('agents', AgentPersona.fromJson);
    if (savedAgents.isNotEmpty) agents = savedAgents;
    chats = decodeList('chats', Chat.fromJson);
    usage = decodeList('usage', UsageRecord.fromJson);
    notes = decodeList('notes', NoteItem.fromJson);
    tasks = decodeList('tasks', TaskItem.fromJson);
    final savedPrompts = decodeList('prompts', PromptTemplate.fromJson);
    if (savedPrompts.isNotEmpty) prompts = savedPrompts;
    workspaces = decodeList('workspaces', WorkspaceInfo.fromJson);
    connectors = decodeList('connectors', ConnectorConfig.fromJson);
    snapshots = decodeList('snapshots', Snapshot.fromJson);
    activity = decodeList('activity', ActivityEntry.fromJson);
    activeWorkspaceId = _prefs!.getString('activeWorkspaceId');
    themeMode = _prefs!.getString('themeMode') ?? 'dark';
    language = _prefs!.getString('language') ?? 'en';
    searchApiUrl = _prefs!.getString('searchApiUrl') ?? '';
    pkgIndexUrl = _prefs!.getString('pkgIndexUrl') ?? pkgIndexUrl;

    if (workspaces.isEmpty) {
      final demo = WorkspaceInfo(
          id: 'ws-demo', name: 'Demo Project', uri: 'demo://', isDemo: true);
      workspaces = [demo];
      activeWorkspaceId = demo.id;
    }
    await seedDemoWorkspace(demoDir);
    await homeDir.create(recursive: true);
    await prefixDir.create(recursive: true);

    // Secrets live only in secure storage (Android Keystore backed).
    try {
      final all = await _secure.readAll();
      _keys.addAll(all);
    } catch (_) {
      // Secure storage unavailable (tests/desktop): keys stay in memory.
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> save() async {
    final p = _prefs;
    if (p == null) return;
    Future<void> put(String key, List<dynamic> items) =>
        p.setString(key, jsonEncode(items));
    await put('providers', providers.map((e) => e.toJson()).toList());
    await put('agents', agents.map((e) => e.toJson()).toList());
    await put('chats', chats.map((e) => e.toJson()).toList());
    await put('usage', usage.map((e) => e.toJson()).toList());
    await put('notes', notes.map((e) => e.toJson()).toList());
    await put('tasks', tasks.map((e) => e.toJson()).toList());
    await put('prompts', prompts.map((e) => e.toJson()).toList());
    await put('workspaces', workspaces.map((e) => e.toJson()).toList());
    await put('connectors', connectors.map((e) => e.toJson()).toList());
    await put('snapshots',
        snapshots.take(100).map((e) => e.toJson()).toList());
    await put(
        'activity', activity.take(300).map((e) => e.toJson()).toList());
    await p.setString('activeWorkspaceId', activeWorkspaceId ?? '');
    await p.setString('themeMode', themeMode);
    await p.setString('language', language);
    await p.setString('searchApiUrl', searchApiUrl);
    await p.setString('pkgIndexUrl', pkgIndexUrl);
    notifyListeners();
  }

  Future<void> setKey(String id, String secret) async {
    _keys[id] = secret;
    try {
      if (secret.isEmpty) {
        await _secure.delete(key: id);
      } else {
        await _secure.write(key: id, value: secret);
      }
    } catch (_) {}
  }

  void logActivity(String action, String detail) {
    activity.insert(
        0, ActivityEntry(at: DateTime.now(), action: action, detail: detail));
    if (activity.length > 300) activity = activity.take(300).toList();
  }

  ProviderProfile? providerById(String? id) {
    for (final p in providers) {
      if (p.id == id) return p;
    }
    return providers.isEmpty ? null : providers.first;
  }

  AgentPersona agentById(String id) {
    for (final a in agents) {
      if (a.id == id) return a;
    }
    return agents.first;
  }

  ConnectorConfig? connectorByKind(ConnectorKind kind) {
    for (final c in connectors) {
      if (c.kind == kind && c.enabled) return c;
    }
    return null;
  }

  GitHubClient? githubClient() {
    final c = connectorByKind(ConnectorKind.github);
    if (c == null) return null;
    final token = keyFor(c.id);
    if (token.isEmpty) return null;
    return GitHubClient(token: token);
  }

  /// Export chats + settings. API keys are NEVER included.
  String exportJson() => jsonEncode({
        'app': 'PocketAgent',
        'version': 1,
        'exportedAt': DateTime.now().toIso8601String(),
        'providers': providers.map((e) => e.toJson()).toList(),
        'agents': agents.map((e) => e.toJson()).toList(),
        'chats': chats.map((e) => e.toJson()).toList(),
        'notes': notes.map((e) => e.toJson()).toList(),
        'tasks': tasks.map((e) => e.toJson()).toList(),
        'prompts': prompts.map((e) => e.toJson()).toList(),
      });

  void importJson(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    List<T> list<T>(String key, T Function(Map<String, dynamic>) f) =>
        ((j[key] as List?) ?? [])
            .map((e) => f(Map<String, dynamic>.from(e as Map)))
            .toList();
    providers = list('providers', ProviderProfile.fromJson);
    agents = list('agents', AgentPersona.fromJson);
    chats = list('chats', Chat.fromJson);
    notes = list('notes', NoteItem.fromJson);
    tasks = list('tasks', TaskItem.fromJson);
    prompts = list('prompts', PromptTemplate.fromJson);
    save();
  }

  // ---------------------------------------------------------------- tools
  List<ToolDef> toolDefs({required bool coding}) {
    Map<String, dynamic> obj(Map<String, dynamic> props,
            [List<String> required = const []]) =>
        {
          'type': 'object',
          'properties': props,
          if (required.isNotEmpty) 'required': required,
        };
    Map<String, dynamic> str(String d) => {'type': 'string', 'description': d};
    final tools = <ToolDef>[
      ToolDef(
          name: 'calculator',
          description: 'Evaluate an arithmetic expression safely.',
          parameters: obj({'expression': str('e.g. sqrt(144)+2^10')},
              ['expression'])),
      ToolDef(
          name: 'datetime',
          description: 'Current date and time on the phone.',
          parameters: obj({})),
      ToolDef(
          name: 'note_add',
          description: 'Save a note on the phone.',
          parameters:
              obj({'title': str(''), 'body': str('')}, ['title', 'body']),
          isWrite: true),
      ToolDef(
          name: 'note_list',
          description: 'List saved notes.',
          parameters: obj({})),
      ToolDef(
          name: 'task_add',
          description: 'Add a to-do task.',
          parameters: obj({'title': str('')}, ['title']),
          isWrite: true),
      ToolDef(
          name: 'task_list',
          description: 'List to-do tasks.',
          parameters: obj({})),
      ToolDef(
          name: 'http_request',
          description:
              'Fetch a URL (GET) or POST JSON. Requires user approval.',
          parameters: obj({
            'method': str('GET or POST'),
            'url': str('https URL'),
            'body': str('JSON body for POST'),
          }, ['url']),
          isWrite: true),
      if (searchApiUrl.isNotEmpty)
        ToolDef(
            name: 'web_search',
            description: 'Search the web via the user-configured search API.',
            parameters: obj({'query': str('')}, ['query'])),
    ];
    if (coding && activeWorkspace != null) {
      tools.addAll([
        ToolDef(
            name: 'list_files',
            description: 'List files in the granted workspace folder.',
            parameters: obj({'path': str('relative dir, empty=root')})),
        ToolDef(
            name: 'read_file',
            description: 'Read a text file from the workspace.',
            parameters: obj({'path': str('relative path')}, ['path'])),
        ToolDef(
            name: 'search_files',
            description: 'Grep search across workspace text files.',
            parameters: obj({'query': str('')}, ['query'])),
        ToolDef(
            name: 'write_file',
            description:
                'Write a whole file (diff preview + approval, undo snapshot).',
            parameters:
                obj({'path': str(''), 'content': str('')}, ['path', 'content']),
            isWrite: true),
        ToolDef(
            name: 'delete_file',
            description: 'Delete a file or folder (approval).',
            parameters: obj({'path': str('')}, ['path']),
            isWrite: true),
        ToolDef(
            name: 'rename_file',
            description: 'Rename/move a file (approval).',
            parameters: obj({'from': str(''), 'to': str('')}, ['from', 'to']),
            isWrite: true),
        ToolDef(
            name: 'cli_run',
            description:
                'Run a command in the in-app CLI (built-ins + Android sh + '
                'pkg packages), sandboxed to the workspace. Approval required '
                'for writes.',
            parameters: obj({'command': str('')}, ['command']),
            isWrite: true),
        ToolDef(
            name: 'run_js',
            description:
                'Run JavaScript in the embedded QuickJS engine. Use '
                'console.log for output; last expression value is returned.',
            parameters: obj({'code': str('')}, ['code']),
            isWrite: true),
        ToolDef(
            name: 'git_status',
            description: 'Built-in git status of the workspace.',
            parameters: obj({})),
        ToolDef(
            name: 'git_diff',
            description: 'Built-in git diff of modified files.',
            parameters: obj({})),
        ToolDef(
            name: 'git_log',
            description: 'Built-in git log (recent commits).',
            parameters: obj({})),
      ]);
    }
    // Connector tools (GitHub headline + MCP discovered later at runtime).
    if (githubClient() != null) {
      const src = 'GitHub connector';
      tools.addAll([
        ToolDef(name: 'github_list_repos', description: 'List my GitHub repos.', parameters: obj({}), source: src),
        ToolDef(name: 'github_search_code', description: 'Search code on GitHub.', parameters: obj({'query': str('')}, ['query']), source: src),
        ToolDef(name: 'github_read_file', description: 'Read a file from a GitHub repo.', parameters: obj({'owner': str(''), 'repo': str(''), 'path': str('')}, ['owner', 'repo', 'path']), source: src),
        ToolDef(name: 'github_create_repo', description: 'Create a GitHub repo (approval).', parameters: obj({'name': str(''), 'description': str(''), 'private': {'type': 'boolean'}}, ['name']), source: src, isWrite: true),
        ToolDef(name: 'github_push', description: 'Commit files to a repo branch in one commit (diff approval). files = {path: content}.', parameters: obj({'owner': str(''), 'repo': str(''), 'branch': str(''), 'message': str(''), 'files': {'type': 'object'}}, ['owner', 'repo', 'message', 'files']), source: src, isWrite: true),
        ToolDef(name: 'github_create_branch', description: 'Create a branch (approval).', parameters: obj({'owner': str(''), 'repo': str(''), 'branch': str(''), 'from_branch': str('')}, ['owner', 'repo', 'branch']), source: src, isWrite: true),
        ToolDef(name: 'github_issues', description: 'List open issues.', parameters: obj({'owner': str(''), 'repo': str('')}, ['owner', 'repo']), source: src),
        ToolDef(name: 'github_create_issue', description: 'Create an issue (approval).', parameters: obj({'owner': str(''), 'repo': str(''), 'title': str(''), 'body': str('')}, ['owner', 'repo', 'title']), source: src, isWrite: true),
        ToolDef(name: 'github_pulls', description: 'List open pull requests.', parameters: obj({'owner': str(''), 'repo': str('')}, ['owner', 'repo']), source: src),
        ToolDef(name: 'github_create_pull', description: 'Create a pull request (approval).', parameters: obj({'owner': str(''), 'repo': str(''), 'title': str(''), 'head': str(''), 'base': str(''), 'body': str('')}, ['owner', 'repo', 'title', 'head']), source: src, isWrite: true),
        ToolDef(name: 'actions_dispatch', description: 'Dispatch a GitHub Actions workflow (approval).', parameters: obj({'owner': str(''), 'repo': str(''), 'workflow': str('file name e.g. build.yml'), 'ref': str('branch')}, ['owner', 'repo', 'workflow']), source: src, isWrite: true),
        ToolDef(name: 'actions_watch', description: 'List recent workflow runs with status.', parameters: obj({'owner': str(''), 'repo': str('')}, ['owner', 'repo']), source: src),
        ToolDef(name: 'actions_logs', description: 'Read failing job logs of a run.', parameters: obj({'owner': str(''), 'repo': str(''), 'run_id': {'type': 'integer'}}, ['owner', 'repo', 'run_id']), source: src),
        ToolDef(name: 'actions_rerun', description: 'Re-run a workflow run (approval).', parameters: obj({'owner': str(''), 'repo': str(''), 'run_id': {'type': 'integer'}}, ['owner', 'repo', 'run_id']), source: src, isWrite: true),
        ToolDef(name: 'artifact_download', description: 'List artifacts of a run with download URLs.', parameters: obj({'owner': str(''), 'repo': str(''), 'run_id': {'type': 'integer'}}, ['owner', 'repo', 'run_id']), source: src),
        ToolDef(name: 'release_create', description: 'Create a GitHub release (approval).', parameters: obj({'owner': str(''), 'repo': str(''), 'tag': str(''), 'name': str(''), 'body': str('')}, ['owner', 'repo', 'tag']), source: src, isWrite: true),
      ]);
    }
    return tools;
  }

  Future<bool> _approve(
    ApprovalCallback? approve,
    String title,
    String detail, {
    bool auto = false,
  }) async {
    if (auto) return true;
    if (approve == null) return false;
    return approve(title, detail, true);
  }

  /// Execute one tool call. Writes go through approval + activity log.
  Future<String> executeTool(
    ApiToolCall call, {
    ApprovalCallback? approve,
    void Function(String line)? consoleOut,
  }) async {
    final a = call.arguments;
    String s(String k) => (a[k] ?? '').toString();
    final ws = activeWorkspace;
    final fs = activeFs;
    try {
      switch (call.name) {
        case 'calculator':
          return '${evalExpression(s('expression'))}';
        case 'datetime':
          return DateTime.now().toIso8601String();
        case 'note_add':
          notes.insert(0,
              NoteItem(id: newId(), title: s('title'), body: s('body')));
          await save();
          return 'Note saved.';
        case 'note_list':
          return notes.isEmpty
              ? 'No notes.'
              : notes.map((n) => '- ${n.title}: ${n.body}').join('\n');
        case 'task_add':
          tasks.insert(0, TaskItem(id: newId(), title: s('title')));
          await save();
          return 'Task added.';
        case 'task_list':
          return tasks.isEmpty
              ? 'No tasks.'
              : tasks
                  .map((t) => '- [${t.done ? 'x' : ' '}] ${t.title}')
                  .join('\n');
        case 'http_request':
          if (!await _approve(approve, 'HTTP request',
              '${s('method').isEmpty ? 'GET' : s('method')} ${s('url')}')) {
            return 'User declined the HTTP request.';
          }
          logActivity('http_request', s('url'));
          final transport = IoHttpTransport();
          if (s('method').toUpperCase() == 'POST') {
            final res = await transport.postJson(Uri.parse(s('url')), {},
                s('body').isEmpty ? {} : jsonDecode(s('body')));
            return 'HTTP ${res.status}\n${_clip(res.body)}';
          }
          final res = await transport.get(Uri.parse(s('url')), {});
          return 'HTTP ${res.status}\n${_clip(res.body)}';
        case 'web_search':
          final url = searchApiUrl.replaceAll('{query}',
              Uri.encodeQueryComponent(s('query')));
          final res = await IoHttpTransport().get(Uri.parse(url), {});
          return _clip(res.body);
        case 'list_files':
          if (fs == null) return 'No workspace granted.';
          final entries = await fs.tree();
          return entries
              .map((e) => '${e.isDir ? '[dir] ' : ''}${e.path}')
              .join('\n');
        case 'read_file':
          if (fs == null) return 'No workspace granted.';
          final path = sandboxPath(s('path'));
          if (isSecretPath(path)) {
            return 'Refused: $path looks like a secret file and is excluded '
                'from agent context by default.';
          }
          if (isBinaryPath(path)) return 'Binary file: $path';
          return _clip(await fs.readText(path), 20000);
        case 'search_files':
          if (fs == null) return 'No workspace granted.';
          final hits = await searchWorkspace(fs, s('query'));
          return hits.isEmpty
              ? 'No matches.'
              : hits.map((h) => '${h.path}:${h.line}: ${h.text}').join('\n');
        case 'write_file':
          if (fs == null || ws == null) return 'No workspace granted.';
          final path = sandboxPath(s('path'));
          final existed = await fs.exists(path);
          final old = existed ? await fs.readText(path) : '';
          final diff = unifiedDiff(old, s('content'), path: path);
          if (!await _approve(approve, 'Write $path', diff,
              auto: ws.autoApproveWrites)) {
            return 'User declined the write to $path.';
          }
          snapshots.insert(
              0,
              Snapshot(
                  id: newId(),
                  workspaceId: ws.id,
                  path: path,
                  content: old,
                  at: DateTime.now(),
                  existed: existed));
          await fs.writeText(path, s('content'));
          logActivity('write_file', path);
          await save();
          return 'Wrote $path (${s('content').length} chars). Undo snapshot saved.';
        case 'delete_file':
          if (fs == null || ws == null) return 'No workspace granted.';
          final path = sandboxPath(s('path'));
          if (!await _approve(approve, 'Delete $path', 'Delete $path?',
              auto: ws.autoApproveWrites)) {
            return 'User declined the delete.';
          }
          if (await fs.exists(path) && !isBinaryPath(path)) {
            snapshots.insert(
                0,
                Snapshot(
                    id: newId(),
                    workspaceId: ws.id,
                    path: path,
                    content: await fs.readText(path),
                    at: DateTime.now()));
          }
          await fs.delete(path);
          logActivity('delete_file', path);
          await save();
          return 'Deleted $path.';
        case 'rename_file':
          if (fs == null || ws == null) return 'No workspace granted.';
          if (!await _approve(
              approve, 'Rename', '${s('from')} -> ${s('to')}',
              auto: ws.autoApproveWrites)) {
            return 'User declined the rename.';
          }
          await fs.rename(sandboxPath(s('from')), sandboxPath(s('to')));
          logActivity('rename_file', '${s('from')} -> ${s('to')}');
          await save();
          return 'Renamed.';
        case 'cli_run':
          if (fs == null) return 'No workspace granted.';
          final shell = BuiltinShell(fs);
          final cmd = s('command');
          if (shell.isWriteCommand(cmd) &&
              !await _approve(approve, 'Run command', cmd,
                  auto: ws?.autoApproveWrites ?? false)) {
            return 'User declined the command.';
          }
          logActivity('cli_run', cmd);
          final out = await shell.run(cmd);
          consoleOut?.call('\$ $cmd\n$out');
          await save();
          return _clip(out);
        case 'run_js':
          if (!await _approve(approve, 'Run JavaScript', s('code'),
              auto: ws?.autoApproveWrites ?? false)) {
            return 'User declined the JavaScript run.';
          }
          logActivity('run_js', _clip(s('code'), 120));
          final out = await JsRunner().run(s('code'));
          consoleOut?.call(out);
          await save();
          return out;
        case 'git_status':
          if (fs == null) return 'No workspace granted.';
          return await GitRepo(fs).statusText();
        case 'git_diff':
          if (fs == null) return 'No workspace granted.';
          return _clip(await GitRepo(fs).diffText());
        case 'git_log':
          if (fs == null) return 'No workspace granted.';
          return await GitRepo(fs).logText();
        default:
          if (call.name.startsWith('github_') ||
              call.name.startsWith('actions_') ||
              call.name.startsWith('artifact_') ||
              call.name.startsWith('release_')) {
            return await _executeGitHubTool(call, approve);
          }
          if (call.name.startsWith('mcp__')) {
            return await _executeMcpTool(call, approve);
          }
          return 'Unknown tool: ${call.name}';
      }
    } catch (e) {
      return 'Tool error (${call.name}): $e';
    }
  }

  Future<String> _executeGitHubTool(
      ApiToolCall call, ApprovalCallback? approve) async {
    final gh = githubClient();
    if (gh == null) return 'GitHub connector is not connected.';
    final conn = connectorByKind(ConnectorKind.github)!;
    final a = call.arguments;
    String s(String k) => (a[k] ?? '').toString();
    final defs = toolDefs(coding: true);
    final def = defs.where((d) => d.name == call.name).firstOrNull;
    final isWrite = def?.isWrite ?? true;
    final needsApproval = isWrite
        ? conn.needsApprovalForWrite
        : conn.needsApprovalForRead;
    if (needsApproval &&
        !await _approve(approve, 'GitHub: ${call.name}',
            const JsonEncoder.withIndent('  ').convert(a))) {
      return 'User declined ${call.name}.';
    }
    logActivity(call.name, '${s('owner')}/${s('repo')}');
    final owner = s('owner'), repo = s('repo');
    final result = switch (call.name) {
      'github_list_repos' => (await gh.myRepos())
          .map((r) =>
              '${r['full_name']} ${r['private'] == true ? '(private)' : ''} ★${r['stargazers_count']}')
          .join('\n'),
      'github_search_code' => (await gh.searchCode(s('query')))
          .map((r) => '${(r['repository'] as Map)['full_name']}: ${r['path']}')
          .join('\n'),
      'github_read_file' =>
        _clip((await gh.getFile(owner, repo, s('path'))).content, 20000),
      'github_create_repo' => 'Created: '
          '${(await gh.createRepo(s('name'), description: s('description'), private: a['private'] == true))['html_url']}',
      'github_push' => await () async {
          final files = Map<String, dynamic>.from(a['files'] as Map);
          final branch = s('branch').isEmpty
              ? await gh.defaultBranch(owner, repo)
              : s('branch');
          final sha = await gh.commitFiles(
              owner,
              repo,
              branch,
              files.map((k, v) => MapEntry(k, v.toString())),
              s('message'));
          return 'Pushed commit $sha to $owner/$repo@$branch';
        }(),
      'github_create_branch' => await () async {
          final from = s('from_branch').isEmpty
              ? await gh.defaultBranch(owner, repo)
              : s('from_branch');
          final sha = await gh.branchHeadSha(owner, repo, from);
          await gh.createBranch(owner, repo, s('branch'), sha);
          return 'Branch ${s('branch')} created from $from.';
        }(),
      'github_issues' => (await gh.listIssues(owner, repo))
          .map((i) => '#${i['number']} ${i['title']}')
          .join('\n'),
      'github_create_issue' =>
        'Created: ${(await gh.createIssue(owner, repo, s('title'), s('body')))['html_url']}',
      'github_pulls' => (await gh.listPulls(owner, repo))
          .map((i) => '#${i['number']} ${i['title']}')
          .join('\n'),
      'github_create_pull' => 'Created: '
          '${(await gh.createPull(owner, repo, s('title'), s('head'), s('base').isEmpty ? await gh.defaultBranch(owner, repo) : s('base'), s('body')))['html_url']}',
      'actions_dispatch' => await () async {
          await gh.dispatchWorkflow(owner, repo, s('workflow'),
              s('ref').isEmpty ? await gh.defaultBranch(owner, repo) : s('ref'));
          return 'Workflow ${s('workflow')} dispatched.';
        }(),
      'actions_watch' => (await gh.listWorkflowRuns(owner, repo))
          .take(10)
          .map((r) =>
              '#${r['id']} ${r['name']} ${r['status']}/${r['conclusion'] ?? '-'} ${r['html_url']}')
          .join('\n'),
      'actions_logs' => await () async {
          final runId = (a['run_id'] as num).toInt();
          final jobs = await gh.runJobs(owner, repo, runId);
          final failed =
              jobs.where((j) => j['conclusion'] == 'failure').toList();
          final target = failed.isNotEmpty ? failed.first : jobs.firstOrNull;
          if (target == null) return 'No jobs in run $runId.';
          final logs = await gh.jobLogs(owner, repo, target['id'] as int);
          return _clip(logTail(logs), 12000);
        }(),
      'actions_rerun' => await () async {
          await gh.rerunRun(owner, repo, (a['run_id'] as num).toInt());
          return 'Re-run requested.';
        }(),
      'artifact_download' => (await gh.runArtifacts(
              owner, repo, (a['run_id'] as num).toInt()))
          .map((x) =>
              '${x['name']} (${x['size_in_bytes']} bytes) ${x['archive_download_url']}')
          .join('\n'),
      'release_create' => 'Created: '
          '${(await gh.createRelease(owner, repo, s('tag'), s('name'), s('body')))['html_url']}',
      _ => 'Unknown GitHub tool: ${call.name}',
    };
    await save();
    return result.isEmpty ? '(no results)' : result;
  }

  Future<String> _executeMcpTool(
      ApiToolCall call, ApprovalCallback? approve) async {
    for (final c in connectors.where(
        (c) => c.kind == ConnectorKind.mcp && c.enabled)) {
      if (!await _approve(approve, '${c.name}: ${call.name}',
          const JsonEncoder.withIndent('  ').convert(call.arguments),
          auto: !c.needsApprovalForWrite)) {
        return 'User declined ${call.name}.';
      }
      logActivity(call.name, c.name);
      final client = McpClient(url: c.baseUrl, authHeader: keyFor(c.id));
      await client.initialize();
      final out = await client.callTool(call.name, call.arguments);
      await save();
      return _clip(out);
    }
    return 'No MCP connector connected.';
  }

  /// Project context for coding chats: file list + AGENTS.md + @mentions.
  Future<String> projectContext(String userText) async {
    final fs = activeFs;
    final ws = activeWorkspace;
    if (fs == null || ws == null) return '';
    final buf = StringBuffer()
      ..writeln('Workspace: ${ws.name} (granted folder, sandboxed)')
      ..writeln('Files:');
    for (final e in await fs.tree(maxEntries: 300)) {
      buf.writeln('${e.isDir ? '[dir] ' : ''}${e.path}');
    }
    if (await fs.exists('AGENTS.md')) {
      buf
        ..writeln('\nAGENTS.md project instructions:')
        ..writeln(_clip(await fs.readText('AGENTS.md'), 4000));
    }
    for (final match in RegExp(r'@([\w./-]+)').allMatches(userText)) {
      final path = match.group(1)!;
      if (isSecretPath(path) || isBinaryPath(path)) continue;
      if (await fs.exists(path)) {
        buf
          ..writeln('\n@$path:')
          ..writeln(_clip(await fs.readText(path), 8000));
      }
    }
    return buf.toString();
  }

  String _clip(String s, [int max = 8000]) =>
      s.length <= max ? s : '${s.substring(0, max)}\n…(truncated)';
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
