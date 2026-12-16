import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketagent/api.dart';
import 'package:pocketagent/main.dart';
import 'package:pocketagent/store.dart';
import 'package:pocketagent/ui_helpers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // Secure storage channel mock: empty vault.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'readAll' ? <String, String>{} : null,
    );
  });

  testWidgets('app shell shows five tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('pocket_ui');
      await store.load(tmp);
    });
    await tester.pumpWidget(PocketAgentApp(store: store));
    await tester.pump();
    expect(find.text('Chats'), findsWidgets);
    expect(find.text('Code'), findsWidgets);
    expect(find.text('Agents'), findsWidgets);
    expect(find.text('Connectors'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);
    expect(find.textContaining('Add any AI API'), findsOneWidget);
  });

  testWidgets('markdown renders headings, code and lists', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MarkdownView(
            text: '# Title\n\n- one\n- two\n\n```dart\nvoid main() {}\n```\n\n**bold** and `code`'),
      ),
    ));
    expect(find.text('Title'), findsOneWidget);
    expect(find.textContaining('void main'), findsOneWidget);
  });

  test('syntax highlighter keeps all text', () {
    const code = 'void main() { print("hi"); } // comment';
    final span = highlightCode(code, dark: true);
    expect(span.toPlainText(), code);
  });

  test('export never includes API keys', () async {
    SharedPreferences.setMockInitialValues({});
    final tmp = await Directory.systemTemp.createTemp('pocket_export');
    addTearDown(() => tmp.delete(recursive: true));
    final store = AppStore();
    await store.load(tmp);
    await store.setKey('provider-1', 'sk-super-secret-value');
    expect(store.exportJson(), isNot(contains('sk-super-secret-value')));
  });

  test('tool execution: calculator + write approval + decline', () async {
    SharedPreferences.setMockInitialValues({});
    final tmp = await Directory.systemTemp.createTemp('pocket_tools');
    addTearDown(() => tmp.delete(recursive: true));
    final store = AppStore();
    await store.load(tmp);
    final calc = await store.executeTool(ApiToolCall(
        id: '1', name: 'calculator', arguments: {'expression': '6*7'}));
    expect(calc, '42.0');

    final declined = await store.executeTool(
      ApiToolCall(id: '2', name: 'write_file', arguments: {
        'path': 'new.txt',
        'content': 'hello',
      }),
      approve: (title, detail, isWrite) async => false,
    );
    expect(declined, contains('declined'));
    expect(await File('${store.demoDir.path}/new.txt').exists(), isFalse);

    final approved = await store.executeTool(
      ApiToolCall(id: '3', name: 'write_file', arguments: {
        'path': 'new.txt',
        'content': 'hello',
      }),
      approve: (title, detail, isWrite) async {
        expect(detail, contains('+hello'));
        return true;
      },
    );
    expect(approved, contains('Wrote new.txt'));
    expect(await File('${store.demoDir.path}/new.txt').readAsString(),
        'hello');
    expect(store.snapshots, isNotEmpty);
    expect(store.activity.first.action, 'write_file');
  });

  test('secret file read is refused for the agent', () async {
    SharedPreferences.setMockInitialValues({});
    final tmp = await Directory.systemTemp.createTemp('pocket_secret');
    addTearDown(() => tmp.delete(recursive: true));
    final store = AppStore();
    await store.load(tmp);
    await File('${store.demoDir.path}/.env').writeAsString('KEY=1');
    final out = await store.executeTool(
        ApiToolCall(id: '1', name: 'read_file', arguments: {'path': '.env'}));
    expect(out, contains('Refused'));
    expect(out, isNot(contains('KEY=1')));
  });
}
