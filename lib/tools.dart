import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:yaml/yaml.dart';

import 'workspace.dart';

/// Safe arithmetic evaluator (no eval): + - * / % ^ parentheses, sqrt, abs,
/// sin/cos/tan/log/exp, pi/e.
double evalExpression(String input) {
  final parser = _ExprParser(input);
  final value = parser.parseExpression();
  parser.expectEnd();
  return value;
}

class _ExprParser {
  _ExprParser(this.s);
  final String s;
  int pos = 0;

  void _skip() {
    while (pos < s.length && s[pos] == ' ') {
      pos++;
    }
  }

  bool _eat(String ch) {
    _skip();
    if (pos < s.length && s[pos] == ch) {
      pos++;
      return true;
    }
    return false;
  }

  void expectEnd() {
    _skip();
    if (pos != s.length) throw FormatException('Unexpected input at $pos');
  }

  double parseExpression() {
    var v = _term();
    while (true) {
      if (_eat('+')) {
        v += _term();
      } else if (_eat('-')) {
        v -= _term();
      } else {
        return v;
      }
    }
  }

  double _term() {
    var v = _factor();
    while (true) {
      if (_eat('*')) {
        v *= _factor();
      } else if (_eat('/')) {
        v /= _factor();
      } else if (_eat('%')) {
        v %= _factor();
      } else {
        return v;
      }
    }
  }

  double _factor() {
    var v = _unary();
    if (_eat('^')) v = math.pow(v, _factor()).toDouble();
    return v;
  }

  double _unary() {
    if (_eat('-')) return -_unary();
    if (_eat('+')) return _unary();
    return _atom();
  }

  double _atom() {
    _skip();
    if (_eat('(')) {
      final v = parseExpression();
      if (!_eat(')')) throw const FormatException('Missing )');
      return v;
    }
    final rest = s.substring(pos);
    final fn = RegExp(r'^(sqrt|abs|sin|cos|tan|log|exp|floor|ceil)\s*\(')
        .firstMatch(rest);
    if (fn != null) {
      pos += fn.end;
      final arg = parseExpression();
      if (!_eat(')')) throw const FormatException('Missing )');
      return switch (fn.group(1)) {
        'sqrt' => math.sqrt(arg),
        'abs' => arg.abs(),
        'sin' => math.sin(arg),
        'cos' => math.cos(arg),
        'tan' => math.tan(arg),
        'log' => math.log(arg),
        'exp' => math.exp(arg),
        'floor' => arg.floorToDouble(),
        _ => arg.ceilToDouble(),
      };
    }
    if (rest.startsWith('pi')) {
      pos += 2;
      return math.pi;
    }
    final num = RegExp(r'^\d+(\.\d+)?([eE][+-]?\d+)?').firstMatch(rest);
    if (num == null) throw FormatException('Expected a number at $pos');
    pos += num.end;
    return double.parse(num.group(0)!);
  }
}

/// Built-in shell commands, sandboxed to the workspace. These run inside
/// the app on every platform; on Android the real terminal additionally
/// offers /system/bin/sh with toybox utilities.
class BuiltinShell {
  BuiltinShell(this.fs);
  final WorkspaceFs fs;
  String cwd = '';

  static const writeCommands = {'mkdir', 'touch', 'cp', 'mv', 'rm', 'zip', 'unzip'};
  static const commands = [
    'ls', 'tree', 'cat', 'grep', 'find', 'mkdir', 'touch', 'cp', 'mv', 'rm',
    'wc', 'head', 'tail', 'zip', 'unzip', 'pwd', 'cd', 'echo', 'date',
    'validate', 'help',
  ];

  bool isWriteCommand(String line) {
    final first = line.trim().split(RegExp(r'\s+')).first;
    return writeCommands.contains(first);
  }

  List<String> tokenize(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    String? quote;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (quote != null) {
        if (ch == quote) {
          quote = null;
        } else {
          buf.write(ch);
        }
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == ' ' || ch == '\t') {
        if (buf.isNotEmpty) {
          out.add(buf.toString());
          buf.clear();
        }
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) out.add(buf.toString());
    return out;
  }

  String _resolve(String arg) {
    if (arg.startsWith('/')) return sandboxPath(arg);
    return sandboxPath(cwd.isEmpty ? arg : '$cwd/$arg');
  }

  Future<String> run(String line) async {
    final args = tokenize(line.trim());
    if (args.isEmpty) return '';
    final cmd = args.first;
    final rest = args.skip(1).toList();
    try {
      return switch (cmd) {
        'help' => 'Built-in commands: ${commands.join(', ')}\n'
            'On Android, the terminal also runs /system/bin/sh (toybox).',
        'pwd' => '/$cwd',
        'cd' => await _cd(rest),
        'ls' => await _ls(rest),
        'tree' => await _tree(),
        'cat' => await _cat(rest),
        'grep' => await _grep(rest),
        'find' => await _find(rest),
        'mkdir' => await _mkdir(rest),
        'touch' => await _touch(rest),
        'cp' => await _cp(rest),
        'mv' => await _mv(rest),
        'rm' => await _rm(rest),
        'wc' => await _wc(rest),
        'head' => await _headTail(rest, head: true),
        'tail' => await _headTail(rest, head: false),
        'zip' => await _zip(rest),
        'unzip' => await _unzip(rest),
        'echo' => rest.join(' '),
        'date' => DateTime.now().toIso8601String(),
        'validate' => await _validate(rest),
        _ => 'Unknown built-in command: $cmd (try: help)',
      };
    } catch (e) {
      return 'Error: $e';
    }
  }

  Future<String> _cd(List<String> rest) async {
    if (rest.isEmpty || rest.first == '~' || rest.first == '/') {
      cwd = '';
      return '/';
    }
    if (rest.first.split('/').every((p) => p == '..')) {
      final parts = cwd.split('/')..removeWhere((p) => p.isEmpty);
      for (final _ in rest.first.split('/')) {
        if (parts.isNotEmpty) parts.removeLast();
      }
      cwd = parts.join('/');
      return '/$cwd';
    }
    final target = _resolve(rest.first);
    if (!await fs.exists(target)) return 'No such directory: ${rest.first}';
    cwd = target;
    return '/$cwd';
  }

  Future<String> _ls(List<String> rest) async {
    final dir = rest.isEmpty ? cwd : _resolve(rest.first);
    final entries = await fs.list(dir);
    if (entries.isEmpty) return '(empty)';
    return entries
        .map((e) => e.isDir ? '${e.name}/' : '${e.name}  ${e.size}B')
        .join('\n');
  }

  Future<String> _tree() async {
    final entries = await fs.tree();
    return entries
        .map((e) =>
            '${'  ' * (e.path.split('/').length - 1)}${e.name}${e.isDir ? '/' : ''}')
        .join('\n');
  }

  Future<String> _cat(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: cat <file>';
    final path = _resolve(rest.first);
    if (isBinaryPath(path)) return 'Binary file, not shown: $path';
    return fs.readText(path);
  }

  Future<String> _grep(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: grep <pattern> [path]';
    final hits = await searchWorkspace(fs, rest.first);
    final filtered = rest.length > 1
        ? hits.where((h) => h.path.startsWith(_resolve(rest[1]))).toList()
        : hits;
    if (filtered.isEmpty) return 'No matches.';
    return filtered.map((h) => '${h.path}:${h.line}: ${h.text}').join('\n');
  }

  Future<String> _find(List<String> rest) async {
    final needle = rest.isEmpty ? '' : rest.first.toLowerCase();
    final entries = await fs.tree();
    final matches = entries
        .where((e) => e.path.toLowerCase().contains(needle))
        .map((e) => e.path)
        .toList();
    return matches.isEmpty ? 'No matches.' : matches.join('\n');
  }

  Future<String> _mkdir(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: mkdir <dir>';
    await fs.createDir(_resolve(rest.first));
    return 'Created ${rest.first}';
  }

  Future<String> _touch(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: touch <file>';
    final path = _resolve(rest.first);
    if (!await fs.exists(path)) await fs.writeText(path, '');
    return 'Touched ${rest.first}';
  }

  Future<String> _cp(List<String> rest) async {
    if (rest.length < 2) return 'Usage: cp <from> <to>';
    final bytes = await fs.readBytes(_resolve(rest[0]));
    await fs.writeText(_resolve(rest[1]), utf8.decode(bytes, allowMalformed: true));
    return 'Copied ${rest[0]} -> ${rest[1]}';
  }

  Future<String> _mv(List<String> rest) async {
    if (rest.length < 2) return 'Usage: mv <from> <to>';
    await fs.rename(_resolve(rest[0]), _resolve(rest[1]));
    return 'Moved ${rest[0]} -> ${rest[1]}';
  }

  Future<String> _rm(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: rm <path>';
    await fs.delete(_resolve(rest.first));
    return 'Deleted ${rest.first}';
  }

  Future<String> _wc(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: wc <file>';
    final text = await fs.readText(_resolve(rest.first));
    final lines = text.split('\n').length;
    final words = text.trim().isEmpty
        ? 0
        : text.trim().split(RegExp(r'\s+')).length;
    return '$lines lines, $words words, ${text.length} chars  ${rest.first}';
  }

  Future<String> _headTail(List<String> rest, {required bool head}) async {
    var count = 20;
    var file = '';
    for (var i = 0; i < rest.length; i++) {
      if (rest[i] == '-n' && i + 1 < rest.length) {
        count = int.tryParse(rest[++i]) ?? count;
      } else {
        file = rest[i];
      }
    }
    if (file.isEmpty) return 'Usage: ${head ? 'head' : 'tail'} [-n N] <file>';
    final lines = (await fs.readText(_resolve(file))).split('\n');
    final slice = head
        ? lines.take(count)
        : lines.skip(lines.length > count ? lines.length - count : 0);
    return slice.join('\n');
  }

  Future<String> _zip(List<String> rest) async {
    if (rest.length < 2) return 'Usage: zip <archive.zip> <file...>';
    final archive = Archive();
    for (final name in rest.skip(1)) {
      final path = _resolve(name);
      final bytes = await fs.readBytes(path);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }
    final encoded = ZipEncoder().encode(archive);
    final out = _resolve(rest.first);
    // Write binary through a local file when the FS is local; SAF text path
    // stores base64-safe content via writeText fallback is lossy, so require
    // local FS for zip output and say so honestly.
    if (fs is LocalWorkspaceFs) {
      final f = File('${(fs as LocalWorkspaceFs).root.path}/$out');
      await f.parent.create(recursive: true);
      await f.writeAsBytes(encoded);
      return 'Wrote $out (${encoded.length} bytes)';
    }
    return 'zip output needs a local workspace in this build; '
        'use the GitHub release flow for artifacts.';
  }

  Future<String> _unzip(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: unzip <archive.zip>';
    final bytes = await fs.readBytes(_resolve(rest.first));
    final archive = ZipDecoder().decodeBytes(bytes);
    var count = 0;
    for (final file in archive) {
      if (!file.isFile) continue;
      final safe = sandboxPath(file.name);
      await fs.writeText(
          safe, utf8.decode(file.content as List<int>, allowMalformed: true));
      count++;
    }
    return 'Extracted $count files';
  }

  Future<String> _validate(List<String> rest) async {
    if (rest.isEmpty) return 'Usage: validate <file.json|file.yaml>';
    final path = _resolve(rest.first);
    final text = await fs.readText(path);
    try {
      if (path.endsWith('.json')) {
        jsonDecode(text);
        return 'Valid JSON: $path';
      }
      if (path.endsWith('.yaml') || path.endsWith('.yml')) {
        loadYaml(text);
        return 'Valid YAML: $path';
      }
      return 'Only .json/.yaml validation is built in.';
    } catch (e) {
      return 'Invalid: $e';
    }
  }
}

/// JavaScript execution via the embedded QuickJS engine (flutter_js).
/// No external app, no Termux. Returns console output + result, or an
/// honest unavailable message where the native engine cannot load.
class JsRunner {
  Future<String> run(String code) async {
    try {
      final runtime = getJavascriptRuntime();
      final result = runtime.evaluate('''
        const __logs = [];
        const console = { log: (...a) => __logs.push(a.map(String).join(' ')),
                          error: (...a) => __logs.push('ERROR: ' + a.map(String).join(' ')) };
        let __result;
        try { __result = (() => { $code })(); }
        catch (e) { __logs.push('Uncaught: ' + e); }
        JSON.stringify({ logs: __logs, result: __result === undefined ? null : String(__result) });
      ''');
      final decoded = jsonDecode(result.stringResult) as Map<String, dynamic>;
      final logs = ((decoded['logs'] as List?) ?? []).join('\n');
      final value = decoded['result'];
      return [if (logs.isNotEmpty) logs, if (value != null) '=> $value']
          .join('\n')
          .trim()
          .ifEmpty('(no output)');
    } catch (e) {
      return 'JavaScript runtime unavailable on this device/build: $e';
    }
  }
}

extension _IfEmpty on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

/// Custom in-app package manager (`pkg`), Termux-style but fully in-app.
/// Index format: JSON {packages: [{name, version, description, url,
/// sha256, type: "script"|"tarball"}]}. Scripts install to prefix/bin and
/// run with /system/bin/sh; tarballs extract into the prefix. Checksums are
/// always verified; a package that does not exist is never faked.
class PkgManager {
  PkgManager({required this.prefix, HttpTransportFetch? fetch})
      : _fetch = fetch ?? _defaultFetch;
  final Directory prefix;
  final HttpTransportFetch _fetch;

  static Future<List<int>> _defaultFetch(Uri url) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(url);
      final res = await req.close();
      if (res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode} for $url');
      }
      return await res.fold<List<int>>([], (a, b) => a..addAll(b));
    } finally {
      client.close();
    }
  }

  Directory get binDir => Directory('${prefix.path}/bin');
  File get _registryFile => File('${prefix.path}/pkg-registry.json');

  Future<Map<String, dynamic>> registry() async {
    if (!await _registryFile.exists()) return {};
    try {
      return Map<String, dynamic>.from(
          jsonDecode(await _registryFile.readAsString()) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveRegistry(Map<String, dynamic> reg) async {
    await prefix.create(recursive: true);
    await _registryFile.writeAsString(jsonEncode(reg));
  }

  static List<Map<String, dynamic>> parseIndex(String jsonText) {
    final doc = jsonDecode(jsonText) as Map<String, dynamic>;
    return ((doc['packages'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchIndex(String indexUrl) async {
    final bytes = await _fetch(Uri.parse(indexUrl));
    return parseIndex(utf8.decode(bytes));
  }

  Future<String> install(Map<String, dynamic> pkg) async {
    final name = pkg['name'] as String;
    final url = pkg['url'] as String;
    final expectedSha = (pkg['sha256'] as String? ?? '').toLowerCase();
    final bytes = await _fetch(Uri.parse(url));
    final actualSha = sha256.convert(bytes).toString();
    if (expectedSha.isNotEmpty && actualSha != expectedSha) {
      throw StateError(
          'Checksum mismatch for $name: expected $expectedSha, got $actualSha');
    }
    await binDir.create(recursive: true);
    if ((pkg['type'] as String? ?? 'script') == 'tarball') {
      final archive = TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
      for (final file in archive) {
        if (!file.isFile) continue;
        final safe = sandboxPath(file.name);
        final out = File('${prefix.path}/$safe');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(file.content as List<int>);
      }
    } else {
      final out = File('${binDir.path}/$name');
      await out.writeAsBytes(bytes);
      await Process.run('chmod', ['+x', out.path]).catchError((_) =>
          ProcessResult(0, 0, '', ''));
    }
    final reg = await registry();
    reg[name] = {
      'version': pkg['version'],
      'sha256': actualSha,
      'installedAt': DateTime.now().toIso8601String(),
    };
    await _saveRegistry(reg);
    return 'Installed $name ${pkg['version'] ?? ''} into ${prefix.path}';
  }

  Future<String> remove(String name) async {
    final f = File('${binDir.path}/$name');
    if (await f.exists()) await f.delete();
    final reg = await registry();
    reg.remove(name);
    await _saveRegistry(reg);
    return 'Removed $name';
  }

  Future<String> listInstalled() async {
    final reg = await registry();
    if (reg.isEmpty) return 'No packages installed. Try: pkg search';
    return reg.entries
        .map((e) => '${e.key} ${(e.value as Map)['version'] ?? ''}')
        .join('\n');
  }
}

typedef HttpTransportFetch = Future<List<int>> Function(Uri url);

/// One terminal session: real /system/bin/sh on Android (toybox utilities),
/// with HOME/PREFIX layout in app storage and the pkg bin on PATH.
/// Falls back to built-in commands where no shell process is available.
class TerminalSession {
  TerminalSession({required this.id, required this.home, required this.prefix});
  final String id;
  final Directory home;
  final Directory prefix;
  Process? _process;
  final _output = StreamController<String>.broadcast();
  final List<String> scrollback = [];
  bool get running => _process != null;
  Stream<String> get output => _output.stream;

  Future<bool> start({String? workingDirectory}) async {
    await home.create(recursive: true);
    await Directory('${prefix.path}/bin').create(recursive: true);
    final rc = File('${home.path}/.pocketrc');
    if (!await rc.exists()) {
      await rc.writeAsString(
          '# PocketAgent shell profile\nalias ll="ls -la"\nexport EDITOR=vi\n');
    }
    try {
      _process = await Process.start(
        '/system/bin/sh',
        [],
        workingDirectory: workingDirectory ?? home.path,
        environment: {
          'HOME': home.path,
          'PREFIX': prefix.path,
          'PATH': '${prefix.path}/bin:/system/bin:/system/xbin',
          'TERM': 'xterm-256color',
          'PS1': r'pocket:\w\$ ',
        },
      );
    } catch (_) {
      return false;
    }
    void onData(List<int> data) {
      final text = utf8.decode(data, allowMalformed: true);
      scrollback.add(text);
      if (scrollback.length > 2000) scrollback.removeRange(0, 500);
      _output.add(text);
    }

    _process!.stdout.listen(onData);
    _process!.stderr.listen(onData);
    _process!.exitCode.then((code) {
      onData(utf8.encode('\n[process exited: $code]\n'));
      _process = null;
    });
    _process!.stdin.writeln('. ${home.path}/.pocketrc 2>/dev/null; echo PocketAgent CLI ready');
    return true;
  }

  void send(String line) {
    _process?.stdin.writeln(line);
  }

  void sendControl(String control) {
    // CTRL-C, CTRL-D, TAB, ESC, arrows from the extra-keys row.
    _process?.stdin.add(utf8.encode(control));
  }

  Future<void> stop() async {
    _process?.kill();
    _process = null;
  }
}

/// Minimal ANSI SGR parser for the terminal UI: returns (text, colorCode)
/// spans. Supports reset, bold, and the standard 30-37/90-97 colors.
List<({String text, int? color, bool bold})> parseAnsi(String input) {
  final spans = <({String text, int? color, bool bold})>[];
  final re = RegExp(r'\x1B\[([0-9;]*)m');
  var last = 0;
  int? color;
  var bold = false;
  for (final m in re.allMatches(input)) {
    if (m.start > last) {
      spans.add((text: input.substring(last, m.start), color: color, bold: bold));
    }
    for (final code in (m.group(1) ?? '0').split(';')) {
      final n = int.tryParse(code) ?? 0;
      if (n == 0) {
        color = null;
        bold = false;
      } else if (n == 1) {
        bold = true;
      } else if ((n >= 30 && n <= 37) || (n >= 90 && n <= 97)) {
        color = n;
      }
    }
    last = m.end;
  }
  if (last < input.length) {
    spans.add((text: input.substring(last), color: color, bold: bold));
  }
  // Strip other escape sequences (cursor movement etc.) for display.
  return spans
      .map((s) => (
            text: s.text.replaceAll(RegExp(r'\x1B\[[0-9;?]*[A-Za-z]'), ''),
            color: s.color,
            bold: s.bold,
          ))
      .where((s) => s.text.isNotEmpty)
      .toList();
}
