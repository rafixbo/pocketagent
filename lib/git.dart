import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'workspace.dart';

/// Built-in Git reading inside the app (no external git binary):
/// status (index vs worktree blob hashes), diff, log (loose objects),
/// branch/HEAD, and a commit-message generator. Writing commits is done
/// through the GitHub connector (API) or documented as a limit for purely
/// local repos — PocketAgent never shells out to a system git.
class GitRepo {
  GitRepo(this.fs);
  final WorkspaceFs fs;

  Future<bool> get isRepo => fs.exists('.git/HEAD');

  Future<String> headRef() async {
    try {
      return (await fs.readText('.git/HEAD')).trim();
    } catch (_) {
      return '';
    }
  }

  Future<String> branch() async {
    final head = await headRef();
    return head.startsWith('ref: refs/heads/')
        ? head.substring('ref: refs/heads/'.length)
        : '(detached)';
  }

  /// Parse .git/index v2: path -> blob sha hex.
  Future<Map<String, String>> indexEntries() async {
    final bytes = await fs.readBytes('.git/index');
    if (bytes.length < 12 || utf8.decode(bytes.sublist(0, 4)) != 'DIRC') {
      return {};
    }
    int u32(int off) =>
        (bytes[off] << 24) | (bytes[off + 1] << 16) | (bytes[off + 2] << 8) | bytes[off + 3];
    final count = u32(8);
    var off = 12;
    final out = <String, String>{};
    for (var i = 0; i < count; i++) {
      final entryStart = off;
      // ctime(8) mtime(8) dev(4) ino(4) mode(4) uid(4) gid(4) size(4) sha(20) flags(2)
      final shaBytes = bytes.sublist(off + 40, off + 60);
      final flags = (bytes[off + 60] << 8) | bytes[off + 61];
      var nameLen = flags & 0x0FFF;
      final nameStart = off + 62;
      if (nameLen == 0x0FFF) {
        var end = nameStart;
        while (end < bytes.length && bytes[end] != 0) {
          end++;
        }
        nameLen = end - nameStart;
      }
      final name = utf8.decode(bytes.sublist(nameStart, nameStart + nameLen));
      out[name] = shaBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final entryLen = 62 + nameLen;
      off = entryStart + ((entryLen + 8) ~/ 8) * 8;
    }
    return out;
  }

  static String blobSha(List<int> content) {
    final header = utf8.encode('blob ${content.length}\x00');
    return sha1.convert([...header, ...content]).toString();
  }

  Future<({List<String> modified, List<String> deleted, List<String> untracked})>
      status() async {
    final index = await indexEntries();
    final modified = <String>[];
    final deleted = <String>[];
    for (final entry in index.entries) {
      if (!await fs.exists(entry.key)) {
        deleted.add(entry.key);
        continue;
      }
      final bytes = await fs.readBytes(entry.key);
      if (blobSha(bytes) != entry.value) modified.add(entry.key);
    }
    final untracked = <String>[];
    for (final e in await fs.tree()) {
      if (e.isDir) continue;
      if (!index.containsKey(e.path) && !isSecretPath(e.path)) {
        untracked.add(e.path);
      }
    }
    return (modified: modified, deleted: deleted, untracked: untracked);
  }

  Future<String> statusText() async {
    if (!await isRepo) return 'Not a git repository (no .git folder).';
    final s = await status();
    final b = StringBuffer('On branch ${await branch()}\n');
    if (s.modified.isEmpty && s.deleted.isEmpty && s.untracked.isEmpty) {
      b.writeln('Working tree clean.');
    }
    for (final p in s.modified) {
      b.writeln('  modified:   $p');
    }
    for (final p in s.deleted) {
      b.writeln('  deleted:    $p');
    }
    for (final p in s.untracked) {
      b.writeln('  untracked:  $p');
    }
    return b.toString().trim();
  }

  /// Diff of modified text files against their index blob (loose object).
  Future<String> diffText() async {
    if (!await isRepo) return 'Not a git repository.';
    final index = await indexEntries();
    final s = await status();
    final out = StringBuffer();
    for (final path in s.modified) {
      if (isBinaryPath(path)) {
        out.writeln('Binary file changed: $path');
        continue;
      }
      final oldText = await _readObjectText(index[path]!) ?? '';
      final newText = await fs.readText(path);
      out.writeln(unifiedDiff(oldText, newText, path: path));
    }
    return out.isEmpty ? 'No changes.' : out.toString().trim();
  }

  Future<String?> _readObjectText(String sha) async {
    final bytes = await _readObject(sha);
    if (bytes == null) return null;
    final nul = bytes.indexOf(0);
    return utf8.decode(bytes.sublist(nul + 1), allowMalformed: true);
  }

  Future<List<int>?> _readObject(String sha) async {
    final path = '.git/objects/${sha.substring(0, 2)}/${sha.substring(2)}';
    if (!await fs.exists(path)) return null; // packed object: documented limit
    final raw = await fs.readBytes(path);
    return ZLibDecoder().convert(raw);
  }

  Future<String?> _resolveRef(String ref) async {
    if (await fs.exists('.git/$ref')) {
      return (await fs.readText('.git/$ref')).trim();
    }
    if (await fs.exists('.git/packed-refs')) {
      for (final line in (await fs.readText('.git/packed-refs')).split('\n')) {
        final parts = line.trim().split(' ');
        if (parts.length == 2 && parts[1] == ref) return parts[0];
      }
    }
    return null;
  }

  Future<List<({String sha, String message, String author})>> log(
      {int limit = 20}) async {
    final head = await headRef();
    String? sha = head.startsWith('ref: ')
        ? await _resolveRef(head.substring(5).trim())
        : head;
    final out = <({String sha, String message, String author})>[];
    while (sha != null && sha.length == 40 && out.length < limit) {
      final text = await _readObjectText(sha);
      if (text == null) break; // packed history: documented limit
      final lines = text.split('\n');
      final author = lines
          .firstWhere((l) => l.startsWith('author '), orElse: () => '')
          .replaceFirst('author ', '');
      final blank = lines.indexOf('');
      final message =
          blank >= 0 ? lines.sublist(blank + 1).join('\n').trim() : '';
      out.add((sha: sha, message: message, author: author));
      final parent = lines
          .firstWhere((l) => l.startsWith('parent '), orElse: () => '')
          .replaceFirst('parent ', '')
          .trim();
      sha = parent.isEmpty ? null : parent;
    }
    return out;
  }

  Future<String> logText({int limit = 20}) async {
    if (!await isRepo) return 'Not a git repository.';
    final entries = await log(limit: limit);
    if (entries.isEmpty) {
      return 'No loose-object history readable (packed repo). '
          'Use the GitHub connector for full history.';
    }
    return entries
        .map((e) => '${e.sha.substring(0, 7)} ${e.message.split('\n').first}')
        .join('\n');
  }
}

/// Conventional-commit style message from a change summary.
String generateCommitMessage({
  required List<String> changedPaths,
  String? hint,
}) {
  if (hint != null && hint.trim().isNotEmpty) return hint.trim();
  if (changedPaths.isEmpty) return 'chore: update project files';
  final onlyDocs = changedPaths.every((p) => p.endsWith('.md'));
  final onlyTests =
      changedPaths.every((p) => p.contains('test') || p.contains('spec'));
  final type = onlyDocs ? 'docs' : (onlyTests ? 'test' : 'feat');
  final scope = changedPaths.length == 1
      ? changedPaths.first.split('/').first
      : 'app';
  final what = changedPaths.length == 1
      ? 'update ${changedPaths.first}'
      : 'update ${changedPaths.length} files';
  return '$type($scope): $what';
}
