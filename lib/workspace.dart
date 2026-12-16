import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class FsEntry {
  FsEntry({required this.path, required this.isDir, this.size = 0});
  final String path; // workspace-relative, forward slashes, '' = root dir entry
  final bool isDir;
  final int size;
  String get name => path.split('/').last;
}

/// File system rooted at one granted workspace folder. Every path is
/// workspace-relative; implementations must reject traversal outside root.
abstract class WorkspaceFs {
  Future<List<FsEntry>> list(String dir);
  Future<List<FsEntry>> tree({int maxEntries = 2000});
  Future<String> readText(String path);
  Future<List<int>> readBytes(String path);
  Future<void> writeText(String path, String content);
  Future<void> createDir(String path);
  Future<void> delete(String path);
  Future<void> rename(String from, String to);
  Future<bool> exists(String path);
}

/// Normalizes a workspace-relative path and blocks traversal outside root.
String sandboxPath(String path) {
  var p = path.replaceAll('\\', '/').trim();
  if (p.startsWith('/')) p = p.substring(1);
  final parts = <String>[];
  for (final part in p.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      throw const FileSystemException(
          'Path escapes the granted workspace folder');
    }
    parts.add(part);
  }
  return parts.join('/');
}

const secretFileNames = {
  '.env',
  '.env.local',
  'id_rsa',
  'id_ed25519',
  'credentials.json',
  'google-services.json',
};
bool isSecretPath(String path) {
  final name = path.split('/').last.toLowerCase();
  return secretFileNames.contains(name) ||
      name.endsWith('.pem') ||
      name.endsWith('.key') ||
      name.endsWith('.keystore') ||
      name.endsWith('.jks') ||
      name.contains('secret');
}

const binaryExtensions = {
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'ico', 'pdf', 'zip', 'apk', 'aab',
  'jar', 'class', 'so', 'dll', 'exe', 'bin', 'mp3', 'mp4', 'mov', 'woff',
  'woff2', 'ttf', 'otf', 'db', 'sqlite',
};
bool isBinaryPath(String path) =>
    binaryExtensions.contains(path.split('.').last.toLowerCase());

const maxTextFileBytes = 512 * 1024;

/// Local-directory implementation: used for the in-app demo workspace and
/// unit tests. The granted phone folder goes through [SafWorkspaceFs].
class LocalWorkspaceFs implements WorkspaceFs {
  LocalWorkspaceFs(this.root);
  final Directory root;

  File _file(String path) => File('${root.path}/${sandboxPath(path)}');
  Directory _dir(String path) =>
      Directory(path.isEmpty ? root.path : '${root.path}/${sandboxPath(path)}');

  @override
  Future<List<FsEntry>> list(String dir) async {
    final d = _dir(dir);
    if (!await d.exists()) return [];
    final out = <FsEntry>[];
    await for (final e in d.list(followLinks: false)) {
      final rel = e.path.substring(root.path.length + 1).replaceAll('\\', '/');
      final stat = await e.stat();
      out.add(FsEntry(
          path: rel,
          isDir: e is Directory,
          size: e is File ? stat.size : 0));
    }
    out.sort((a, b) => a.isDir == b.isDir
        ? a.path.compareTo(b.path)
        : (a.isDir ? -1 : 1));
    return out;
  }

  @override
  Future<List<FsEntry>> tree({int maxEntries = 2000}) async {
    final out = <FsEntry>[];
    Future<void> walk(String dir) async {
      for (final e in await list(dir)) {
        if (out.length >= maxEntries) return;
        if (e.path.split('/').contains('.git')) continue;
        out.add(e);
        if (e.isDir) await walk(e.path);
      }
    }

    await walk('');
    return out;
  }

  @override
  Future<String> readText(String path) async {
    final f = _file(path);
    final size = await f.length();
    if (size > maxTextFileBytes) {
      throw FileSystemException(
          'File is ${(size / 1024).round()} KB, over the 512 KB text limit',
          path);
    }
    return f.readAsString();
  }

  @override
  Future<List<int>> readBytes(String path) => _file(path).readAsBytes();

  @override
  Future<void> writeText(String path, String content) async {
    final f = _file(path);
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
  }

  @override
  Future<void> createDir(String path) =>
      _dir(path).create(recursive: true);

  @override
  Future<void> delete(String path) async {
    final f = _file(path);
    if (await f.exists()) {
      await f.delete();
      return;
    }
    final d = _dir(path);
    if (await d.exists()) await d.delete(recursive: true);
  }

  @override
  Future<void> rename(String from, String to) async {
    final target = _file(to);
    await target.parent.create(recursive: true);
    final f = _file(from);
    if (await f.exists()) {
      await f.rename(target.path);
    } else {
      await _dir(from).rename(_dir(to).path);
    }
  }

  @override
  Future<bool> exists(String path) async =>
      await _file(path).exists() || await _dir(path).exists();
}

/// Android Storage Access Framework implementation. The user grants ONE
/// folder; Android persists the URI permission. All operations go through
/// the platform channel in MainActivity.kt and stay inside that tree.
class SafWorkspaceFs implements WorkspaceFs {
  SafWorkspaceFs(this.treeUri);
  final String treeUri;
  static const _channel = MethodChannel('pocketagent/saf');

  static Future<({String uri, String name})?> pickFolder() async {
    final res = await _channel.invokeMapMethod<String, dynamic>('pickFolder');
    if (res == null) return null;
    return (uri: res['uri'] as String, name: res['name'] as String? ?? 'Folder');
  }

  static Future<void> revoke(String uri) =>
      _channel.invokeMethod('revoke', {'uri': uri});

  Future<T> _call<T>(String method, Map<String, dynamic> args) async {
    final res = await _channel.invokeMethod<T>(method, {
      'treeUri': treeUri,
      ...args,
    });
    if (res == null) throw FileSystemException('SAF $method returned null');
    return res;
  }

  @override
  Future<List<FsEntry>> list(String dir) async {
    final raw = await _call<List<dynamic>>(
        'list', {'path': dir.isEmpty ? '' : sandboxPath(dir)});
    return raw
        .map((e) => FsEntry(
              path: (e as Map)['path'] as String,
              isDir: e['isDir'] as bool,
              size: (e['size'] as num?)?.toInt() ?? 0,
            ))
        .toList();
  }

  @override
  Future<List<FsEntry>> tree({int maxEntries = 2000}) async {
    final out = <FsEntry>[];
    Future<void> walk(String dir) async {
      for (final e in await list(dir)) {
        if (out.length >= maxEntries) return;
        if (e.path.split('/').contains('.git')) continue;
        out.add(e);
        if (e.isDir) await walk(e.path);
      }
    }

    await walk('');
    return out;
  }

  @override
  Future<String> readText(String path) async {
    final bytes = await readBytes(path);
    if (bytes.length > maxTextFileBytes) {
      throw FileSystemException('File over the 512 KB text limit', path);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  @override
  Future<List<int>> readBytes(String path) async {
    final res = await _call<Uint8List>('read', {'path': sandboxPath(path)});
    return res;
  }

  @override
  Future<void> writeText(String path, String content) async {
    await _channel.invokeMethod('write', {
      'treeUri': treeUri,
      'path': sandboxPath(path),
      'bytes': Uint8List.fromList(utf8.encode(content)),
    });
  }

  @override
  Future<void> createDir(String path) async {
    await _channel.invokeMethod(
        'mkdir', {'treeUri': treeUri, 'path': sandboxPath(path)});
  }

  @override
  Future<void> delete(String path) async {
    await _channel.invokeMethod(
        'delete', {'treeUri': treeUri, 'path': sandboxPath(path)});
  }

  @override
  Future<void> rename(String from, String to) async {
    await _channel.invokeMethod('rename', {
      'treeUri': treeUri,
      'from': sandboxPath(from),
      'to': sandboxPath(to),
    });
  }

  @override
  Future<bool> exists(String path) async {
    final res = await _channel.invokeMethod<bool>(
        'exists', {'treeUri': treeUri, 'path': sandboxPath(path)});
    return res ?? false;
  }
}

/// Line-based unified diff (LCS). Used for approval previews and git diff.
String unifiedDiff(String oldText, String newText, {String path = 'file'}) {
  final a = oldText.split('\n');
  final b = newText.split('\n');
  final n = a.length, m = b.length;
  // LCS table; files are capped at 512 KB so this stays bounded in practice
  // for typical source files. Fall back to a summary for huge inputs.
  if (n * m > 4000000) {
    return '--- a/$path\n+++ b/$path\n(diff too large to render: '
        '$n -> $m lines)';
  }
  final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      dp[i][j] = a[i] == b[j]
          ? dp[i + 1][j + 1] + 1
          : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
    }
  }
  final out = StringBuffer('--- a/$path\n+++ b/$path\n');
  var i = 0, j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      out.writeln(' ${a[i]}');
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      out.writeln('-${a[i]}');
      i++;
    } else {
      out.writeln('+${b[j]}');
      j++;
    }
  }
  while (i < n) {
    out.writeln('-${a[i++]}');
  }
  while (j < m) {
    out.writeln('+${b[j++]}');
  }
  return out.toString();
}

class SearchHit {
  SearchHit(this.path, this.line, this.text);
  final String path;
  final int line;
  final String text;
}

Future<List<SearchHit>> searchWorkspace(
  WorkspaceFs fs,
  String query, {
  bool caseSensitive = false,
  int maxHits = 200,
}) async {
  final hits = <SearchHit>[];
  final needle = caseSensitive ? query : query.toLowerCase();
  for (final e in await fs.tree()) {
    if (e.isDir || isBinaryPath(e.path) || isSecretPath(e.path)) continue;
    if (e.size > maxTextFileBytes) continue;
    String text;
    try {
      text = await fs.readText(e.path);
    } catch (_) {
      continue;
    }
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final hay = caseSensitive ? lines[i] : lines[i].toLowerCase();
      if (hay.contains(needle)) {
        hits.add(SearchHit(e.path, i + 1, lines[i].trim()));
        if (hits.length >= maxHits) return hits;
      }
    }
  }
  return hits;
}

/// Backup snapshot of a file before an agent edit, for undo.
class Snapshot {
  Snapshot({
    required this.id,
    required this.workspaceId,
    required this.path,
    required this.content,
    required this.at,
    this.existed = true,
  });
  final String id;
  final String workspaceId;
  final String path;
  final String content;
  final DateTime at;
  final bool existed;
  Map<String, dynamic> toJson() => {
        'id': id,
        'workspaceId': workspaceId,
        'path': path,
        'content': content,
        'at': at.toIso8601String(),
        'existed': existed,
      };
  factory Snapshot.fromJson(Map<String, dynamic> j) => Snapshot(
        id: j['id'] as String,
        workspaceId: j['workspaceId'] as String,
        path: j['path'] as String,
        content: j['content'] as String? ?? '',
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        existed: j['existed'] as bool? ?? true,
      );
}

/// Seeds the in-app demo workspace so the coding agent works instantly,
/// before the user grants a real folder.
Future<void> seedDemoWorkspace(Directory root) async {
  if (await File('${root.path}/README.md').exists()) return;
  await root.create(recursive: true);
  Future<void> w(String path, String content) async {
    final f = File('${root.path}/$path');
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
  }

  await w('README.md', '''# Demo Project

This folder lives inside PocketAgent. Ask Pocket Coder to change something,
for example: "Add a multiply function and a test for it".

Grant a real folder from the Code tab to let the agent work on your own
project on this phone.
''');
  await w('AGENTS.md', '''# Project instructions

- Keep functions small and tested.
- Run the built-in terminal `grep` before renaming anything.
''');
  await w('src/calculator.js', '''// Tiny calculator library used by the demo.
function add(a, b) { return a + b; }
function subtract(a, b) { return a - b; }
function divide(a, b) {
  if (b === 0) throw new Error("division by zero");
  return a / b;
}
module.exports = { add, subtract, divide };
''');
  await w('src/main.js', '''const { add, divide } = require("./calculator");
console.log("2 + 3 =", add(2, 3));
console.log("10 / 4 =", divide(10, 4));
''');
  await w('test/calculator.test.js', '''const assert = require("assert");
const { add, subtract, divide } = require("../src/calculator");
assert.strictEqual(add(2, 3), 5);
assert.strictEqual(subtract(5, 2), 3);
assert.strictEqual(divide(10, 4), 2.5);
console.log("all tests passed");
''');
  await w('notes/todo.md', '''# Todo

- [ ] Try the agent on this folder
- [ ] Grant a real project folder
- [ ] Connect GitHub and build an app
''');
}
