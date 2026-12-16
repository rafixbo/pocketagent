import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'connectors.dart';
import 'screens_code.dart';
import 'store.dart';
import 'ui_helpers.dart';

class ConnectorsScreen extends StatefulWidget {
  const ConnectorsScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<ConnectorsScreen> createState() => _ConnectorsScreenState();
}

class _ConnectorsScreenState extends State<ConnectorsScreen> {
  AppStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final l = L10n(store.language);
    return Scaffold(
      appBar: AppBar(title: Text(l.t('connectors'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addMenu,
        icon: const Icon(Icons.add),
        label: const Text('Add connector'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.hub, color: Brand.violet),
              title: const Text('Connectors give the agent tools'),
              subtitle: const Text(
                  'GitHub first: code, issues, PRs and app builds through '
                  'GitHub Actions. Secrets stay in secure storage on this '
                  'phone and go only to that connector host.'),
            ),
          ),
          if (store.connectors.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No connectors yet. Add GitHub to start coding '
                  'and building apps from your phone.'),
            ),
          ...store.connectors.map((c) => Card(
                child: Column(children: [
                  ListTile(
                    leading: Icon(
                        c.kind == ConnectorKind.github
                            ? Icons.code
                            : Icons.extension,
                        color: Brand.mint),
                    title: Text(c.name),
                    subtitle: Text(
                        '${c.kind.name} · ${c.baseUrl}'
                        '${c.connectedAs != null ? ' · @${c.connectedAs}' : ''}'
                        '${c.scopes.isNotEmpty ? '\nScopes: ${c.scopes.join(', ')}' : ''}'),
                    trailing: Switch(
                      value: c.enabled,
                      onChanged: (v) async {
                        c.enabled = v;
                        await store.save();
                        setState(() {});
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      const Text('Approval: '),
                      DropdownButton<ApprovalMode>(
                        value: c.approvalMode,
                        items: ApprovalMode.values
                            .map((m) => DropdownMenuItem(
                                value: m, child: Text(m.label)))
                            .toList(),
                        onChanged: (m) async {
                          if (m == null) return;
                          c.approvalMode = m;
                          await store.save();
                          setState(() {});
                        },
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () async {
                          await store.setKey(c.id, '');
                          store.connectors.remove(c);
                          await store.save();
                          setState(() {});
                        },
                        child: const Text('Disconnect'),
                      ),
                    ]),
                  ),
                  if (c.kind == ConnectorKind.github)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.rocket_launch),
                        label: const Text('Open Build dashboard'),
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    BuildsScreen(store: store))),
                      ),
                    ),
                ]),
              )),
        ],
      ),
    );
  }

  Future<void> _addMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text('GitHub'),
            subtitle: const Text('Repos, PRs, Actions app builds'),
            onTap: () => Navigator.pop(context, 'github'),
          ),
          ListTile(
            leading: const Icon(Icons.extension),
            title: const Text('MCP server (URL)'),
            subtitle: const Text('Discover tools from any MCP server'),
            onTap: () => Navigator.pop(context, 'mcp'),
          ),
          ListTile(
            leading: const Icon(Icons.api),
            title: const Text('REST / OpenAPI connector'),
            subtitle: const Text('Base URL + API key + endpoints'),
            onTap: () => Navigator.pop(context, 'rest'),
          ),
          const Divider(),
          ...connectorPresets.map((p) => ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: Text(p.name),
                subtitle: Text(p.authHint),
                onTap: () => Navigator.pop(context, 'preset:${p.id}'),
              )),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'github') {
      await _connectGitHub();
    } else if (choice == 'mcp') {
      await _addMcp();
    } else if (choice == 'rest') {
      await _addRest();
    } else if (choice.startsWith('preset:')) {
      final preset = connectorPresets
          .firstWhere((p) => p.id == choice.substring(7));
      await _addPreset(preset);
    }
    if (mounted) setState(() {});
  }

  Future<Map<String, String>?> _form(
      String title, List<(String, String, bool)> fields) async {
    final controllers = {
      for (final f in fields) f.$1: TextEditingController(text: f.$2)
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: controllers[f.$1],
                  obscureText: f.$3,
                  decoration: InputDecoration(
                      labelText: f.$1, border: const OutlineInputBorder()),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Connect')),
        ],
      ),
    );
    if (ok != true) return null;
    return controllers.map((k, v) => MapEntry(k, v.text.trim()));
  }

  void _snack(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _connectGitHub() async {
    final values = await _form('Connect GitHub', [
      ('Personal access token', '', true),
    ]);
    if (values == null) return;
    final token = values['Personal access token'] ?? '';
    if (token.isEmpty) return;
    try {
      final gh = GitHubClient(token: token);
      final me = await gh.me();
      final conn = ConnectorConfig(
        id: newConnectorId(),
        name: 'GitHub',
        kind: ConnectorKind.github,
        baseUrl: 'https://api.github.com',
        scopes: const ['repo', 'workflow'],
        connectedAs: me['login'] as String?,
      );
      store.connectors
          .removeWhere((c) => c.kind == ConnectorKind.github);
      store.connectors.add(conn);
      await store.setKey(conn.id, token);
      store.logActivity('connect_github', '@${me['login']}');
      await store.save();
      _snack('GitHub connected as @${me['login']}');
    } catch (e) {
      _snack('GitHub connect failed: $e');
    }
  }

  Future<void> _addMcp() async {
    final values = await _form('Add MCP server', [
      ('Name', 'My MCP server', false),
      ('Server URL', 'https://', false),
      ('Auth header (optional)', '', true),
    ]);
    if (values == null) return;
    try {
      final client = McpClient(
          url: values['Server URL']!,
          authHeader: values['Auth header (optional)']);
      await client.initialize();
      final tools = await client.listTools(values['Name']!);
      final conn = ConnectorConfig(
        id: newConnectorId(),
        name: values['Name']!,
        kind: ConnectorKind.mcp,
        baseUrl: values['Server URL']!,
        scopes: tools.map((t) => t.name).toList(),
      );
      store.connectors.add(conn);
      await store.setKey(conn.id, values['Auth header (optional)'] ?? '');
      await store.save();
      _snack('MCP connected: ${tools.length} tools discovered.');
    } catch (e) {
      _snack('MCP connect failed: $e');
    }
  }

  Future<void> _addRest() async {
    final values = await _form('Add REST connector', [
      ('Name', 'My API', false),
      ('Base URL', 'https://', false),
      ('API key', '', true),
      ('OpenAPI URL (optional)', '', false),
    ]);
    if (values == null) return;
    final conn = ConnectorConfig(
      id: newConnectorId(),
      name: values['Name']!,
      kind: ConnectorKind.rest,
      baseUrl: values['Base URL']!,
      extra: {'openApiUrl': values['OpenAPI URL (optional)'] ?? ''},
    );
    store.connectors.add(conn);
    await store.setKey(conn.id, values['API key'] ?? '');
    await store.save();
    _snack('REST connector added.');
  }

  Future<void> _addPreset(ConnectorPreset preset) async {
    final values = await _form('Connect ${preset.name}', [
      ('API token / key', '', true),
    ]);
    if (values == null) return;
    final conn = ConnectorConfig(
      id: newConnectorId(),
      name: preset.name,
      kind: ConnectorKind.preset,
      baseUrl: preset.baseUrl,
      scopes: preset.scopes,
      extra: {'presetId': preset.id},
    );
    store.connectors.add(conn);
    await store.setKey(conn.id, values['API token / key'] ?? '');
    await store.save();
    _snack('${preset.name} connector added.');
  }
}

/// GitHub app-build pipeline: scaffold template -> repo -> dispatch ->
/// watch live -> logs -> fix loop -> artifact download/install.
class BuildsScreen extends StatefulWidget {
  const BuildsScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<BuildsScreen> createState() => _BuildsScreenState();
}

class _BuildsScreenState extends State<BuildsScreen> {
  AppStore get store => widget.store;
  List<Map<String, dynamic>> _repos = [];
  Map<String, dynamic>? _repo;
  List<Map<String, dynamic>> _runs = [];
  bool _loading = false;
  String _status = '';
  Timer? _watcher;
  final _fixLoop = FixLoop(maxRounds: 3);
  static const _installChannel = MethodChannel('pocketagent/install');

  @override
  void initState() {
    super.initState();
    _loadRepos();
  }

  @override
  void dispose() {
    _watcher?.cancel();
    super.dispose();
  }

  Future<void> _loadRepos() async {
    final gh = store.githubClient();
    if (gh == null) {
      setState(() => _status = 'Connect GitHub first (Connectors tab).');
      return;
    }
    setState(() => _loading = true);
    try {
      _repos = await gh.myRepos();
    } catch (e) {
      _status = 'Error: $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadRuns() async {
    final gh = store.githubClient();
    final repo = _repo;
    if (gh == null || repo == null) return;
    final owner = (repo['owner'] as Map)['login'] as String;
    _runs = await gh.listWorkflowRuns(owner, repo['name'] as String);
    if (mounted) setState(() {});
  }

  Future<void> _scaffold() async {
    final gh = store.githubClient();
    if (gh == null) return;
    final nameCtrl = TextEditingController();
    var template = WorkflowTemplates.templateNames.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('New app from your phone'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                  labelText: 'Repository name',
                  hintText: 'my-new-app',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            DropdownButton<String>(
              value: template,
              isExpanded: true,
              items: WorkflowTemplates.templateNames
                  .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                  .toList(),
              onChanged: (v) => setLocal(() => template = v ?? template),
            ),
            const Text(
                'Creates the repo with a ready GitHub Actions build '
                'workflow, then dispatches the first build.'),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Create + build')),
          ],
        ),
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    setState(() => _loading = true);
    try {
      final me = await gh.me();
      final owner = me['login'] as String;
      final name = nameCtrl.text.trim();
      final repo = await gh.createRepo(name,
          description: 'Built from PocketAgent on Android');
      final branch = repo['default_branch'] as String? ?? 'main';
      // auto_init is off, so seed the first commit with the contents API.
      await gh.putFile(owner, name, 'README.md',
          '# $name\n\nScaffolded by PocketAgent ($template).\n',
          'chore: scaffold app');
      await gh.putFile(owner, name, '.github/workflows/build.yml',
          WorkflowTemplates.byName(template), 'ci: add app build workflow');
      store.logActivity('scaffold_app', '$owner/$name ($template)');
      await gh.dispatchWorkflow(owner, name, 'build.yml', branch);
      _fixLoop.onDispatch();
      _status = 'Build dispatched for $owner/$name. Watching…';
      _repo = repo;
      await _loadRepos();
      _watch(owner, name);
    } catch (e) {
      _status = 'Scaffold failed: $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  void _watch(String owner, String repo) {
    _watcher?.cancel();
    _watcher = Timer.periodic(const Duration(seconds: 15), (_) async {
      await _loadRuns();
      if (_runs.isEmpty) return;
      final latest = _runs.first;
      if (latest['status'] == 'completed') {
        _watcher?.cancel();
        final success = latest['conclusion'] == 'success';
        final again = _fixLoop.onFinished(success: success);
        if (mounted) {
          setState(() => _status = success
              ? 'Build succeeded. Download the artifact below.'
              : again
                  ? 'Build failed. Open logs; the agent can propose a fix, '
                      'then re-run (round ${_fixLoop.round}/${_fixLoop.maxRounds}).'
                  : 'Build failed and fix rounds are exhausted. See logs.');
        }
      } else {
        _fixLoop.onRunning();
      }
    });
  }

  Future<void> _showLogs(Map<String, dynamic> run) async {
    final gh = store.githubClient()!;
    final owner = (_repo!['owner'] as Map)['login'] as String;
    final repo = _repo!['name'] as String;
    final jobs = await gh.runJobs(owner, repo, run['id'] as int);
    final failed = jobs.where((j) => j['conclusion'] == 'failure').toList();
    final target = failed.isNotEmpty ? failed.first : jobs.firstOrNull;
    if (target == null) return;
    final logs = await gh.jobLogs(owner, repo, target['id'] as int);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Logs: ${target['name']}'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(logTail(logs),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: logTail(logs)));
            },
            child: const Text('Copy for agent fix'),
          ),
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _downloadArtifacts(Map<String, dynamic> run) async {
    final gh = store.githubClient()!;
    final conn = store.connectorByKind(ConnectorKind.github)!;
    final owner = (_repo!['owner'] as Map)['login'] as String;
    final repo = _repo!['name'] as String;
    final artifacts = await gh.runArtifacts(owner, repo, run['id'] as int);
    if (artifacts.isEmpty) {
      setState(() => _status = 'No artifacts in this run.');
      return;
    }
    for (final artifact in artifacts) {
      final zip = await downloadToFile(
        artifact['archive_download_url'] as String,
        store.keyFor(conn.id),
        Directory('${store.appHome!.path}/downloads'),
        '${artifact['name']}.zip',
      );
      // Extract APK/AAB and offer install.
      final decoded = ZipDecoder().decodeBytes(await zip.readAsBytes());
      for (final file in decoded) {
        if (file.isFile &&
            (file.name.endsWith('.apk') || file.name.endsWith('.aab'))) {
          final out = File(
              '${store.appHome!.path}/downloads/${file.name.split('/').last}');
          await out.writeAsBytes(file.content as List<int>);
          final size = await out.length();
          setState(() => _status =
              'Downloaded ${out.path.split('/').last} '
              '(${prettyBytes(size)}).');
          if (file.name.endsWith('.apk')) {
            try {
              await _installChannel
                  .invokeMethod('installApk', {'path': out.path});
            } catch (e) {
              setState(() => _status =
                  'APK downloaded. Install prompt unavailable: $e');
            }
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Build dashboard')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : _scaffold,
        icon: const Icon(Icons.rocket_launch),
        label: const Text('New app + build'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(12), children: [
              if (_status.isNotEmpty)
                Card(
                    child: ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: Text(_status))),
              const ListTile(
                  title: Text('Your repositories',
                      style: TextStyle(fontWeight: FontWeight.bold))),
              ..._repos.take(30).map((r) => ListTile(
                    leading: Icon(r['private'] == true
                        ? Icons.lock
                        : Icons.book_outlined),
                    title: Text(r['full_name'] as String),
                    subtitle: Text(
                        '${r['language'] ?? ''} · ★${r['stargazers_count']}'),
                    selected: _repo?['id'] == r['id'],
                    onTap: () async {
                      _repo = r;
                      await _loadRuns();
                    },
                  )),
              if (_repo != null) ...[
                const Divider(),
                ListTile(
                  title: Text('Workflow runs: ${_repo!['full_name']}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  trailing: IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: _loadRuns),
                ),
                ..._runs.take(15).map((run) => Card(
                      child: Column(children: [
                        ListTile(
                          leading: Icon(
                            run['status'] != 'completed'
                                ? Icons.hourglass_top
                                : run['conclusion'] == 'success'
                                    ? Icons.check_circle
                                    : Icons.error,
                            color: run['conclusion'] == 'success'
                                ? Brand.mint
                                : run['conclusion'] == 'failure'
                                    ? Colors.redAccent
                                    : Colors.amber,
                          ),
                          title: Text('${run['name']} #${run['run_number']}'),
                          subtitle: Text(
                              '${run['status']} / ${run['conclusion'] ?? '-'} · ${run['created_at']}'),
                        ),
                        OverflowBar(children: [
                          TextButton.icon(
                              icon: const Icon(Icons.article_outlined),
                              label: const Text('Logs'),
                              onPressed: () => _showLogs(run)),
                          TextButton.icon(
                              icon: const Icon(Icons.replay),
                              label: const Text('Re-run'),
                              onPressed: () async {
                                final gh = store.githubClient()!;
                                final owner =
                                    (_repo!['owner'] as Map)['login'] as String;
                                await gh.rerunRun(owner,
                                    _repo!['name'] as String, run['id'] as int);
                                _fixLoop.onDispatch();
                                _watch(owner, _repo!['name'] as String);
                              }),
                          TextButton.icon(
                              icon: const Icon(Icons.download),
                              label: const Text('Artifacts'),
                              onPressed: () => _downloadArtifacts(run)),
                        ]),
                      ]),
                    )),
              ],
              const Card(
                child: ListTile(
                  leading: Icon(Icons.key_outlined),
                  title: Text('Release signing'),
                  subtitle: Text(
                      'Debug signing works out of the box. For release '
                      'signing, add your keystore as GitHub Actions secrets '
                      '(see docs/BUILDING.md). Never paste keystore '
                      'passwords into chats; PocketAgent uploads secrets '
                      'only via the encrypted Actions secrets API flow '
                      'documented there.'),
                ),
              ),
            ]),
    );
  }
}

extension _FirstOrNull3<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
