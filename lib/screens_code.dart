import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'git.dart';
import 'models.dart';
import 'store.dart';
import 'tools.dart';
import 'ui_helpers.dart';
import 'workspace.dart';

class CodeScreen extends StatefulWidget {
  const CodeScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  AppStore get store => widget.store;
  List<FsEntry> _entries = [];
  bool _loading = false;
  String _gitStatus = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final fs = store.activeFs;
    if (fs == null) return;
    setState(() => _loading = true);
    try {
      _entries = await fs.tree();
      _gitStatus = await GitRepo(fs).statusText();
    } catch (e) {
      _gitStatus = 'Error: $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _grantFolder() async {
    try {
      final picked = await SafWorkspaceFs.pickFolder();
      if (picked == null) return;
      final ws = WorkspaceInfo(
          id: newId(), name: picked.name, uri: picked.uri);
      store.workspaces.add(ws);
      store.activeWorkspaceId = ws.id;
      store.logActivity('grant_folder', picked.name);
      await store.save();
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Folder grant failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(store.language);
    final ws = store.activeWorkspace;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.t('code')),
        actions: [
          IconButton(
              icon: const Icon(Icons.terminal),
              tooltip: l.t('terminal'),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => TerminalScreen(store: store)))),
          IconButton(
              icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: Column(children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.folder_open, color: Brand.violet),
              title: Text(ws?.name ?? 'No workspace'),
              subtitle: Text(ws == null
                  ? ''
                  : ws.isDemo
                      ? 'In-app demo project · grant a real folder to code on it'
                      : 'Granted folder · agent is sandboxed inside it'),
              trailing: FilledButton.tonal(
                  onPressed: _grantFolder, child: Text(l.t('grantFolder'))),
            ),
            if (store.workspaces.length > 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 8,
                  children: store.workspaces
                      .map((w) => ChoiceChip(
                            label: Text(w.name),
                            selected: w.id == store.activeWorkspaceId,
                            onSelected: (_) async {
                              store.activeWorkspaceId = w.id;
                              await store.save();
                              await _refresh();
                            },
                          ))
                      .toList(),
                ),
              ),
            if (ws != null)
              SwitchListTile(
                title: const Text('Auto-approve agent writes'),
                subtitle: const Text(
                    'Off = diff preview + approval before every write'),
                value: ws.autoApproveWrites,
                onChanged: (v) async {
                  ws.autoApproveWrites = v;
                  await store.save();
                  setState(() {});
                },
              ),
            if (ws != null && !ws.isDemo)
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Revoke folder access'),
                onTap: () async {
                  await SafWorkspaceFs.revoke(ws.uri);
                  store.workspaces.remove(ws);
                  store.activeWorkspaceId =
                      store.workspaces.firstOrNull?.id;
                  await store.save();
                  await _refresh();
                },
              ),
          ]),
        ),
        if (_gitStatus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_gitStatus,
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 11)),
            ),
          ),
        const Divider(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  itemCount: _entries.length,
                  itemBuilder: (context, i) {
                    final e = _entries[i];
                    final depth = e.path.split('/').length - 1;
                    return ListTile(
                      dense: true,
                      contentPadding:
                          EdgeInsets.only(left: 16.0 + depth * 18, right: 8),
                      leading: Icon(
                        e.isDir
                            ? Icons.folder
                            : isSecretPath(e.path)
                                ? Icons.lock
                                : Icons.description_outlined,
                        size: 18,
                        color: e.isDir ? Brand.mint : null,
                      ),
                      title: Text(e.name,
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 13)),
                      subtitle: isSecretPath(e.path)
                          ? const Text('Secret file · excluded from agent context',
                              style: TextStyle(fontSize: 10))
                          : null,
                      onTap: e.isDir
                          ? null
                          : () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => EditorScreen(
                                        store: store, path: e.path)),
                              ).then((_) => _refresh()),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.store, required this.path});
  final AppStore store;
  final String path;
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final _controller = TextEditingController();
  bool _loaded = false;
  bool _editing = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final fs = widget.store.activeFs!;
      if (isBinaryPath(widget.path)) {
        _error = 'Binary file — preview not available.';
      } else {
        _controller.text = await fs.readText(widget.path);
      }
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _save() async {
    final store = widget.store;
    final fs = store.activeFs!;
    final ws = store.activeWorkspace!;
    final old = await fs.readText(widget.path).catchError((_) => '');
    store.snapshots.insert(
        0,
        Snapshot(
            id: newId(),
            workspaceId: ws.id,
            path: widget.path,
            content: old,
            at: DateTime.now()));
    await fs.writeText(widget.path, _controller.text);
    store.logActivity('edit_file', widget.path);
    await store.save();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Saved.')));
      setState(() => _editing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHtml = widget.path.endsWith('.html');
    final isMd = widget.path.endsWith('.md');
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.path,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 14)),
        actions: [
          if (isHtml || isMd)
            IconButton(
              icon: const Icon(Icons.preview),
              tooltip: 'Preview',
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => PreviewScreen(
                          title: widget.path,
                          html: isHtml ? _controller.text : null,
                          markdown: isMd ? _controller.text : null))),
            ),
          IconButton(
            icon: Icon(_editing ? Icons.save : Icons.edit),
            tooltip: _editing ? 'Save' : 'Edit',
            onPressed: () {
              if (_editing) {
                _save();
              } else {
                setState(() => _editing = true);
              }
            },
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
              ? Center(child: Text(_error))
              : _editing
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        controller: _controller,
                        maxLines: null,
                        expands: true,
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 12.5),
                        decoration: const InputDecoration(
                            border: OutlineInputBorder()),
                      ),
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: SelectableText.rich(highlightCode(
                          _controller.text,
                          dark: Theme.of(context).brightness ==
                              Brightness.dark,
                        )),
                      ),
                    ),
    );
  }
}

class PreviewScreen extends StatelessWidget {
  const PreviewScreen({super.key, required this.title, this.html, this.markdown});
  final String title;
  final String? html;
  final String? markdown;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: markdown != null
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MarkdownView(text: markdown!))
          : WebViewWidget(
              controller: WebViewController()
                ..setJavaScriptMode(JavaScriptMode.unrestricted)
                ..loadHtmlString(html ?? '')),
    );
  }
}

/// In-app CLI: real /system/bin/sh session (Android toybox) + built-in
/// commands + pkg packages, tabs, extra keys, ANSI colors, scrollback.
/// Everything runs inside the app — no Termux, no external apps.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.store});
  final AppStore store;
  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final List<TerminalSession> _sessions = [];
  final List<String> _outputs = [];
  final List<BuiltinShell> _shells = [];
  int _tab = 0;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  double _fontSize = 12.5;
  bool _useRealShell = true;

  AppStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _newTab();
  }

  Future<void> _newTab() async {
    final session = TerminalSession(
        id: newId(), home: store.homeDir, prefix: store.prefixDir);
    final fs = store.activeFs;
    final shell = BuiltinShell(fs ?? LocalWorkspaceFs(store.demoDir));
    _sessions.add(session);
    _shells.add(shell);
    _outputs.add('PocketAgent CLI — in-app shell, no Termux needed.\n'
        'Built-ins: ${BuiltinShell.commands.join(', ')}\n'
        'Package manager: pkg list | pkg search | pkg install <name>\n');
    final idx = _sessions.length - 1;
    final ws = store.activeWorkspace;
    final ok = await session.start(
        workingDirectory:
            (ws != null && ws.isDemo) ? store.demoDir.path : null);
    if (!ok) {
      _outputs[idx] +=
          '(No /system/bin/sh here — built-in commands only.)\n';
      _useRealShell = false;
    }
    session.output.listen((text) {
      if (!mounted) return;
      setState(() => _outputs[idx] += text);
      _scrollDown();
    });
    setState(() => _tab = idx);
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _run(String line) async {
    if (line.trim().isEmpty) return;
    _input.clear();
    final idx = _tab;
    setState(() => _outputs[idx] += '\$ $line\n');
    // pkg + built-ins are handled in-app; everything else goes to sh.
    final first = line.trim().split(RegExp(r'\s+')).first;
    if (first == 'pkg') {
      final out = await _pkg(line.trim());
      setState(() => _outputs[idx] += '$out\n');
      _scrollDown();
      return;
    }
    if (BuiltinShell.commands.contains(first) || !_useRealShell) {
      final shell = _shells[idx];
      if (shell.isWriteCommand(line)) {
        final ok = await _confirm('Run write command?', line);
        if (!ok) {
          setState(() => _outputs[idx] += '(declined)\n');
          return;
        }
      }
      final out = await shell.run(line);
      store.logActivity('cli', line);
      await store.save();
      setState(() => _outputs[idx] += '$out\n');
      _scrollDown();
      return;
    }
    _sessions[idx].send(line);
  }

  Future<bool> _confirm(String title, String detail) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SelectableText(detail,
            style: const TextStyle(fontFamily: 'monospace')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Decline')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Approve')),
        ],
      ),
    );
    return r ?? false;
  }

  Future<String> _pkg(String line) async {
    final parts = line.split(RegExp(r'\s+'));
    final mgr = PkgManager(prefix: store.prefixDir);
    try {
      return switch (parts.length > 1 ? parts[1] : 'help') {
        'list' => await mgr.listInstalled(),
        'search' => await () async {
            final index = await mgr.fetchIndex(store.pkgIndexUrl);
            final q = parts.length > 2 ? parts[2].toLowerCase() : '';
            final matches = index
                .where((p) =>
                    q.isEmpty ||
                    '${p['name']} ${p['description']}'
                        .toLowerCase()
                        .contains(q))
                .map((p) =>
                    '${p['name']} ${p['version']} — ${p['description']}')
                .join('\n');
            return matches.isEmpty ? 'No packages match.' : matches;
          }(),
        'install' => await () async {
            if (parts.length < 3) return 'Usage: pkg install <name>';
            final index = await mgr.fetchIndex(store.pkgIndexUrl);
            final pkg = index
                .where((p) => p['name'] == parts[2])
                .firstOrNull;
            if (pkg == null) {
              return 'Package not in index: ${parts[2]}. '
                  'PocketAgent never fakes packages.';
            }
            if (!await _confirm(
                'Install ${parts[2]}?', '${pkg['url']}\nsha256: ${pkg['sha256']}')) {
              return '(declined)';
            }
            final out = await mgr.install(pkg);
            store.logActivity('pkg_install', parts[2]);
            await store.save();
            return out;
          }(),
        'remove' => parts.length < 3
            ? 'Usage: pkg remove <name>'
            : await mgr.remove(parts[2]),
        'update' => 'Index: ${store.pkgIndexUrl}\n'
            'Run pkg search to refresh, then pkg install <name> to upgrade.',
        _ => 'pkg list | pkg search [q] | pkg install <name> | '
            'pkg remove <name> | pkg update',
      };
    } catch (e) {
      return 'pkg error: $e';
    }
  }

  @override
  void dispose() {
    for (final s in _sessions) {
      s.stop();
    }
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pocket CLI'),
        actions: [
          IconButton(
              icon: const Icon(Icons.text_decrease),
              onPressed: () => setState(() => _fontSize -= 1)),
          IconButton(
              icon: const Icon(Icons.text_increase),
              onPressed: () => setState(() => _fontSize += 1)),
          IconButton(icon: const Icon(Icons.add), onPressed: _newTab),
        ],
      ),
      body: Column(children: [
        if (_sessions.length > 1)
          Wrap(
            spacing: 6,
            children: [
              for (var i = 0; i < _sessions.length; i++)
                ChoiceChip(
                  label: Text('Session ${i + 1}'),
                  selected: i == _tab,
                  onSelected: (_) => setState(() => _tab = i),
                ),
            ],
          ),
        Expanded(
          child: Container(
            width: double.infinity,
            color: dark ? const Color(0xFF0B0D12) : const Color(0xFF10131A),
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.all(10),
              child: SelectableText.rich(
                TextSpan(
                  children: parseAnsi(_outputs[_tab])
                      .map((span) => TextSpan(
                            text: span.text,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: _fontSize,
                              fontWeight:
                                  span.bold ? FontWeight.bold : null,
                              color: _ansiColor(span.color),
                            ),
                          ))
                      .toList(),
                ),
              ),
            ),
          ),
        ),
        // Extra keys row (ESC/TAB/CTRL/ALT/arrows), Termux-style, our own UI.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (label, seq) in [
              ('ESC', '\x1B'),
              ('TAB', '\t'),
              ('CTRL-C', '\x03'),
              ('CTRL-D', '\x04'),
              ('ALT', '\x1B'),
              ('←', '\x1B[D'),
              ('↑', '\x1B[A'),
              ('↓', '\x1B[B'),
              ('→', '\x1B[C'),
              ('HOME', '\x1B[H'),
              ('END', '\x1B[F'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: OutlinedButton(
                  onPressed: () => _sessions[_tab].sendControl(seq),
                  child: Text(label, style: const TextStyle(fontSize: 11)),
                ),
              ),
          ]),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              const Text('\$ ',
                  style: TextStyle(
                      fontFamily: 'monospace', color: Brand.mint)),
              Expanded(
                child: TextField(
                  controller: _input,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                      hintText: 'ls, grep TODO, pkg search, git status…',
                      border: OutlineInputBorder()),
                  onSubmitted: _run,
                ),
              ),
              IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: () => _run(_input.text)),
            ]),
          ),
        ),
      ]),
    );
  }

  Color _ansiColor(int? code) => switch (code) {
        30 || 90 => Colors.grey,
        31 || 91 => const Color(0xFFFF6B6B),
        32 || 92 => Brand.mint,
        33 || 93 => const Color(0xFFFFD166),
        34 || 94 => const Color(0xFF6CB2F5),
        35 || 95 => const Color(0xFFC792EA),
        36 || 96 => const Color(0xFF89DDFF),
        _ => const Color(0xFFD6DEEB),
      };
}

extension _FirstOrNullCode<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

/// Downloads an artifact zip and offers install for APKs inside it.
Future<File> downloadToFile(String url, String token, Directory dir,
    String fileName) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    if (token.isNotEmpty) {
      req.headers.set('Authorization', 'Bearer $token');
    }
    final res = await req.close();
    if (res.statusCode >= 400) {
      throw HttpException('Download failed: HTTP ${res.statusCode}');
    }
    final file = File('${dir.path}/$fileName');
    await file.parent.create(recursive: true);
    await res.pipe(file.openWrite());
    return file;
  } finally {
    client.close();
  }
}

String prettyBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

String jsonPretty(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value);
