import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// UI strings, English + Bangla (proper Bengali script).
class L10n {
  L10n(this.lang);
  final String lang;
  static const _en = {
    'chats': 'Chats',
    'code': 'Code',
    'agents': 'Agents',
    'settings': 'Settings',
    'connectors': 'Connectors',
    'terminal': 'Terminal',
    'builds': 'Builds',
    'newChat': 'New chat',
    'messageHint': 'Message your agent… (@file to attach context)',
    'providers': 'AI Providers (any API)',
    'addProvider': 'Add provider',
    'workspace': 'Workspace folder',
    'grantFolder': 'Grant a folder',
    'usage': 'Usage & cost',
    'notesTasks': 'Notes & tasks',
    'prompts': 'Prompt library',
    'activity': 'Activity log',
    'approve': 'Approve',
    'decline': 'Decline',
    'send': 'Send',
  };
  static const _bn = {
    'chats': 'চ্যাট',
    'code': 'কোড',
    'agents': 'এজেন্ট',
    'settings': 'সেটিংস',
    'connectors': 'কানেক্টর',
    'terminal': 'টার্মিনাল',
    'builds': 'বিল্ড',
    'newChat': 'নতুন চ্যাট',
    'messageHint': 'এজেন্টকে মেসেজ করুন… (@file দিলে প্রসঙ্গ যোগ হবে)',
    'providers': 'এআই প্রোভাইডার (যেকোনো API)',
    'addProvider': 'প্রোভাইডার যোগ করুন',
    'workspace': 'ওয়ার্কস্পেস ফোল্ডার',
    'grantFolder': 'ফোল্ডার অনুমতি দিন',
    'usage': 'ব্যবহার ও খরচ',
    'notesTasks': 'নোট ও কাজ',
    'prompts': 'প্রম্পট লাইব্রেরি',
    'activity': 'কার্যকলাপ লগ',
    'approve': 'অনুমোদন',
    'decline': 'বাতিল',
    'send': 'পাঠান',
  };
  String t(String key) =>
      (lang == 'bn' ? _bn : _en)[key] ?? _en[key] ?? key;
}

/// Lightweight markdown renderer: headings, bold, italic, inline code,
/// fenced code blocks with copy button, lists, links as plain text.
class MarkdownView extends StatelessWidget {
  const MarkdownView({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    final lines = text.split('\n');
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      if (line.trimLeft().startsWith('```')) {
        final lang = line.trim().substring(3);
        final buf = StringBuffer();
        i++;
        while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
          buf.writeln(lines[i]);
          i++;
        }
        i++;
        blocks.add(_CodeBlock(code: buf.toString().trimRight(), lang: lang));
        continue;
      }
      if (line.startsWith('#')) {
        final level = line.indexOf(' ');
        final content = level > 0 ? line.substring(level + 1) : line;
        blocks.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text(content,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: level <= 2 ? 19 : 16)),
        ));
      } else if (line.trim().startsWith('- ') ||
          line.trim().startsWith('* ')) {
        blocks.add(Padding(
          padding: const EdgeInsets.only(left: 12, top: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('•  '),
            Expanded(child: _InlineText(line.trim().substring(2))),
          ]),
        ));
      } else if (line.trim().isEmpty) {
        blocks.add(const SizedBox(height: 6));
      } else {
        blocks.add(_InlineText(line));
      }
      i++;
    }
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: blocks);
  }
}

class _InlineText extends StatelessWidget {
  const _InlineText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    final re = RegExp(r'(\*\*[^*]+\*\*|\*[^*]+\*|`[^`]+`)');
    var last = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      final token = m.group(0)!;
      if (token.startsWith('**')) {
        spans.add(TextSpan(
            text: token.substring(2, token.length - 2),
            style: const TextStyle(fontWeight: FontWeight.bold)));
      } else if (token.startsWith('`')) {
        spans.add(TextSpan(
            text: token.substring(1, token.length - 1),
            style: const TextStyle(
                fontFamily: 'monospace',
                backgroundColor: Color(0x22000000))));
      } else {
        spans.add(TextSpan(
            text: token.substring(1, token.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return SelectableText.rich(TextSpan(children: spans));
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.code, required this.lang});
  final String code;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF14161D) : const Color(0xFFF0F1F5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(lang.isEmpty ? 'code' : lang,
                style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.copy, size: 16),
            tooltip: 'Copy code',
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: code)),
          ),
        ]),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: SelectableText(code,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
        ),
      ]),
    );
  }
}

/// Simple syntax highlighter for the code viewer: keywords, strings,
/// comments, numbers. Language-agnostic and dependency-free.
TextSpan highlightCode(String code, {required bool dark}) {
  final keyword = TextStyle(
      color: dark ? const Color(0xFFC792EA) : const Color(0xFF7B1FA2),
      fontWeight: FontWeight.w600);
  final string = TextStyle(
      color: dark ? const Color(0xFFC3E88D) : const Color(0xFF2E7D32));
  final comment = TextStyle(
      color: dark ? const Color(0xFF697098) : const Color(0xFF90A4AE),
      fontStyle: FontStyle.italic);
  final number = TextStyle(
      color: dark ? const Color(0xFFF78C6C) : const Color(0xFFD84315));
  final base = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12.5,
      color: dark ? const Color(0xFFD6DEEB) : const Color(0xFF263238));

  const keywords = {
    'class', 'void', 'int', 'double', 'bool', 'String', 'final', 'const',
    'var', 'return', 'if', 'else', 'for', 'while', 'import', 'export',
    'function', 'async', 'await', 'new', 'this', 'null', 'true', 'false',
    'def', 'print', 'public', 'private', 'static', 'extends', 'implements',
    'package', 'fun', 'val', 'when', 'try', 'catch', 'throw', 'switch',
    'case', 'break', 'continue', 'in', 'of', 'let', 'typeof', 'enum',
  };
  final spans = <TextSpan>[];
  final re = RegExp(
      r'''(//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/)|("(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|`(?:[^`\\]|\\.)*`)|\b(\d+(?:\.\d+)?)\b|\b([A-Za-z_][A-Za-z0-9_]*)\b''');
  var last = 0;
  for (final m in re.allMatches(code)) {
    if (m.start > last) {
      spans.add(TextSpan(text: code.substring(last, m.start), style: base));
    }
    if (m.group(1) != null) {
      spans.add(TextSpan(text: m.group(1), style: comment));
    } else if (m.group(2) != null) {
      spans.add(TextSpan(text: m.group(2), style: string));
    } else if (m.group(3) != null) {
      spans.add(TextSpan(text: m.group(3), style: number));
    } else if (m.group(4) != null) {
      spans.add(TextSpan(
          text: m.group(4),
          style: keywords.contains(m.group(4)) ? keyword : base));
    }
    last = m.end;
  }
  if (last < code.length) {
    spans.add(TextSpan(text: code.substring(last), style: base));
  }
  return TextSpan(children: spans, style: base);
}

/// PocketAgent brand palette: deep ink + electric violet + mint.
class Brand {
  static const ink = Color(0xFF0E1016);
  static const violet = Color(0xFF7C4DFF);
  static const mint = Color(0xFF2EE6A8);
  static const pink = Color(0xFFD9345E);
}
